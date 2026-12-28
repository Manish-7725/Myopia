from django.conf import settings
from typing import Any, cast
from django.contrib.auth import authenticate, get_user_model
from django.contrib.auth.models import update_last_login
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import DatabaseError, IntegrityError, transaction
from django.middleware.csrf import get_token
from django.utils.timezone import now
from django.views.decorators.csrf import ensure_csrf_cookie
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes, throttle_classes, authentication_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.exceptions import TokenError, InvalidToken
from backend.accounts.authentication import enforce_csrf
from backend.core.permissions import IsAdmin, IsRegularUser
from backend.accounts.models import EmailOTP
from backend.accounts.otp import generate_otp, verify_otp, can_resend, generate_password_reset_otp
from backend.accounts.serializers import SignupSerializer
from backend.accounts.services import (
    OutstandingToken,
    BlacklistedToken,
    clear_auth_cookies,
    get_user_token_version,
    invalidate_user_sessions,
    is_session_expired,
    lookup_user_for_login,
    max_session_lifetime_for_client,
    mint_session_tokens,
    resolve_client_type,
    revoke_logout_tokens,
    revoke_user_tokens,
    set_auth_cookies,
    validate_username_value,
)

User = get_user_model()

def _serialize_user(user):
    return {
        "id": user.id,
        "username": user.username,
        "email": user.email,
        "role": "admin" if user.is_staff else "user",
    }

def _resolve_username(login_value):
    if "@" not in login_value:
        return login_value

    matched_user = User.objects.filter(email__iexact=login_value).first()
    return matched_user.username if matched_user else login_value


def get_user_for_status_check(email):
    """Resolve a user by email for the signup status-check flow."""
    return User.objects.filter(email__iexact=(email or "").strip()).select_related("profile").first()


import logging
from backend.core.decorators import rate_limit, throttle_scope

# ... (rest of the imports)

logger = logging.getLogger(__name__)

# ... (rest of the file)

@api_view(["GET"])
@authentication_classes([])
@permission_classes([AllowAny])
@ensure_csrf_cookie
def csrf_token_api(request):
    """Issue and return a CSRF token cookie for web clients."""
    return Response({"csrfToken": get_token(request)}, status=status.HTTP_200_OK)


@throttle_scope("auth")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def login_api(request):
    """
    Login API. Sets HttpOnly cookies and returns token credentials.
    Accepts username or email + password.
    """
    raw_login_value = request.data.get('username')
    password = request.data.get('password', '')

    if raw_login_value is not None and not isinstance(raw_login_value, str):
        return Response({'error': 'Username/email must be a string.'}, status=status.HTTP_400_BAD_REQUEST)

    if not isinstance(password, str):
        return Response({'error': 'Password must be a string.'}, status=status.HTTP_400_BAD_REQUEST)

    login_value = (raw_login_value or '').strip()

    if not login_value or not password:
        return Response({'error': 'Username/email and password are required.'}, status=status.HTTP_400_BAD_REQUEST)

    matched_user = lookup_user_for_login(login_value)
    if matched_user is not None:
        user = matched_user
        user_exists = True
    else:
        user = User()
        user_exists = False

    # Always execute password check to equalize timing and mitigate side-channel enumeration
    password_valid = user.check_password(password) if user_exists else User().check_password(password)

    if not user_exists or not password_valid:
        return Response({'error': 'Invalid username/email or password.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not user.is_active:
        profile = getattr(user, 'profile', None)
        if profile and not profile.email_verified:
            return Response({'error': 'Email not verified.', 'needs_verification': True, 'email': user.email}, status=status.HTTP_403_FORBIDDEN)
        return Response({'error': 'Account is inactive.'}, status=status.HTTP_403_FORBIDDEN)

    update_last_login(None, user)
    client_type, include_body_tokens = resolve_client_type(request)
    refresh = mint_session_tokens(user, client_type=client_type)
    max_age_seconds = int(max_session_lifetime_for_client(client_type).total_seconds())
    session_expires_at = int(refresh['session_started_at']) + max_age_seconds

    payload = {
        'user': _serialize_user(user),
        'role': 'admin' if user.is_staff else 'user',
        'session_expires_at': session_expires_at,
    }
    if include_body_tokens:
        payload['access'] = str(refresh.access_token)
        payload['refresh'] = str(refresh)

    response = Response(payload, status=status.HTTP_200_OK)

    return set_auth_cookies(
        response,
        str(refresh.access_token),
        str(refresh),
        request=request,
        rotate_csrf=True,
        refresh_max_age=max_age_seconds,
    )


@throttle_scope("auth")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def signup_api(request):
    serializer = SignupSerializer(data=request.data)
    if not serializer.is_valid():
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    try:
        user = cast(Any, serializer.save())
    except IntegrityError:
        return Response(
            {"error": "A user with that username or email already exists."},
            status=status.HTTP_400_BAD_REQUEST,
        )

    otp_sent = False
    try:
        generate_otp(user)
        otp_sent = True
    except Exception:
        logger.exception("OTP email failed during signup for %s", user.email)

    return Response(
        {
            "message": "OTP sent to your email. Please verify to activate your account." if otp_sent
                       else "Account created. OTP email could not be sent — please use 'Resend OTP'.",
            "email": user.email,
            "otp_sent": otp_sent,
        },
        status=status.HTTP_201_CREATED,
    )

@throttle_scope("otp")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def verify_otp_api(request):
    email = str(request.data.get('email') or '').strip()
    code = str(request.data.get('otp') or '').strip()

    if not email or not code:
        return Response({'error': 'Email and OTP are required.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email, is_active=False, profile__email_verified= False).first()
    if not user:
        return Response({'error': 'Invalid or expired verification code.'}, status=status.HTTP_400_BAD_REQUEST)

    success, error_msg = verify_otp(user, code, purpose=EmailOTP.PURPOSE_SIGNUP)
    if not success:
        return Response({'error': error_msg}, status=status.HTTP_400_BAD_REQUEST)

    return Response({'message': 'Email verified successfully. You can now log in.'}, status=status.HTTP_200_OK)

@throttle_scope("otp")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def resend_otp_api(request):
    email = str(request.data.get('email') or '').strip()

    if not email:
        return Response({'error': 'Email is required.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email, is_active=False, profile__email_verified=False).first()
    if user:
        allowed, wait_seconds = can_resend(user, purpose=EmailOTP.PURPOSE_SIGNUP)
        if not allowed:
            return Response(
                {'error': f'Please wait {wait_seconds} seconds before requesting a new OTP.'},
                status=status.HTTP_429_TOO_MANY_REQUESTS
            )

        try:
            generate_otp(user)
        except Exception:
            logger.exception("Failed to resend OTP to %s", email)
            return Response(
                {'error': 'Failed to send verification code. Please try again later.'},
                status=status.HTTP_500_INTERNAL_SERVER_ERROR,
            )

    return Response(
        {'message': 'If an unverified account exists for this email, a new verification code has been sent.'},
        status=status.HTTP_200_OK,
    )



@throttle_scope("auth")
@api_view(["GET", "POST"])
@permission_classes([IsAdmin])
@throttle_classes([ScopedRateThrottle])
def check_user_status(request):
    email = (
        request.query_params.get("email")
        if request.method == "GET"
        else request.data.get("email")
    )
    email = str(email or "").strip()

    if not email:
        return Response({"error": "Email is required."}, status=status.HTTP_400_BAD_REQUEST)

    user = get_user_for_status_check(email)
    if not user:
        return Response({"error": "No user found for this email."}, status=status.HTTP_404_NOT_FOUND)

    profile = getattr(user, "profile", None)
    email_verified = getattr(profile, "email_verified", False)

    return Response(
        {
            "email": user.email,
            "username": user.username,
            "email_verified": email_verified,
            "is_active": user.is_active,
            "can_login": bool(user.is_active and email_verified),
        }
    )


@throttle_scope("auth")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def refresh_token_api(request):
    cookie_name = settings.SIMPLE_JWT.get('REFRESH_TOKEN_COOKIE', 'refresh_token')
    body_token = str(request.data.get('refresh') or '').strip()
    cookie_token = str(request.COOKIES.get(cookie_name) or '').strip()
    using_cookie = not body_token and bool(cookie_token)
    refresh_token_str = body_token or cookie_token

    if not refresh_token_str:
        return Response({"error": "Refresh token is required."}, status=status.HTTP_400_BAD_REQUEST)

    if using_cookie:
        enforce_csrf(request)

    req_client_type, include_body_tokens = resolve_client_type(request)

    try:
        with transaction.atomic():
            refresh = RefreshToken(refresh_token_str)

            # Serialize concurrent rotation attempts against the OutstandingToken row.
            if OutstandingToken is not None and BlacklistedToken is not None:
                jti = refresh.get("jti")
                outstanding = OutstandingToken.objects.select_for_update().filter(jti=jti).first()
                if outstanding is None or BlacklistedToken.objects.filter(token_id=outstanding.id).exists():
                    return clear_auth_cookies(
                        Response(
                            {"error": "Invalid or revoked refresh token. Please log in again."},
                            status=status.HTTP_401_UNAUTHORIZED,
                        )
                    )

            user = User.objects.get(id=refresh["user_id"])
            if not user.is_active:
                return clear_auth_cookies(
                    Response({"error": "Account is inactive."}, status=status.HTTP_403_FORBIDDEN)
                )

            token_tv = refresh.get("tv")
            if token_tv is None or int(token_tv) != get_user_token_version(user):
                return clear_auth_cookies(
                    Response(
                        {"error": "Session has been revoked. Please log in again."},
                        status=status.HTTP_401_UNAUTHORIZED,
                    )
                )

            client_type = str(refresh.get("client") or req_client_type).strip().lower()
            if client_type not in ("web", "mobile"):
                client_type = "web"

            session_started_at = refresh.get("session_started_at")
            if is_session_expired(client_type, session_started_at):
                refresh.blacklist()
                return clear_auth_cookies(
                    Response(
                        {"error": "Session expired. Please sign in again."},
                        status=status.HTTP_401_UNAUTHORIZED,
                    )
                )

            refresh.blacklist()
            new_refresh = mint_session_tokens(
                user,
                client_type=client_type,
                session_started_at=int(session_started_at),
            )
    except (TokenError, KeyError, ValueError, User.DoesNotExist):
        return clear_auth_cookies(
            Response(
                {"error": "Invalid or expired refresh token. Please log in again."},
                status=status.HTTP_401_UNAUTHORIZED,
            )
        )
    except DatabaseError:
        logger.exception("Database error during refresh token rotation.")
        return Response(
            {"error": "Authentication service temporarily unavailable."},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    user_payload = _serialize_user(user)
    max_seconds = int(max_session_lifetime_for_client(client_type).total_seconds())
    session_expires_at = int(new_refresh["session_started_at"]) + max_seconds
    remaining_refresh_age = max(0, int(session_expires_at - now().timestamp()))

    payload = {
        "user": user_payload,
        "role": user_payload["role"],
        "session_expires_at": session_expires_at,
    }
    if include_body_tokens:
        payload["access"] = str(new_refresh.access_token)
        payload["refresh"] = str(new_refresh)

    response = Response(payload, status=status.HTTP_200_OK)
    return set_auth_cookies(
        response,
        str(new_refresh.access_token),
        str(new_refresh),
        request=request,
        refresh_max_age=remaining_refresh_age,
    )


@throttle_scope("auth")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def logout_api(request):
    refresh_cookie = settings.SIMPLE_JWT.get('REFRESH_TOKEN_COOKIE', 'refresh_token')
    access_cookie = settings.SIMPLE_JWT.get('ACCESS_TOKEN_COOKIE', 'access_token')

    raw_body_token = request.data.get('refresh')
    if raw_body_token is not None and not isinstance(raw_body_token, str):
        return Response({"error": "Refresh token must be a string."}, status=status.HTTP_400_BAD_REQUEST)

    body_token = (raw_body_token or '').strip()
    cookie_refresh = str(request.COOKIES.get(refresh_cookie) or '').strip()
    cookie_access = str(request.COOKIES.get(access_cookie) or '').strip()

    auth_header = str(request.META.get('HTTP_AUTHORIZATION') or '').strip()
    bearer_access = ""
    if auth_header.lower().startswith("bearer "):
        bearer_access = auth_header[7:].strip()

    using_cookie = (not body_token and not bearer_access) and (bool(cookie_refresh) or bool(cookie_access))
    if using_cookie:
        enforce_csrf(request)
        refresh_token_str = cookie_refresh
        access_token_str = cookie_access
    else:
        refresh_token_str = body_token
        access_token_str = bearer_access

    if refresh_token_str or access_token_str:
        try:
            revoke_logout_tokens(
                refresh_token_str=refresh_token_str,
                access_token_str=access_token_str,
            )
        except DatabaseError:
            logger.exception("Database error revoking tokens during logout.")
            return Response(
                {"error": "Unable to complete logout right now. Please try again."},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

    response = Response({"message": "Logged out successfully."}, status=status.HTTP_200_OK)
    return clear_auth_cookies(response)

def _profile_response(user):
    payload = _serialize_user(user)
    return Response(payload)

def _update_profile(request):
    user = request.user
    raw_username = request.data.get("username")
    password = request.data.get("password")

    if raw_username is None:
        username = user.username
    else:
        try:
            username = validate_username_value(raw_username)
        except ValueError as exc:
            return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

    username_in_use = User.objects.exclude(id=user.id).filter(username__iexact=username).exists()
    if username_in_use:
        return Response({"error": "Username is already in use."}, status=status.HTTP_400_BAD_REQUEST)

    user.username = username
    password_changed = False

    if password is not None and not isinstance(password, str):
        return Response(
            {"error": "Password must be a string."},
            status=status.HTTP_400_BAD_REQUEST,
        )

    if password:
        current_password = request.data.get("current_password")
        if not current_password or not isinstance(current_password, str):
            return Response(
                {"error": "Current password is required to change your password."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        if not user.check_password(current_password):
            return Response(
                {"error": "Current password is incorrect."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        try:
            validate_password(password, user=user)
        except DjangoValidationError as exc:
            return Response(
                {"password": list(exc.messages)},
                status=status.HTTP_400_BAD_REQUEST,
            )
        user.set_password(password)
        password_changed = True

    update_fields = ["username"]
    if password_changed:
        update_fields.append("password")

    if password_changed:
        try:
            with transaction.atomic():
                user.save(update_fields=update_fields)
                invalidate_user_sessions(user)
                revoke_user_tokens(user)
        except IntegrityError:
            return Response({"error": "Username is already in use."}, status=status.HTTP_400_BAD_REQUEST)
        except DatabaseError:
            logger.exception("Failed to save password and revoke tokens for user_id=%s", user.id)
            return Response(
                {"error": "Failed to update password and revoke existing sessions. Please try again."},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        response = Response(
            {
                "message": "Profile and password updated successfully. Please sign in again.",
                "user": _serialize_user(user),
                "requires_reauth": True,
            }
        )
        return clear_auth_cookies(response)

    try:
        user.save(update_fields=update_fields)
    except IntegrityError:
        return Response({"error": "Username is already in use."}, status=status.HTTP_400_BAD_REQUEST)
    return Response({"message": "Profile updated successfully.", "user": _serialize_user(user)})


@api_view(["GET", "PUT"])
@permission_classes([IsRegularUser])
def user_profile(request):
    if request.method == "PUT":
        return _update_profile(request)
    return _profile_response(request.user)


@api_view(["GET", "PUT"])
@permission_classes([IsAdmin])
def admin_profile(request):
    if request.method == "PUT":
        return _update_profile(request)
    return _profile_response(request.user)


@throttle_scope("otp")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def request_password_reset_otp_api(request):
    """
    Generate and send a 6-digit OTP code to the user's email for password recovery.
    """
    email = str(request.data.get('email') or '').strip()

    if not email:
        return Response({'error': 'Email is required.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email, is_active=True).first()
    if user:
        allowed, wait_seconds = can_resend(user, purpose=EmailOTP.PURPOSE_PASSWORD_RESET)
        if not allowed:
            return Response(
                {'error': f'Please wait {wait_seconds} seconds before requesting a new code.'},
                status=status.HTTP_429_TOO_MANY_REQUESTS
            )
        try:
            generate_password_reset_otp(user)
        except Exception:
            logger.exception("Failed to send password reset OTP to %s", email)
            return Response({'error': 'Failed to send reset code. Please try again later.'}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)

    # Return success regardless to prevent user email enumeration
    return Response({
        'message': 'If an active account exists with this email, a 6-digit verification code has been sent.',
        'email': email
    }, status=status.HTTP_200_OK)


@throttle_scope("otp")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def verify_password_reset_otp_api(request):
    """
    Check if the provided 6-digit password reset OTP is valid before advancing to the new password screen.
    """
    email = str(request.data.get('email') or '').strip()
    otp_code = str(request.data.get('otp') or '').strip()

    if not email or not otp_code:
        return Response({'error': 'Email and OTP code are required.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email, is_active=True).first()
    if not user:
        return Response({'error': 'Invalid or expired code.'}, status=status.HTTP_400_BAD_REQUEST)

    success, error_msg = verify_otp(
        user,
        otp_code,
        purpose=EmailOTP.PURPOSE_PASSWORD_RESET,
        consume=False,
    )
    if not success:
        return Response({'error': error_msg}, status=status.HTTP_400_BAD_REQUEST)

    return Response({'message': 'Code verified successfully.'}, status=status.HTTP_200_OK)



@throttle_scope("otp")
@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def verify_and_reset_password_api(request):
    """
    Verify 6-digit OTP code and set new password.
    """
    email = str(request.data.get('email') or '').strip()
    otp_code = str(request.data.get('otp') or '').strip()
    new_password = request.data.get('new_password', '')
    confirm_password = request.data.get('confirm_password', '')

    if not isinstance(new_password, str) or not isinstance(confirm_password, str):
        return Response({'error': 'Password must be a string.'}, status=status.HTTP_400_BAD_REQUEST)

    if not email or not otp_code or not new_password:
        return Response({'error': 'Email, OTP code, and new password are required.'}, status=status.HTTP_400_BAD_REQUEST)

    if new_password != confirm_password:
        return Response({'error': 'Passwords do not match.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email, is_active=True).first()
    if not user:
        return Response({'error': 'Invalid or expired code.'}, status=status.HTTP_400_BAD_REQUEST)

    try:
        validate_password(new_password, user=user)
    except DjangoValidationError as exc:
        return Response({'error': ' '.join(exc.messages)}, status=status.HTTP_400_BAD_REQUEST)

    try:
        with transaction.atomic():
            success, error_msg = verify_otp(
                user,
                otp_code,
                purpose=EmailOTP.PURPOSE_PASSWORD_RESET,
            )
            if not success:
                return Response({'error': error_msg}, status=status.HTTP_400_BAD_REQUEST)

            user.set_password(new_password)
            user.save(update_fields=['password'])
            invalidate_user_sessions(user)
            revoke_user_tokens(user)
    except DatabaseError:
        logger.exception("Failed to complete password reset for user_id=%s", user.id)
        return Response(
            {'error': 'Unable to complete password reset right now. Please try again.'},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    response = Response({'message': 'Your password has been reset successfully. You can now log in.'}, status=status.HTTP_200_OK)
    return clear_auth_cookies(response)

