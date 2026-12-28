from django.conf import settings
from rest_framework import exceptions
from rest_framework.authentication import CSRFCheck
from rest_framework_simplejwt.authentication import JWTAuthentication

from backend.accounts.services import get_user_token_version


def enforce_csrf(request) -> None:
    """Enforce CSRF validation for cookie-authenticated mutating requests."""
    def dummy_get_response(req):
        return None

    check = CSRFCheck(dummy_get_response)
    check.process_request(request)
    reason = check.process_view(request, None, (), {})
    if reason:
        raise exceptions.PermissionDenied(f"CSRF Failed: {reason}")


class CookieJWTAuthentication(JWTAuthentication):
    """
    Authenticates explicit `Authorization: Bearer` headers first, falling back to
    HttpOnly `access_token` cookies with CSRF enforcement on mutating methods.
    Verifies the token's `tv` claim against the user's current `token_version` so
    logout/password-reset/force-logout revokes active access tokens immediately.
    """

    def enforce_csrf(self, request):
        enforce_csrf(request)

    def _validate_token_version(self, user, validated_token) -> None:
        token_tv = validated_token.get("tv")
        current_tv = get_user_token_version(user)
        try:
            if token_tv is None or isinstance(token_tv, bool):
                raise ValueError("Invalid token_version claim")
            parsed_tv = int(token_tv)
        except (TypeError, ValueError):
            raise exceptions.AuthenticationFailed(
                "Session token is invalid. Please sign in again.",
                code="token_revoked",
            )
        if parsed_tv != current_tv:
            raise exceptions.AuthenticationFailed(
                "Session has been revoked. Please sign in again.",
                code="token_revoked",
            )

    def authenticate(self, request):
        # 1. Explicit Bearer header takes precedence (mobile/API clients never hit cookie CSRF)
        header = self.get_header(request)
        if header is not None:
            raw_header_token = self.get_raw_token(header)
            if raw_header_token is None:
                return None
            validated_token = self.get_validated_token(raw_header_token)
            user = self.get_user(validated_token)
            self._validate_token_version(user, validated_token)
            return user, validated_token

        # 2. Browser cookie authentication
        cookie_name = settings.SIMPLE_JWT.get("ACCESS_TOKEN_COOKIE", "access_token")
        raw_token = request.COOKIES.get(cookie_name)
        if not raw_token:
            return None

        validated_token = self.get_validated_token(raw_token)
        user = self.get_user(validated_token)
        self._validate_token_version(user, validated_token)

        # Enforce CSRF verification for mutating HTTP methods when authenticated via cookie
        if request.method not in ("GET", "HEAD", "OPTIONS", "TRACE"):
            self.enforce_csrf(request)

        return user, validated_token

