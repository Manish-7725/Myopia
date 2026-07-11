# Authentication System Review

## System Overview

The project has **two completely separate authentication systems** that do not talk to each other:

| Layer | Auth Mechanism |
|---|---|
| Django Backend | HttpOnly JWT cookies via `djangorestframework-simplejwt` |
| Web Frontend | JavaScript-driven cookie flow against the Django API |
| Flutter App | **Local Hive storage — passwords stored in plaintext, no API calls** |

---

## Part 1 — Django Backend Auth

### ✅ What Works Well

**Cookie-based JWT transport**
- `CookieJWTAuthentication` reads the access token from the `access_token` HttpOnly cookie, falling back to the `Authorization: Bearer` header. This is the correct approach — tokens never touch JavaScript.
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

## Part 2 — Flutter App Auth

### 🔴 Critical Issues

#### 1. Passwords Stored in Plaintext in Hive (Critical Security Issue)

```dart
// signup.dart — stores credentials locally
_boxAccounts.put(_controllerUsername.text, _controllerPassword.text);

// login.dart — validates against local store
} else if (value != _boxAccounts.get(_controllerUsername.text)) {
  return "Wrong password.";
}
```

Hive is an unencrypted local key-value store. **Passwords are stored as plaintext strings on the device.** Anyone with physical access or a backup of the device can extract all credentials.

#### 2. No API Integration — Auth Is Entirely Offline (Critical Architecture Issue)

The Flutter app has **zero HTTP calls**. It never contacts the Django backend. "Logging in" means checking a local Hive box, not authenticating against the server. This means:
- Admin approval is bypassed entirely
- Server-side deactivation has no effect on the app
- JWT tokens are never obtained — no authorized API calls are possible

#### 3. Compile Error — `Home` and `Signup` Are Empty Files (Immediate Blocker)

`home.dart` and `signup.dart` are **0-byte empty files**. The compile error you saw:

```
lib/login.dart:28:20: Error: Not a constant expression.
    return const Home();
```

is because `const Home()` requires `Home` to be a valid constant constructor, but the class doesn't exist yet. `login.dart` imports these files and tries to use them.

#### 4. No Session Persistence After Token Expiry

Even if JWT were implemented, there is no token refresh logic. Once the access token expires (60 minutes), the user would be silently locked out with no recovery path.

---

### Current Flutter Auth Flow vs. Required Flow

```
CURRENT (broken, offline)          REQUIRED (API-connected)
──────────────────────────         ──────────────────────────
User enters credentials            User enters credentials
        │                                  │
        ▼                                  ▼
Check Hive box locally             POST /api/login/ → Django
        │                                  │
        ▼                            JWT cookies set
Set loginStatus=true in Hive               │
        │                                  ▼
Navigate to Home                   Store role + user info locally
                                   (NOT the token — it's in cookie)
                                           │
                                           ▼
                                   Navigate to Home
                                   (attach cookies to all API calls)
```

> [!CAUTION]
> Hive-based "auth" should be completely replaced. It stores plaintext passwords and is disconnected from the server.

---

## Recommended Fix Path

### Step 1 — Fix Compile Errors First

Create stub classes in `home.dart` and `signup.dart` so the app compiles:

**`home.dart`:**
```dart
import 'package:flutter/material.dart';

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Home — coming soon')),
    );
  }
}
```

**`signup.dart`:**
```dart
import 'package:flutter/material.dart';

class Signup extends StatelessWidget {
  const Signup({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Signup — coming soon')),
    );
  }
}
```

### Step 2 — Add HTTP + Secure Storage

Add `http` and `flutter_secure_storage` to `pubspec.yaml`:
```yaml
dependencies:
  http: ^1.2.0
  flutter_secure_storage: ^9.0.0
```

Remove Hive for auth (keep it only for non-sensitive local data if needed).

### Step 3 — Implement Real Login

```dart
Future<void> _login(String username, String password) async {
  final response = await http.post(
    Uri.parse('http://YOUR_API_HOST/api/login/'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'username': username, 'password': password}),
  );

  if (response.statusCode == 200) {
    final data = jsonDecode(response.body);
    // Cookies are set by the server (HttpOnly) — store only user metadata
    await _secureStorage.write(key: 'role', value: data['role']);
    await _secureStorage.write(key: 'username', value: data['user']['username']);
    // Navigate to home
  } else {
    // Show error from response body
  }
}
```

> [!IMPORTANT]
> The Django backend sets JWT as HttpOnly cookies. On mobile, `http` package does NOT automatically send cookies. You'll need a `CookieJar` (from `cookie_jar` + `dio` packages, or manually manage `Set-Cookie` headers). This is the main integration challenge.

### Step 4 — Backend: Fix Serializer Duplication

- Delete `MyTokenObtainPairSerializer` from `accounts/serializers.py`  
- Update `settings.py` → `TOKEN_OBTAIN_SERIALIZER` to point to `backend.core.serializers.MyTokenObtainPairSerializer`

---

## Summary Table

| Issue | Severity | Location |
|---|---|---|
| Passwords stored in plaintext in Hive | 🔴 Critical | `login.dart`, `signup.dart` |
| No API integration — fully offline auth | 🔴 Critical | Flutter app |
| `home.dart` / `signup.dart` are empty → compile error | 🔴 Blocker | `lib/` |
| Duplicate `MyTokenObtainPairSerializer` with different behavior | 🔴 High | `accounts/serializers.py` |
| Dead `SignupSerializer` in `accounts/serializers.py` | 🟡 Medium | `accounts/serializers.py` |
| `logout_api` is `AllowAny` | 🟡 Medium | `accounts/views.py` |
| Blacklist failure silently swallowed on token refresh | 🟢 Low | `accounts/views.py` |
| No token refresh flow in Flutter | 🟡 Medium | Flutter app |
