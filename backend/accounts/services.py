"""Authentication service helpers."""

from datetime import timedelta
import logging

from django.conf import settings
from django.contrib.auth import get_user_model
from django.contrib.auth.validators import UnicodeUsernameValidator
from django.contrib.sessions.models import Session
from django.core.cache import cache
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import DatabaseError, transaction
from django.db.models import F
from django.middleware.csrf import get_token, rotate_token
from django.utils.timezone import now
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.tokens import AccessToken, RefreshToken

from backend.accounts.models import Profile, USERNAME_MAX_LENGTH

logger = logging.getLogger(__name__)
_username_validator = UnicodeUsernameValidator()

try:
    from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken, OutstandingToken
except Exception:  # pragma: no cover - supports partial installs during setup
    BlacklistedToken = None
    OutstandingToken = None

TOKEN_VERSION_CACHE_TTL = 3600


def _token_version_cache_key(user_id: int) -> str:
    return f"user_token_version:{user_id}"


def get_user_token_version(user) -> int:
    """Return the active token_version for a user (cached, defaults to 1 if Profile missing)."""
    key = _token_version_cache_key(user.id)
    cached = cache.get(key)
    if cached is not None:
        return int(cached)

    version = (
        Profile.objects.filter(user_id=user.id)
        .values_list("token_version", flat=True)
        .first()
    )
    resolved = int(version) if version is not None else 1
    cache.set(key, resolved, TOKEN_VERSION_CACHE_TTL)
    return resolved


def bump_token_version(user) -> int:
    """Atomically increment a user's token_version to revoke all active access JWTs immediately."""
    with transaction.atomic():
        profile, _created = Profile.objects.select_for_update().get_or_create(
            user=user,
            defaults={"email_verified": bool(user.is_active), "token_version": 1},
        )
        Profile.objects.filter(pk=profile.pk).update(token_version=F("token_version") + 1)
        profile.refresh_from_db(fields=["token_version"])
        new_version = int(profile.token_version)
        key = _token_version_cache_key(user.id)
        cache.delete(key)
        transaction.on_commit(lambda: cache.delete(key))
        return new_version


def resolve_client_type(request) -> tuple[str, bool]:
    """Return `(client_type, include_body_tokens)` from `X-Client-Type`.

    - `mobile`: returns raw JWT strings in JSON and applies the mobile session cap.
    - `web`: cookie-only JSON response (no raw JWT strings) and web session cap.
    - omitted / legacy: preserves JSON tokens for backwards compatibility with API clients/tests.
    """
    raw = str(request.headers.get("X-Client-Type") or "").strip().lower()
    if raw == "mobile":
        return "mobile", True
    if raw == "web":
        return "web", False
    return "web", True


def max_session_lifetime_for_client(client_type: str) -> timedelta:
    """Return the absolute max session lifetime (no infinite sliding) for a client type."""
    if client_type == "mobile":
        return timedelta(days=int(getattr(settings, "MOBILE_MAX_SESSION_DAYS", 7)))
    return timedelta(hours=int(getattr(settings, "WEB_MAX_SESSION_HOURS", 12)))


def is_session_expired(client_type: str, session_started_at) -> bool:
    """Check whether `session_started_at` epoch seconds has exceeded the client's hard cap."""
    if session_started_at is None:
        return True
    try:
        started_ts = float(session_started_at)
    except (TypeError, ValueError):
        return True
    max_seconds = max_session_lifetime_for_client(client_type).total_seconds()
    return (now().timestamp() - started_ts) >= max_seconds


def mint_session_tokens(
    user,
    *,
    client_type: str = "web",
    session_started_at: int | None = None,
) -> RefreshToken:
    """Mint a refresh/access token pair carrying `tv`, `client`, and `session_started_at`."""
    refresh = RefreshToken.for_user(user)
    started_ts = int(session_started_at if session_started_at is not None else now().timestamp())
    refresh["tv"] = get_user_token_version(user)
    refresh["client"] = client_type
    refresh["session_started_at"] = started_ts
    return refresh


def validate_username_value(raw_username) -> str:
    """Validate and normalize a username value (string type, <=150 chars, valid chars, no '@')."""
    if not isinstance(raw_username, str):
        raise ValueError("Username must be a string.")

    username = raw_username.strip()
    if not username:
        raise ValueError("Username is required.")

    if len(username) > USERNAME_MAX_LENGTH:
        raise ValueError(f"Username must be {USERNAME_MAX_LENGTH} characters or fewer.")

    if "@" in username:
        raise ValueError("Username cannot contain '@'.")

    try:
        _username_validator(username)
    except DjangoValidationError as exc:
        raise ValueError(exc.messages[0]) from exc

    return username


def lookup_user_for_login(login_value: str):
    """Safely resolve a User by email or username without raising MultipleObjectsReturned."""
    User = get_user_model()
    if "@" in login_value:
        exact = User.objects.filter(email=login_value).first()
        if exact is not None:
            return exact
        matches = list(User.objects.filter(email__iexact=login_value)[:2])
        if len(matches) == 1:
            return matches[0]
        if len(matches) > 1:
            logger.error("Ambiguous case-insensitive email match during login for %r", login_value)
        return None

    exact = User.objects.filter(username=login_value).first()
    if exact is not None:
        return exact
    matches = list(User.objects.filter(username__iexact=login_value)[:2])
    if len(matches) == 1:
        return matches[0]
    if len(matches) > 1:
        logger.error("Ambiguous case-insensitive username match during login for %r", login_value)
    return None


def _matches_current_token_version(user, token) -> bool:
    token_tv = token.get("tv")
    if token_tv is None or isinstance(token_tv, bool):
        return False
    try:
        return int(token_tv) == get_user_token_version(user)
    except (TypeError, ValueError):
        return False


def revoke_logout_tokens(*, refresh_token_str: str = "", access_token_str: str = "") -> bool:
    """Blacklist the submitted refresh token and immediately revoke active access tokens.

    Bumps `Profile.token_version` when the presented refresh or access token is valid
    and matches the user's current token_version (preventing stale-token replay DoS),
    so active access JWTs are rejected immediately with HTTP 401.
    """
    User = get_user_model()
    version_bumped = False

    if refresh_token_str:
        try:
            refresh = RefreshToken(refresh_token_str)
        except TokenError:
            refresh = None

        if refresh is not None:
            jti = refresh.get("jti")
            already_blacklisted = False
            if BlacklistedToken is not None and jti:
                already_blacklisted = BlacklistedToken.objects.filter(token__jti=jti).exists()

            try:
                refresh.blacklist()
            except TokenError:
                already_blacklisted = True

            if not already_blacklisted:
                user_id = refresh.get("user_id")
                user = User.objects.filter(id=user_id).first() if user_id is not None else None
                if user is not None and _matches_current_token_version(user, refresh):
                    bump_token_version(user)
                    version_bumped = True

    if not version_bumped and access_token_str:
        try:
            access = AccessToken(access_token_str)
        except TokenError:
            access = None

        if access is not None:
            user_id = access.get("user_id")
            user = User.objects.filter(id=user_id).first() if user_id is not None else None
            if user is not None and _matches_current_token_version(user, access):
                bump_token_version(user)
                version_bumped = True

    return version_bumped


def revoke_user_tokens(user) -> int:
    """Immediately revoke all access tokens (via token_version bump) and refresh tokens."""
    bump_token_version(user)

    if OutstandingToken is None or BlacklistedToken is None:
        return 0

    existing_blacklisted_ids = set(
        BlacklistedToken.objects.filter(token__user=user).values_list("token_id", flat=True)
    )
    to_blacklist = [
        BlacklistedToken(token=token)
        for token in OutstandingToken.objects.filter(user=user).exclude(id__in=existing_blacklisted_ids)
    ]
    if not to_blacklist:
        return 0
    BlacklistedToken.objects.bulk_create(to_blacklist, ignore_conflicts=True)
    return len(to_blacklist)


def invalidate_user_sessions(user) -> int:
    """
    Remove all server-side Django sessions for a specific user.
    Uses bulk deletion to eliminate individual DELETE network roundtrips.
    Guards against malformed or corrupted session payloads.

    Returns:
        int: The number of deleted sessions.
    """
    user_id = str(user.id)
    matching_session_keys = []

    # Stream active sessions in chunks of 1000 to keep memory footprint flat
    active_sessions = Session.objects.filter(expire_date__gte=now()).iterator(chunk_size=1000)

    for session in active_sessions:
        try:
            session_data = session.get_decoded()
            if session_data.get("_auth_user_id") == user_id:
                matching_session_keys.append(session.session_key)
        except Exception as exc:
            # Skip corrupted or unreadable session blobs without halting the loop
            logger.debug("Skipping unreadable session %s: %s", session.session_key, exc)
            continue

    if matching_session_keys:
        deleted_count, _ = Session.objects.filter(session_key__in=matching_session_keys).delete()
        logger.info("Invalidated %d active session(s) for user_id=%s", deleted_count, user_id)
        return deleted_count
    return 0


def set_auth_cookies(
    response,
    access_token: str,
    refresh_token: str,
    request=None,
    rotate_csrf: bool = False,
    refresh_max_age: int | None = None,
):
    """
    Sets access and refresh JWTs as secure HttpOnly cookies on the response.
    Explicitly pins path='/' and samesite to ensure consistent cross-route availability.
    When `request` is provided, also ensures/rotates the CSRF token cookie for
    subsequent cookie-authenticated mutating requests.
    """
    if request is not None:
        if rotate_csrf:
            rotate_token(request)
        else:
            get_token(request)

    jwt_cfg = settings.SIMPLE_JWT
    refresh_age = (
        int(refresh_max_age)
        if refresh_max_age is not None
        else int(max_session_lifetime_for_client("web").total_seconds())
    )

    response.set_cookie(
        key=jwt_cfg["ACCESS_TOKEN_COOKIE"],
        value=access_token,
        max_age=int(jwt_cfg["ACCESS_TOKEN_LIFETIME"].total_seconds()),
        httponly=True,
        secure=jwt_cfg["COOKIE_SECURE"],
        samesite=jwt_cfg["SAMESITE"],
        path="/",
    )
    response.set_cookie(
        key=jwt_cfg["REFRESH_TOKEN_COOKIE"],
        value=refresh_token,
        max_age=max(0, refresh_age),
        httponly=True,
        secure=jwt_cfg["COOKIE_SECURE"],
        samesite=jwt_cfg["SAMESITE"],
        path="/",
    )
    return response


def clear_auth_cookies(response):
    """
    Clears access and refresh JWT cookies from the client browser.
    Matches path='/' and samesite to guarantee browsers remove the cookie.
    """
    jwt_cfg = settings.SIMPLE_JWT

    response.delete_cookie(
        key=jwt_cfg["ACCESS_TOKEN_COOKIE"],
        path="/",
        samesite=jwt_cfg["SAMESITE"],
    )
    response.delete_cookie(
        key=jwt_cfg["REFRESH_TOKEN_COOKIE"],
        path="/",
        samesite=jwt_cfg["SAMESITE"],
    )
    return response