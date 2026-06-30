# Authentication System Notes

## Core Technologies
- **Backend**: Django & Django Rest Framework (DRF)
- **Authentication**: Token-based using JSON Web Tokens (JWT).
- **Library**: `rest_framework_simplejwt` with custom extensions.

## Key Features & Flow

### 1. Login & Token Storage
- **Endpoint**: `POST /api/login/`
- **Process**: User sends credentials, server validates them.
- **Tokens**:
    - Generates a short-lived `access_token` and a long-lived `refresh_token`.
    - **Crucially, tokens are stored in HTTP-only cookies**, not in the browser's local storage. This is a major security enhancement against XSS attacks.

### 2. Authenticated Requests
- On subsequent API calls, the browser automatically sends the `access_token` cookie.
- A custom authentication class, `CookieJWTAuthentication`, reads and validates the token from the cookie.

### 3. Token Revocation (Advanced Feature)
- This system can instantly invalidate a user's tokens.
- **How it works**:
    - Each user has an `auth_version` number stored in their `Profile` on the server.
    - When a JWT is created, this version number is embedded in the token as a claim called `authv`.
    - On each request, the backend compares the `authv` from the token with the user's current `auth_version` on the server.
    - If they don't match, the token is rejected.
- **Use Cases**:
    - Forcing a user to log out from all devices.
    - Automatically logging out a user after they change their password.
    - This is implemented via the `bump_user_auth_version` function.

## Important Endpoints
- `/api/login/`: User login.
- `/api/logout/`: Deletes token cookies to log the user out.
- `/api/token/refresh/`: Uses the `refresh_token` cookie to get a new `access_token`.

## Summary
This is a secure and robust authentication system that goes beyond a basic JWT setup by using HTTP-only cookies and implementing a sophisticated token revocation strategy.
