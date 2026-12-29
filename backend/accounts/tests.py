from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.contrib.sessions.backends.db import SessionStore
from django.contrib.sessions.models import Session
from django.core import mail
from django.core.cache import cache
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import IntegrityError, transaction
from django.urls import reverse
from rest_framework import status
from rest_framework.decorators import api_view
from rest_framework.response import Response
from rest_framework.test import APIClient, APITestCase

from backend.accounts.models import EmailOTP, Profile
from backend.accounts.services import invalidate_user_sessions
from backend.clinic.models import Student
from backend.core.decorators import throttle_scope

User = get_user_model()


class AuthenticationSecurityTests(APITestCase):
    def setUp(self):
        cache.clear()
        self.password = "StrongPass123!"
        self.user = User.objects.create_user(
            username="testdoctor",
            email="doctor@clinic.org",
            password=self.password,
            is_active=True,
        )
        self.profile = Profile.objects.create(user=self.user, email_verified=True)

        self.inactive_user = User.objects.create_user(
            username="newuser",
            email="newuser@clinic.org",
            password=self.password,
            is_active=False,
        )
        self.inactive_profile = Profile.objects.create(user=self.inactive_user, email_verified=False)

    def tearDown(self):
        cache.clear()

    # -------------------------------------------------------------------------
    # 1. Login & Anti-Enumeration Tests
    # -------------------------------------------------------------------------
    def test_login_success_sets_cookies(self):
        """Successful login returns 200 and sets HttpOnly JWT access/refresh cookies."""
        url = reverse("api-login")
        response = self.client.post(url, {"username": "testdoctor", "password": self.password}, format="json")
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertIn("access", response.data)
        self.assertIn("access_token", response.cookies)
        self.assertIn("refresh_token", response.cookies)
        self.assertTrue(response.cookies["access_token"]["httponly"])

    def test_login_wrong_password_anti_enumeration(self):
        """Wrong password returns generic 401 message matching non-existent user."""
        url = reverse("api-login")
        response = self.client.post(url, {"username": "testdoctor", "password": "WrongPassword99!"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)
        self.assertEqual(response.data["error"], "Invalid username/email or password.")

    def test_login_nonexistent_user_anti_enumeration(self):
        """Non-existent user returns exact same 401 response to prevent user enumeration."""
        url = reverse("api-login")
        response = self.client.post(url, {"username": "ghost_user", "password": "AnyPassword123!"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)
        self.assertEqual(response.data["error"], "Invalid username/email or password.")

    def test_login_inactive_user_needs_verification(self):
        """Unverified email user receives 403 with needs_verification payload."""
        url = reverse("api-login")
        response = self.client.post(url, {"username": "newuser", "password": self.password}, format="json")
        self.assertEqual(response.status_code, status.HTTP_403_FORBIDDEN)
        self.assertTrue(response.data.get("needs_verification"))

    # -------------------------------------------------------------------------
    # 2. OTP Lifecycle & Brute-Force Lockout Tests
    # -------------------------------------------------------------------------
    def test_signup_generates_otp_and_sends_email(self):
        """Signup generates cryptographically secure OTP and sends verification email."""
        url = reverse("api-signup")
        payload = {
            "username": "optometry_nurse",
            "email": "nurse@clinic.org",
            "password": "Password1234!",
            "confirm_password": "Password1234!",
        }
        response = self.client.post(url, payload, format="json")
        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(len(mail.outbox), 1)
        self.assertIn("verification code", mail.outbox[0].body)

        created_user = User.objects.get(username="optometry_nurse")
        self.assertFalse(created_user.is_active)
        self.assertTrue(EmailOTP.objects.filter(user=created_user, is_used=False).exists())

    def test_otp_verification_failure_and_lockout(self):
        """5 failed OTP attempts locks out the OTP from further verification."""
        from backend.accounts.otp import generate_otp, verify_otp

        otp = generate_otp(self.inactive_user)
        self.assertEqual(otp.attempts, 0)

        # 4 failed attempts should increment counter but not lock
        for i in range(1, 5):
            success, msg = verify_otp(self.inactive_user, "000000")
            self.assertFalse(success)
            self.assertIn("attempt(s) remaining", msg)

        # 5th failed attempt must trigger lockout
        success, msg = verify_otp(self.inactive_user, "000000")
        self.assertFalse(success)
        self.assertIn("Too many failed attempts", msg)

        # Further attempts should stay locked
        success, msg = verify_otp(self.inactive_user, otp.code)
        self.assertFalse(success)
        self.assertIn("Too many failed attempts", msg)

    # -------------------------------------------------------------------------
    # 3. Profile Password Change Hardening Tests
    # -------------------------------------------------------------------------
    def test_password_change_requires_current_password(self):
        """Updating password without current_password must be rejected with 400."""
        self.client.force_authenticate(user=self.user)
        url = reverse("user-profile")

        response = self.client.put(url, {"username": "testdoctor", "password": "BrandNewPassword123!"}, format="json")
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("Current password is required", response.data["error"])

    def test_password_change_rejects_wrong_current_password(self):
        """Updating password with invalid current_password must be rejected with 400."""
        self.client.force_authenticate(user=self.user)
        url = reverse("user-profile")

        response = self.client.put(
            url,
            {
                "username": "testdoctor",
                "current_password": "WrongOldPassword!",
                "password": "BrandNewPassword123!",
            },
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("Current password is incorrect", response.data["error"])

    def test_password_change_success_with_valid_current_password(self):
        """Providing valid current_password updates password successfully."""
        self.client.force_authenticate(user=self.user)
        url = reverse("user-profile")

        response = self.client.put(
            url,
            {
                "username": "testdoctor",
                "current_password": self.password,
                "password": "BrandNewPassword123!",
            },
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.user.refresh_from_db()
        self.assertTrue(self.user.check_password("BrandNewPassword123!"))

    # -------------------------------------------------------------------------
    # 4. Session Invalidation & Decorator Regression Tests
    # -------------------------------------------------------------------------
    def test_invalidate_user_sessions_deletes_only_target_user_sessions(self):
        """invalidate_user_sessions removes all active sessions for the target user only."""
        other_session = SessionStore()
        other_session["_auth_user_id"] = str(self.inactive_user.id)
        other_session.create()

        target_session_1 = SessionStore()
        target_session_1["_auth_user_id"] = str(self.user.id)
        target_session_1.create()

        target_session_2 = SessionStore()
        target_session_2["_auth_user_id"] = str(self.user.id)
        target_session_2.create()

        deleted = invalidate_user_sessions(self.user)
        self.assertEqual(deleted, 2)
        self.assertFalse(Session.objects.filter(session_key=target_session_1.session_key).exists())
        self.assertFalse(Session.objects.filter(session_key=target_session_2.session_key).exists())
        self.assertTrue(Session.objects.filter(session_key=other_session.session_key).exists())

    def test_throttle_scope_decorator_attaches_scope_and_validates_order(self):
        """@throttle_scope sets cls.throttle_scope when above @api_view and fails fast otherwise."""
        @throttle_scope("auth")
        @api_view(["GET"])
        def scoped_view(request):
            return Response({"ok": True})

        self.assertEqual(scoped_view.cls.throttle_scope, "auth")

        with self.assertRaises(TypeError):
            @throttle_scope("auth")
            def plain_func():
                return None

    # -------------------------------------------------------------------------
    # 5. Password Recovery Workflow & Web Login Modal Regression Tests
    # -------------------------------------------------------------------------
    def test_password_reset_flow_resets_password_and_invalidates_sessions(self):
        """3-step OTP password reset updates password, invalidates sessions, and rejects OTP reuse."""
        active_session = SessionStore()
        active_session["_auth_user_id"] = str(self.user.id)
        active_session.create()

        # Step 1: Request OTP (anti-enumeration on unknown email too)
        req_url = reverse("api-password-reset-request")
        unknown_resp = self.client.post(req_url, {"email": "unknown@clinic.org"}, format="json")
        self.assertEqual(unknown_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(len(mail.outbox), 0)

        resp = self.client.post(req_url, {"email": self.user.email}, format="json")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertEqual(len(mail.outbox), 1)

        otp_obj = EmailOTP.objects.filter(user=self.user, is_used=False).latest("created_at")

        # Step 2: Verify OTP code (leaves OTP unused for final password submission)
        verify_otp_url = reverse("api-password-reset-verify-otp")
        bad_verify = self.client.post(
            verify_otp_url,
            {"email": self.user.email, "otp": "000000"},
            format="json",
        )
        self.assertEqual(bad_verify.status_code, status.HTTP_400_BAD_REQUEST)

        good_verify = self.client.post(
            verify_otp_url,
            {"email": self.user.email, "otp": otp_obj.code},
            format="json",
        )
        self.assertEqual(good_verify.status_code, status.HTTP_200_OK)

        # Step 3: Commit new password
        reset_url = reverse("api-password-reset-verify")
        reset_resp = self.client.post(
            reset_url,
            {
                "email": self.user.email,
                "otp": otp_obj.code,
                "new_password": "RecoveredStrongPass#2026",
                "confirm_password": "RecoveredStrongPass#2026",
            },
            format="json",
        )
        self.assertEqual(reset_resp.status_code, status.HTTP_200_OK)

        self.user.refresh_from_db()
        self.assertTrue(self.user.check_password("RecoveredStrongPass#2026"))
        self.assertFalse(Session.objects.filter(session_key=active_session.session_key).exists())

        # Replaying consumed OTP fails (clear throttle cache so replay validation runs)
        cache.clear()
        replay = self.client.post(
            reset_url,
            {
                "email": self.user.email,
                "otp": otp_obj.code,
                "new_password": "AnotherPassword#2026",
                "confirm_password": "AnotherPassword#2026",
            },
            format="json",
        )
        self.assertEqual(replay.status_code, status.HTTP_400_BAD_REQUEST)

    def test_web_login_renders_forgot_password_modal_and_script(self):
        """Web login page wires the Forgot Password trigger to #forgotPasswordModal."""
        response = self.client.get(reverse("login"))
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertContains(response, 'id="forgotPasswordLink"')
        self.assertContains(response, 'data-bs-target="#forgotPasswordModal"')
        self.assertContains(response, 'id="forgotPasswordModal"')
        self.assertContains(response, 'id="fpEmailForm"')
        self.assertContains(response, 'id="fpOtpForm"')
        self.assertContains(response, 'id="fpResetForm"')

    def test_csrf_cookie_provisioned_on_pages_login_and_csrf_endpoint(self):
        """HTML entry views, GET /api/csrf/, and POST /api/login/ all issue a csrftoken cookie."""
        for url_name in ("login", "signup", "admin_dashboard", "user_dashboard"):
            page_resp = self.client.get(reverse(url_name))
            self.assertEqual(page_resp.status_code, status.HTTP_200_OK)
            self.assertIn("csrftoken", page_resp.cookies, msg=f"Missing csrftoken on {url_name}")
            self.assertTrue(page_resp.cookies["csrftoken"].value)

        csrf_resp = self.client.get(reverse("api-csrf"))
        self.assertEqual(csrf_resp.status_code, status.HTTP_200_OK)
        self.assertIn("csrftoken", csrf_resp.cookies)
        self.assertTrue(csrf_resp.cookies["csrftoken"].value)
        self.assertTrue(csrf_resp.data.get("csrfToken"))

        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        self.assertIn("access_token", login_resp.cookies)
        self.assertIn("refresh_token", login_resp.cookies)
        self.assertIn("csrftoken", login_resp.cookies)
        self.assertTrue(login_resp.cookies["csrftoken"].value)

    def test_cookie_authenticated_admin_import_enforces_and_passes_csrf(self):
        """Cookie-authenticated POST /api/admin/import/students/ rejects missing CSRF (403) and succeeds once CSRF token is included."""
        admin = User.objects.create_user(
            username="admin_import",
            email="admin_import@clinic.org",
            password=self.password,
            is_staff=True,
            is_active=True,
        )
        Profile.objects.create(user=admin, email_verified=True)

        csrf_client = APIClient(enforce_csrf_checks=True)
        login_resp = csrf_client.post(
            reverse("api-login"),
            {"username": admin.username, "password": self.password},
            format="json",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        csrf_token = login_resp.cookies["csrftoken"].value
        access_cookie = login_resp.cookies["access_token"].value

        # 1. Repro without csrftoken cookie/header -> 403 CSRF Failed (and user stays Anonymous in middleware)
        csv_bad = SimpleUploadedFile(
            "students.csv",
            b"name,age,gender\nIgnored Student,10,Male\n",
            content_type="text/csv",
        )
        no_csrf_client = APIClient(enforce_csrf_checks=True)
        no_csrf_client.cookies["access_token"] = access_cookie
        blocked_resp = no_csrf_client.post(
            reverse("import-students"),
            {"file": csv_bad},
            format="multipart",
        )
        self.assertEqual(blocked_resp.status_code, status.HTTP_403_FORBIDDEN)
        self.assertIn("CSRF Failed", str(blocked_resp.data.get("detail", "")))

        # 2. Valid request with csrftoken cookie + X-CSRFToken header -> 200 OK and imports student
        csv_good = SimpleUploadedFile(
            "students.csv",
            b"name,age,gender\nCSRF Verified Student,10,Male\n",
            content_type="text/csv",
        )
        ok_resp = csrf_client.post(
            reverse("import-students"),
            {"file": csv_good},
            format="multipart",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(ok_resp.status_code, status.HTTP_200_OK)
        self.assertTrue(Student.objects.filter(name="CSRF Verified Student").exists())

    def test_login_updates_last_login_and_logout_accepts_stale_cookie(self):
        """login_api records last_login, and AllowAny logout_api clears cookies even if access_token is stale."""
        self.assertIsNone(self.user.last_login)
        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        self.user.refresh_from_db()
        self.assertIsNotNone(self.user.last_login)

        self.client.cookies["access_token"] = "stale.invalid.jwt"
        logout_resp = self.client.post(reverse("api-logout"), {}, format="json")
        self.assertEqual(logout_resp.status_code, status.HTTP_200_OK)

    def test_otp_throttle_enforces_limit_after_five_requests(self):
        """OTP endpoints enforce the 5/minute scope rate limit via @throttle_scope('otp')."""
        req_url = reverse("api-password-reset-request")
        for idx in range(5):
            resp = self.client.post(req_url, {"email": f"nobody{idx}@clinic.org"}, format="json")
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
        throttled = self.client.post(req_url, {"email": "nobody5@clinic.org"}, format="json")
        self.assertEqual(throttled.status_code, status.HTTP_429_TOO_MANY_REQUESTS)

    def test_otp_smtp_failure_rolls_back_without_burning_prior_otp(self):
        """SMTP exception during OTP send rolls back EmailOTP writes and preserves prior unused OTPs."""
        from backend.accounts.otp import generate_otp, generate_password_reset_otp

        prior_otp = generate_otp(self.user)
        with patch("backend.accounts.otp.send_mail", side_effect=RuntimeError("SMTP unavailable")):
            with self.assertRaises(RuntimeError):
                generate_password_reset_otp(self.user)

        prior_otp.refresh_from_db()
        self.assertFalse(prior_otp.is_used)
        self.assertEqual(EmailOTP.objects.filter(user=self.user).count(), 1)

    def test_password_reset_revokes_outstanding_refresh_tokens(self):
        """Completing password reset blacklists existing JWT refresh tokens for that user."""
        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        refresh_token = login_resp.data["refresh"]

        req_resp = self.client.post(
            reverse("api-password-reset-request"),
            {"email": self.user.email},
            format="json",
        )
        self.assertEqual(req_resp.status_code, status.HTTP_200_OK)
        otp_obj = EmailOTP.objects.filter(user=self.user, is_used=False).latest("created_at")

        reset_resp = self.client.post(
            reverse("api-password-reset-verify"),
            {
                "email": self.user.email,
                "otp": otp_obj.code,
                "new_password": "NewStrongPassword#99",
                "confirm_password": "NewStrongPassword#99",
            },
            format="json",
        )
        self.assertEqual(reset_resp.status_code, status.HTTP_200_OK)

        refresh_resp = self.client.post(
            reverse("api-token-refresh"),
            {"refresh": refresh_token},
            format="json",
        )
        self.assertEqual(refresh_resp.status_code, status.HTTP_401_UNAUTHORIZED)

    # -------------------------------------------------------------------------
    # 5. Session Caps, Instant Revocation, CSRF, OTP Purpose & RBAC Hardening
    # -------------------------------------------------------------------------
    def test_web_login_and_refresh_omit_raw_tokens_in_json(self):
        """X-Client-Type: web keeps tokens strictly in HttpOnly cookies."""
        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="web",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        self.assertNotIn("access", login_resp.data)
        self.assertNotIn("refresh", login_resp.data)
        self.assertIn("session_expires_at", login_resp.data)
        self.assertIn("access_token", login_resp.cookies)
        self.assertIn("refresh_token", login_resp.cookies)

        refresh_resp = self.client.post(
            reverse("api-token-refresh"),
            {},
            format="json",
            HTTP_X_CLIENT_TYPE="web",
        )
        self.assertEqual(refresh_resp.status_code, status.HTTP_200_OK)
        self.assertNotIn("access", refresh_resp.data)
        self.assertNotIn("refresh", refresh_resp.data)
        self.assertIn("access_token", refresh_resp.cookies)

    def test_mobile_login_returns_tokens_with_7_day_cap(self):
        """X-Client-Type: mobile returns Bearer tokens and ~7-day session_expires_at."""
        from django.utils.timezone import now

        before = int(now().timestamp())
        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="mobile",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        self.assertIn("access", login_resp.data)
        self.assertIn("refresh", login_resp.data)
        expires_at = int(login_resp.data["session_expires_at"])
        self.assertGreater(expires_at - before, 6 * 86400)

    def test_force_logout_immediately_revokes_access_jwt_via_token_version(self):
        """Bumping token_version immediately rejects previously valid access JWTs."""
        staff_admin = User.objects.create_user(
            username="staffadmin",
            email="staffadmin@clinic.org",
            password=self.password,
            is_staff=True,
            is_active=True,
        )
        Profile.objects.create(user=staff_admin, email_verified=True)

        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="mobile",
        )
        access_token = login_resp.data["access"]

        user_client = APIClient()
        user_client.credentials(HTTP_AUTHORIZATION=f"Bearer {access_token}")
        self.assertEqual(user_client.get(reverse("user-profile")).status_code, status.HTTP_200_OK)

        admin_client = APIClient()
        admin_client.force_authenticate(user=staff_admin)
        logout_resp = admin_client.post(reverse("admin-force-logout", args=[self.user.id]))
        self.assertEqual(logout_resp.status_code, status.HTTP_200_OK)

        self.assertEqual(user_client.get(reverse("user-profile")).status_code, status.HTTP_401_UNAUTHORIZED)

    def test_web_session_absolute_cap_rejects_refresh_after_12_hours(self):
        """Web refresh tokens past 12h from session_started_at are rejected even if unexpired."""
        from django.utils.timezone import now
        from backend.accounts.services import mint_session_tokens

        old_started_at = int(now().timestamp()) - (13 * 3600)
        old_refresh = mint_session_tokens(
            self.user,
            client_type="web",
            session_started_at=old_started_at,
        )
        resp = self.client.post(
            reverse("api-token-refresh"),
            {"refresh": str(old_refresh)},
            format="json",
            HTTP_X_CLIENT_TYPE="web",
        )
        self.assertEqual(resp.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_cookie_refresh_and_logout_enforce_csrf(self):
        """Cookie-based refresh and logout enforce CSRF checks when X-CSRFToken is omitted."""
        csrf_client = APIClient(enforce_csrf_checks=True)
        login_resp = csrf_client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="web",
        )
        csrf_token = login_resp.cookies["csrftoken"].value

        bad_refresh = csrf_client.post(reverse("api-token-refresh"), {}, format="json")
        self.assertEqual(bad_refresh.status_code, status.HTTP_403_FORBIDDEN)

        ok_refresh = csrf_client.post(
            reverse("api-token-refresh"),
            {},
            format="json",
            HTTP_X_CSRFTOKEN=csrf_token,
            HTTP_X_CLIENT_TYPE="web",
        )
        self.assertEqual(ok_refresh.status_code, status.HTTP_200_OK)

        bad_logout = csrf_client.post(reverse("api-logout"), {}, format="json")
        self.assertEqual(bad_logout.status_code, status.HTTP_403_FORBIDDEN)

        ok_logout = csrf_client.post(
            reverse("api-logout"),
            {},
            format="json",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(ok_logout.status_code, status.HTTP_200_OK)

    def test_otp_purpose_isolation_blocks_reset_code_on_signup_verify(self):
        """Password-reset OTP cannot be consumed on the signup verification endpoint."""
        from backend.accounts.otp import generate_password_reset_otp

        reset_otp = generate_password_reset_otp(self.inactive_user)
        resp = self.client.post(
            reverse("api-verify-otp"),
            {"email": self.inactive_user.email, "otp": reset_otp.code},
            format="json",
        )
        self.assertEqual(resp.status_code, status.HTTP_400_BAD_REQUEST)
        self.inactive_user.refresh_from_db()
        self.assertFalse(self.inactive_user.is_active)

    def test_signup_rejects_unverified_account_overwrite(self):
        """Unauthenticated signup cannot overwrite an existing unverified account's password."""
        resp = self.client.post(
            reverse("api-signup"),
            {
                "username": "hijackname",
                "email": self.inactive_user.email,
                "password": "HijackPassword#99",
                "confirm_password": "HijackPassword#99",
            },
            format="json",
        )
        self.assertEqual(resp.status_code, status.HTTP_400_BAD_REQUEST)
        self.inactive_user.refresh_from_db()
        self.assertEqual(self.inactive_user.username, "newuser")
        self.assertTrue(self.inactive_user.check_password(self.password))

    def test_non_superuser_staff_cannot_escalate_or_reset_superuser(self):
        """Regular is_staff users cannot promote admins, create admins, or reset superusers."""
        staff_admin = User.objects.create_user(
            username="regular_staff",
            email="staff@clinic.org",
            password=self.password,
            is_staff=True,
            is_active=True,
        )
        Profile.objects.create(user=staff_admin, email_verified=True)

        root = User.objects.create_superuser(
            username="rootowner",
            email="root@clinic.org",
            password=self.password,
        )
        Profile.objects.create(user=root, email_verified=True)

        admin_client = APIClient()
        admin_client.force_authenticate(user=staff_admin)

        promote_resp = admin_client.patch(
            f"/api/admin/users/{self.user.id}/",
            {"is_staff": True},
            format="json",
        )
        self.assertEqual(promote_resp.status_code, status.HTTP_400_BAD_REQUEST)

        create_admin_resp = admin_client.post(
            "/api/admin/users/",
            {
                "username": "sneakyadmin",
                "email": "sneaky@clinic.org",
                "password": "StrongPassword#123",
                "confirm_password": "StrongPassword#123",
                "role": "Admin",
            },
            format="json",
        )
        self.assertEqual(create_admin_resp.status_code, status.HTTP_403_FORBIDDEN)

        reset_root_resp = admin_client.post(
            reverse("admin-reset-password", args=[root.id]),
            {"new_password": "NewRootPassword#123"},
            format="json",
        )
        self.assertEqual(reset_root_resp.status_code, status.HTTP_403_FORBIDDEN)

        force_root_resp = admin_client.post(reverse("admin-force-logout", args=[root.id]))
        self.assertEqual(force_root_resp.status_code, status.HTTP_403_FORBIDDEN)

    def test_blocked_user_cannot_self_reactivate_via_signup_otp(self):
        """Admin-blocked users (is_active=False, email_verified=True) cannot re-enable via signup OTP."""
        from backend.accounts.otp import generate_otp, verify_otp

        blocked = User.objects.create_user(
            username="blockeddoc",
            email="blocked@clinic.org",
            password=self.password,
            is_active=False,
        )
        Profile.objects.create(user=blocked, email_verified=True)

        mail.outbox.clear()
        resend_resp = self.client.post(
            reverse("api-resend-otp"),
            {"email": blocked.email},
            format="json",
        )
        self.assertEqual(resend_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(len(mail.outbox), 0)
        self.assertFalse(
            EmailOTP.objects.filter(user=blocked, purpose=EmailOTP.PURPOSE_SIGNUP).exists()
        )

        # Even if an OTP exists, signup verification must refuse to reactivate blocked users.
        stale_otp = generate_otp(blocked)
        verify_resp = self.client.post(
            reverse("api-verify-otp"),
            {"email": blocked.email, "otp": stale_otp.code},
            format="json",
        )
        self.assertEqual(verify_resp.status_code, status.HTTP_400_BAD_REQUEST)
        ok, _ = verify_otp(blocked, stale_otp.code, purpose=EmailOTP.PURPOSE_SIGNUP)
        self.assertFalse(ok)
        blocked.refresh_from_db()
        self.assertFalse(blocked.is_active)

    # -------------------------------------------------------------------------
    # 6. Case-Insensitive DB Uniqueness, Input Validation & Logout Revocation
    # -------------------------------------------------------------------------
    def test_db_functional_lower_unique_indexes_block_case_variant_duplicates(self):
        """auth_user enforces Lower(username) and Lower(email) uniqueness while allowing blank emails."""
        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                User.objects.create_user(
                    username="TESTDOCTOR",
                    email="distinct_user@clinic.org",
                    password=self.password,
                )

        with self.assertRaises(IntegrityError):
            with transaction.atomic():
                User.objects.create_user(
                    username="distinct_doc",
                    email="DOCTOR@CLINIC.ORG",
                    password=self.password,
                )

        # Partial index allows multiple system/test users with empty email strings.
        u1 = User.objects.create_user(username="blank_email_one", email="", password=self.password)
        u2 = User.objects.create_user(username="blank_email_two", email="", password=self.password)
        self.assertNotEqual(u1.id, u2.id)

    def test_profile_update_validates_username_length_and_characters(self):
        """Profile update rejects >150-char, non-string, or '@' usernames with 400 (never 500)."""
        self.client.force_authenticate(user=self.user)
        url = reverse("user-profile")

        too_long = self.client.put(url, {"username": "a" * 151}, format="json")
        self.assertEqual(too_long.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("150", too_long.data["error"])

        non_str = self.client.put(url, {"username": ["not", "a", "string"]}, format="json")
        self.assertEqual(non_str.status_code, status.HTTP_400_BAD_REQUEST)

        with_at = self.client.put(url, {"username": "doc@clinic"}, format="json")
        self.assertEqual(with_at.status_code, status.HTTP_400_BAD_REQUEST)

        exact_150 = self.client.put(url, {"username": "a" * 150}, format="json")
        self.assertEqual(exact_150.status_code, status.HTTP_200_OK)
        self.user.refresh_from_db()
        self.assertEqual(len(self.user.username), 150)

    def test_login_and_password_reset_reject_non_string_passwords(self):
        """Non-string password/username payloads return 400 and never burn pending OTPs."""
        from backend.accounts.otp import generate_password_reset_otp

        bad_login_pwd = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": 12345678},
            format="json",
        )
        self.assertEqual(bad_login_pwd.status_code, status.HTTP_400_BAD_REQUEST)

        bad_login_user = self.client.post(
            reverse("api-login"),
            {"username": ["testdoctor"], "password": self.password},
            format="json",
        )
        self.assertEqual(bad_login_user.status_code, status.HTTP_400_BAD_REQUEST)

        otp_obj = generate_password_reset_otp(self.user)
        bad_reset = self.client.post(
            reverse("api-password-reset-verify"),
            {
                "email": self.user.email,
                "otp": otp_obj.code,
                "new_password": 12345678,
                "confirm_password": 12345678,
            },
            format="json",
        )
        self.assertEqual(bad_reset.status_code, status.HTTP_400_BAD_REQUEST)
        otp_obj.refresh_from_db()
        self.assertFalse(otp_obj.is_used)

    def test_logout_immediately_revokes_active_access_tokens(self):
        """POST /api/logout/ immediately invalidates active Bearer and cookie access tokens."""
        # 1. Mobile logout (sends refresh token in body only, matching Flutter AuthRepository)
        login_resp = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="mobile",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        access_1 = login_resp.data["access"]
        refresh_1 = login_resp.data["refresh"]

        api_client = APIClient()
        api_client.credentials(HTTP_AUTHORIZATION=f"Bearer {access_1}")
        self.assertEqual(api_client.get(reverse("user-profile")).status_code, status.HTTP_200_OK)

        logout_resp = self.client.post(reverse("api-logout"), {"refresh": refresh_1}, format="json")
        self.assertEqual(logout_resp.status_code, status.HTTP_200_OK)

        # Previously valid access token is immediately rejected with 401
        self.assertEqual(api_client.get(reverse("user-profile")).status_code, status.HTTP_401_UNAUTHORIZED)

        # 2. Bearer-only logout (no refresh token provided) also revokes active access token
        cache.clear()
        login_resp_2 = self.client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="mobile",
        )
        access_2 = login_resp_2.data["access"]
        bearer_client = APIClient()
        bearer_client.credentials(HTTP_AUTHORIZATION=f"Bearer {access_2}")
        self.assertEqual(bearer_client.get(reverse("user-profile")).status_code, status.HTTP_200_OK)

        # Replaying already-revoked refresh_1 must NOT revoke the fresh session (access_2)
        self.client.post(reverse("api-logout"), {"refresh": refresh_1}, format="json")
        self.assertEqual(bearer_client.get(reverse("user-profile")).status_code, status.HTTP_200_OK)

        # Logging out with Bearer access_2 immediately revokes access_2
        logout_resp_2 = bearer_client.post(reverse("api-logout"), {}, format="json")
        self.assertEqual(logout_resp_2.status_code, status.HTTP_200_OK)
        self.assertEqual(bearer_client.get(reverse("user-profile")).status_code, status.HTTP_401_UNAUTHORIZED)

        # 3. Web cookie logout revokes replayed access_token cookie immediately
        cache.clear()
        web_client = APIClient(enforce_csrf_checks=True)
        web_login = web_client.post(
            reverse("api-login"),
            {"username": self.user.username, "password": self.password},
            format="json",
            HTTP_X_CLIENT_TYPE="web",
        )
        stolen_access_cookie = web_login.cookies["access_token"].value
        csrf_token = web_login.cookies["csrftoken"].value

        web_logout = web_client.post(
            reverse("api-logout"),
            {},
            format="json",
            HTTP_X_CSRFTOKEN=csrf_token,
        )
        self.assertEqual(web_logout.status_code, status.HTTP_200_OK)

        replay_client = APIClient()
        replay_client.cookies["access_token"] = stolen_access_cookie
        self.assertEqual(replay_client.get(reverse("user-profile")).status_code, status.HTTP_401_UNAUTHORIZED)

    def test_ensure_superuser_command_is_idempotent_and_verifies_profile(self):
        """ensure_superuser creates a verified admin once and preserves later password changes."""
        import os
        from unittest.mock import patch
        from django.core.management import call_command

        # 1. --if-configured exits cleanly when env vars are omitted
        with patch.dict(os.environ, {}, clear=False):
            os.environ.pop("DJANGO_SUPERUSER_USERNAME", None)
            os.environ.pop("DJANGO_SUPERUSER_PASSWORD", None)
            call_command("ensure_superuser", if_configured=True)

        # 2. Creates verified superuser who can immediately log in via /api/login/
        env = {
            "DJANGO_SUPERUSER_USERNAME": "vm_admin",
            "DJANGO_SUPERUSER_EMAIL": "vm_admin@clinic.org",
            "DJANGO_SUPERUSER_PASSWORD": "StrongAdminPassword#2026",
        }
        with patch.dict(os.environ, env, clear=False):
            call_command("ensure_superuser", if_configured=True)

        admin_user = User.objects.get(username="vm_admin")
        self.assertTrue(admin_user.is_superuser)
        self.assertTrue(admin_user.is_staff)
        self.assertTrue(admin_user.is_active)
        self.assertTrue(admin_user.profile.email_verified)

        login_resp = self.client.post(
            reverse("api-login"),
            {"username": "vm_admin", "password": "StrongAdminPassword#2026"},
            format="json",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(login_resp.data["role"], "admin")

        # 3. Subsequent container restarts preserve user-changed passwords unless --update-password
        admin_user.set_password("UpdatedInPortal#2027")
        admin_user.save(update_fields=["password"])
        with patch.dict(os.environ, env, clear=False):
            call_command("ensure_superuser", if_configured=True)

        admin_user.refresh_from_db()
        self.assertTrue(admin_user.check_password("UpdatedInPortal#2027"))





