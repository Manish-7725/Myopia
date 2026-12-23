"""URL routing for the accounts application (Authentication & User Profiles)."""

from django.urls import path
from backend.accounts import views as auth

urlpatterns = [
    # Auth (web / cookie-based)
    path("csrf/", auth.csrf_token_api, name="api-csrf"),
    path("login/", auth.login_api, name="api-login"),
    path("signup/", auth.signup_api, name="api-signup"),
    path("signup/verify-otp/", auth.verify_otp_api, name="api-verify-otp"),
    path("signup/resend-otp/", auth.resend_otp_api, name="api-resend-otp"),
    path("signup/status/", auth.check_user_status, name="api-signup-status"),
    path("logout/", auth.logout_api, name="api-logout"),
    path("auth/logout/", auth.logout_api, name="api-auth-logout"),
    path("token/refresh/", auth.refresh_token_api, name="api-token-refresh"),
    path("password-reset/request-otp/", auth.request_password_reset_otp_api, name="api-password-reset-request"),
    path("password-reset/verify-otp/", auth.verify_password_reset_otp_api, name="api-password-reset-verify-otp"),
    path("password-reset/verify/", auth.verify_and_reset_password_api, name="api-password-reset-verify"),
    path("user/profile/", auth.user_profile, name="user-profile"),
    path("admin/profile/", auth.admin_profile, name="admin-profile"),
]