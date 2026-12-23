# Authentication System Review

## System Overview

| Layer | Auth Mechanism |
|---|---|
| Django Backend | HttpOnly JWT cookies via `djangorestframework-simplejwt` + Bearer token fallback |
| Web Frontend | JavaScript-driven cookie flow against the Django API |
| Mobile Client (Planned) | Secure Keychain/Keystore token storage with Bearer authentication headers |

---

## Part 1 — Django Backend Auth

### ✅ What Works Well

**Cookie-based JWT transport**
- `CookieJWTAuthentication` reads the access token from the `access_token` HttpOnly cookie, falling back to the `Authorization: Bearer` header. This is the correct approach — tokens never touch JavaScript in browser contexts.
- Refresh tokens are rotated on every use (`ROTATE_REFRESH_TOKENS = True`) and blacklisted on logout.

**Approval workflow**
- Signup creates a user with `is_active=False` + `Profile(approval_status='pending')`. Users cannot log in until an admin sets `is_active=True`.
- `check_user_status` endpoint lets the frontend poll approval state without giving away sensitive info.

**Force-logout**
- `admin_force_logout` blacklists all outstanding tokens and calls `invalidate_user_sessions`.

**Token lifetime**
- Access: 60 minutes. Refresh: 1 day. Reasonable for a clinical app.

---

### ⚠️ Backend Auth Issues

#### 1. Duplicate `MyTokenObtainPairSerializer` — Two Different Implementations (High)

There are **two versions** of this serializer, and they behave differently:

| Location | Behaviour |
|---|---|
| `backend/accounts/serializers.py` | Raises `AuthenticationFailed` (returns HTTP 401), does NOT resolve email login |
| `backend/core/serializers.py` | Raises `ValidationError` (returns HTTP 400), resolves email→username lookup |

`settings.py` points to `backend.accounts.serializers.MyTokenObtainPairSerializer`, but `backend/accounts/views.py` imports and uses `MyTokenObtainPairSerializer` **from `core.serializers`**.  

The one registered in settings is the one Django REST Framework actually uses for the token endpoint, causing a mismatch: the login API view uses the `core` version (which supports email), but token refresh internally uses the `accounts` version (which does not).

**Fix:** Delete `accounts/serializers.py:MyTokenObtainPairSerializer` — keep only the `core.serializers` version, and update `settings.py` to point there.

#### 2. `SignupSerializer` in `accounts/serializers.py` is Superseded (Medium)

`accounts/serializers.py` has its own `SignupSerializer` that:
- Does **not** validate password confirmation (`confirm_password` field missing)
- Does **not** check for duplicate emails
- Creates user with default `is_active` (True by default in Django) instead of `False`

The `core/serializers.py:SignupSerializer` is the correct one (used by `signup_api`). The `accounts` version is dead code that could be accidentally used.

#### 3. `refresh_token_api` Silently Ignores Blacklist Failures (Low)

```python
try:
    refresh.blacklist()
except (AttributeError, DatabaseError):
    pass  # Old token is NOT blacklisted if DB is unavailable
new_refresh = RefreshToken.for_user(user)
```

If blacklisting fails (e.g., DB hiccup), the old refresh token remains valid while a new one is also issued — effectively doubling active sessions. At minimum, log the failure.

#### 4. `logout_api` Has No Auth Requirement (Low)

```python
@permission_classes([AllowAny])
def logout_api(request):
```

Logout is open to unauthenticated requests. This means anyone can POST a refresh token they somehow obtained and blacklist it (a denial-of-service against another user's session). It should require `IsAuthenticated`.

---

## Part 2 — Mobile & Client Application Auth Requirements

### Key Architecture Guidelines

1. **API Integration & Token Transport**
   - Web clients communicate via HttpOnly cookies (`credentials: 'include'`).
   - Native mobile clients should store tokens in secure OS storage (e.g., iOS Keychain, Android EncryptedSharedPreferences/Keystore) and attach `Authorization: Bearer <access_token>` headers.
   - Credentials must never be stored in plaintext.

2. **Session Persistence and Refresh**
   - On 401 response from authenticated endpoints, the client should attempt a token refresh against `/api/token/refresh/`.
   - If the refresh token is expired or blacklisted, clear stored credentials and route the user to login.

3. **Backend Recommendations**
   - Delete `accounts/serializers.py:MyTokenObtainPairSerializer` — keep only the `core.serializers` version, and update `settings.py` to point there.
   - Clean up dead `SignupSerializer` in `accounts/serializers.py`.
   - Protect `/api/logout/` with `IsAuthenticated`.

---

## Summary Table

| Issue | Severity | Location |
|---|---|---|
| Duplicate `MyTokenObtainPairSerializer` with different behavior | 🔴 High | `accounts/serializers.py` |
| Dead `SignupSerializer` in `accounts/serializers.py` | 🟡 Medium | `accounts/serializers.py` |
| `logout_api` is `AllowAny` | 🟡 Medium | `accounts/views.py` |
| Blacklist failure silently swallowed on token refresh | 🟢 Low | `accounts/views.py` |
