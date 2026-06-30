from django.conf import settings
from typing import Any, cast
from django.contrib.auth import authenticate, get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import DatabaseError
from django.utils.timezone import now
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes, throttle_classes, authentication_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.throttling import ScopedRateThrottle
from rest_framework_simplejwt.tokens import RefreshToken
from rest_framework_simplejwt.exceptions import TokenError, InvalidToken
from backend.core.permissions import IsAdmin, IsRegularUser
from backend.core.serializers import SignupSerializer
from backend.accounts.otp import generate_otp, verify_otp, can_resend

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
from backend.core.decorators import rate_limit

# ... (rest of the imports)

logger = logging.getLogger(__name__)

# ... (rest of the file)

@api_view(["POST"])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def login_api(request):
    """
    Unified Login API for both Web (Cookies) and Mobile (JSON tokens).
    Accepts username or email + password.
    """
    request.throttle_scope = 'auth'
    
    login_value = (request.data.get('username') or '').strip()
    password = request.data.get('password', '')

    if not login_value or not password:
        return Response({'error': 'Username/email and password are required.'}, status=status.HTTP_400_BAD_REQUEST)

    username = _resolve_username(login_value)

    try:
        user = User.objects.get(username__iexact=username)
    except User.DoesNotExist:
        return Response({'error': 'No account found with that username or email.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not user.check_password(password):
        return Response({'error': 'Incorrect password.'}, status=status.HTTP_401_UNAUTHORIZED)

    if not user.is_active:
        profile = getattr(user, 'profile', None)
        if profile and not profile.email_verified:
            return Response({'error': 'Email not verified.', 'needs_verification': True, 'email': user.email}, status=status.HTTP_403_FORBIDDEN)
        return Response({'error': 'Account is inactive.'}, status=status.HTTP_403_FORBIDDEN)

    refresh = RefreshToken.for_user(user)
    
    response = Response({
        'access': str(refresh.access_token),
        'refresh': str(refresh),
        'user': _serialize_user(user),
        'role': 'admin' if user.is_staff else 'user'
    }, status=status.HTTP_200_OK)

    response.set_cookie(
        settings.SIMPLE_JWT['REFRESH_TOKEN_COOKIE'],
        str(refresh),
        httponly=True,
        samesite=settings.SIMPLE_JWT['SAMESITE'],
        secure=settings.SIMPLE_JWT['COOKIE_SECURE'],
        max_age=settings.SIMPLE_JWT['REFRESH_TOKEN_LIFETIME'].total_seconds(),
    )
    
    response.set_cookie(
        settings.SIMPLE_JWT['ACCESS_TOKEN_COOKIE'],
        str(refresh.access_token),
        httponly=True,
        samesite=settings.SIMPLE_JWT['SAMESITE'],
        secure=settings.SIMPLE_JWT['COOKIE_SECURE'],
        max_age=settings.SIMPLE_JWT['ACCESS_TOKEN_LIFETIME'].total_seconds(),
    )
    return response


@api_view(["POST"])
@permission_classes([AllowAny])
def signup_api(request):
    serializer = SignupSerializer(data=request.data)
    if not serializer.is_valid():
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    user = cast(Any, serializer.save())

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

@api_view(["POST"])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def verify_otp_api(request):
    request.throttle_scope = 'otp'
    email = request.data.get('email', '').strip()
    code = request.data.get('otp', '').strip()

    if not email or not code:
        return Response({'error': 'Email and OTP are required.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email).first()
    if not user:
        return Response({'error': 'User not found.'}, status=status.HTTP_404_NOT_FOUND)

    success, error_msg = verify_otp(user, code)
    if not success:
        return Response({'error': error_msg}, status=status.HTTP_400_BAD_REQUEST)

    return Response({'message': 'Email verified successfully. You can now log in.'}, status=status.HTTP_200_OK)

@api_view(["POST"])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def resend_otp_api(request):
    request.throttle_scope = 'otp'
    email = request.data.get('email', '').strip()

    if not email:
        return Response({'error': 'Email is required.'}, status=status.HTTP_400_BAD_REQUEST)

    user = User.objects.filter(email__iexact=email).first()
    if not user:
        return Response({'error': 'User not found.'}, status=status.HTTP_404_NOT_FOUND)

    if user.is_active:
        return Response({'error': 'Account is already verified.'}, status=status.HTTP_400_BAD_REQUEST)

    allowed, wait_seconds = can_resend(user)
    if not allowed:
        return Response(
            {'error': f'Please wait {wait_seconds} seconds before requesting a new OTP.'},
            status=status.HTTP_429_TOO_MANY_REQUESTS
        )

    generate_otp(user)
    return Response({'message': 'A new OTP has been sent to your email.'}, status=status.HTTP_200_OK)



@api_view(["GET", "POST"])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def check_user_status(request):
    request.throttle_scope = 'auth'
    email = (
        request.query_params.get("email")
        if request.method == "GET"
        else request.data.get("email")
    )
    email = (email or "").strip()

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


@api_view(["POST"])
@authentication_classes([])
@permission_classes([AllowAny])
def refresh_token_api(request):
    cookie_name = settings.SIMPLE_JWT.get('REFRESH_TOKEN_COOKIE', 'refresh_token')
    refresh_token_str = (request.data.get('refresh') or request.COOKIES.get(cookie_name) or '').strip()

    if not refresh_token_str:
        return Response({"error": "Refresh token is required."}, status=status.HTTP_400_BAD_REQUEST)

    try:
        refresh = RefreshToken(refresh_token_str)
        user = User.objects.get(id=refresh["user_id"])
    except (TokenError, KeyError, User.DoesNotExist):
        return Response({"error": "Invalid or expired refresh token. Please log in again."}, status=status.HTTP_401_UNAUTHORIZED)

    if not user.is_active:
        return Response({"error": "Account is inactive."}, status=status.HTTP_403_FORBIDDEN)

    user_payload = _serialize_user(user)
    try:
        refresh.blacklist()
    except (AttributeError, DatabaseError):
        pass
    new_refresh = RefreshToken.for_user(user)

    response = Response({
        "access": str(new_refresh.access_token),
        "refresh": str(new_refresh),
        "user": user_payload,
        "role": user_payload["role"],
    })

    response.set_cookie(
        settings.SIMPLE_JWT['ACCESS_TOKEN_COOKIE'],
        str(new_refresh.access_token),
        httponly=True,
        samesite=settings.SIMPLE_JWT['SAMESITE'],
        secure=settings.SIMPLE_JWT['COOKIE_SECURE'],
        max_age=settings.SIMPLE_JWT['ACCESS_TOKEN_LIFETIME'].total_seconds(),
    )
    response.set_cookie(
        settings.SIMPLE_JWT['REFRESH_TOKEN_COOKIE'],
        str(new_refresh),
        httponly=True,
        samesite=settings.SIMPLE_JWT['SAMESITE'],
        secure=settings.SIMPLE_JWT['COOKIE_SECURE'],
        max_age=settings.SIMPLE_JWT['REFRESH_TOKEN_LIFETIME'].total_seconds(),
    )
    return response

@api_view(["POST"])
@permission_classes([AllowAny])
@throttle_classes([ScopedRateThrottle])
def logout_api(request):
    request.throttle_scope = 'auth'
    refresh_cookie = settings.SIMPLE_JWT.get('REFRESH_TOKEN_COOKIE', 'refresh_token')
    refresh_token_str = (request.data.get('refresh') or request.COOKIES.get(refresh_cookie) or '').strip()
    if refresh_token_str:
        try:
            RefreshToken(refresh_token_str).blacklist()
        except (AttributeError, DatabaseError, TokenError):
            pass

    response = Response({"message": "Logged out successfully."}, status=status.HTTP_200_OK)
    response.delete_cookie(settings.SIMPLE_JWT['ACCESS_TOKEN_COOKIE'])
    response.delete_cookie(settings.SIMPLE_JWT['REFRESH_TOKEN_COOKIE'])
    return response


def _profile_response(user):
    payload = _serialize_user(user)
    return Response(payload)


def _update_profile(request):
    user = request.user
    username = (request.data.get("username") or user.username).strip()
    password = request.data.get("password")

    if not username:
        return Response({"error": "Username is required."}, status=status.HTTP_400_BAD_REQUEST)

    username_in_use = User.objects.exclude(id=user.id).filter(username__iexact=username).exists()
    if username_in_use:
        return Response({"error": "Username is already in use."}, status=status.HTTP_400_BAD_REQUEST)

    user.username = username
    password_changed = False

    if password:
        try:
            validate_password(password, user=user)
        except DjangoValidationError as exc:
            return Response({"password": list(exc.messages)}, status=status.HTTP_400_BAD_REQUEST)
        user.set_password(password)
        password_changed = True

    update_fields = ["username"]
    if password_changed:
        update_fields.append("password")

    user.save(update_fields=update_fields)

    if password_changed:
        return Response(
            {
                "message": "Profile updated successfully. Please sign in again.",
                "user": _serialize_user(user),
                "requires_reauth": True,
            }
        )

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


# The mobile_ endpoints have been removed as part of the DRY refactoring.
# The unified login_api, refresh_token_api, and logout_api now fully support both web and mobile clients!
