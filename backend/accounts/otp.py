"""Email OTP model and service for signup verification."""

import logging
import secrets
import string

from django.conf import settings
from django.core.mail import send_mail
from django.db import models, transaction
from django.template.loader import render_to_string
from django.utils.timezone import now, timedelta

logger = logging.getLogger(__name__)

User = settings.AUTH_USER_MODEL

# ─── Configuration ───────────────────────────────────────────────────────────

OTP_LENGTH = 6
OTP_EXPIRY_MINUTES = 10
OTP_MAX_ATTEMPTS = 5
OTP_RESEND_COOLDOWN_SECONDS = 60


# ─── Model ───────────────────────────────────────────────────────────────────

class EmailOTP(models.Model):
    """A one-time password sent via email for signup verification or password reset."""

    PURPOSE_SIGNUP = 'signup'
    PURPOSE_PASSWORD_RESET = 'password_reset'
    PURPOSE_CHOICES = [
        (PURPOSE_SIGNUP, 'Signup Verification'),
        (PURPOSE_PASSWORD_RESET, 'Password Reset'),
    ]

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name='otps',
    )
    purpose = models.CharField(
        max_length=20,
        choices=PURPOSE_CHOICES,
        default=PURPOSE_SIGNUP,
    )
    code = models.CharField(max_length=OTP_LENGTH)
    created_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField()
    is_used = models.BooleanField(default=False)
    attempts = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['user', 'purpose', '-created_at']),
        ]

    def __str__(self):
        return f"OTP({self.purpose}) for {self.user} (used={self.is_used})"

    @property
    def is_expired(self):
        return now() > self.expires_at

    @property
    def is_locked(self):
        return self.attempts >= OTP_MAX_ATTEMPTS


# ─── Service functions ───────────────────────────────────────────────────────

def _generate_code() -> str:
    """Generate a cryptographically secure 6-digit numeric OTP code."""
    return ''.join(secrets.choice(string.digits) for _ in range(OTP_LENGTH))


def _create_and_send_otp(
    user,
    *,
    purpose: str,
    subject: str,
    message_template: str,
    log_context: str,
) -> EmailOTP:
    """Create a fresh OTP without holding DB locks across SMTP network I/O.

    Prior unused OTPs for the same purpose remain valid if SMTP fails, and the
    unsent row is deleted so callers can safely retry.
    """
    code = _generate_code()
    otp = EmailOTP.objects.create(
        user=user,
        purpose=purpose,
        code=code,
        expires_at=now() + timedelta(minutes=OTP_EXPIRY_MINUTES),
    )
    try:
        send_mail(
            subject=subject,
            message=message_template.format(
                recipient=user.first_name or user.username,
                code=code,
                expiry=OTP_EXPIRY_MINUTES,
            ),
            from_email=settings.DEFAULT_FROM_EMAIL,
            recipient_list=[user.email],
            fail_silently=False,
        )
        logger.info("%s email sent to %s", log_context, user.email)
    except Exception:
        EmailOTP.objects.filter(pk=otp.pk).delete()
        logger.exception("Failed to send %s email to %s", log_context, user.email)
        raise

    with transaction.atomic():
        EmailOTP.objects.filter(
            user=user,
            purpose=purpose,
            is_used=False,
        ).exclude(pk=otp.pk).update(is_used=True)
    return otp


def generate_otp(user) -> EmailOTP:
    """Create and email a signup-verification OTP, invalidating older signup OTPs on send."""
    return _create_and_send_otp(
        user,
        purpose=EmailOTP.PURPOSE_SIGNUP,
        subject='Myopia Study — Verify your email',
        message_template=(
            'Hi {recipient},\n\n'
            'Your verification code is: {code}\n\n'
            'This code expires in {expiry} minutes.\n\n'
            'If you did not sign up for the Myopia Study app, please ignore this email.'
        ),
        log_context='OTP',
    )


def generate_password_reset_otp(user) -> EmailOTP:
    """Create and email a password-reset OTP, invalidating older reset OTPs on send."""
    return _create_and_send_otp(
        user,
        purpose=EmailOTP.PURPOSE_PASSWORD_RESET,
        subject='Myopia Study — Password Reset Code',
        message_template=(
            'Hi {recipient},\n\n'
            'Your password reset verification code is: {code}\n\n'
            'This code expires in {expiry} minutes.\n\n'
            'If you did not request a password reset, please ignore this email or contact study support.'
        ),
        log_context='Password reset OTP',
    )


def verify_otp(
    user,
    code: str,
    *,
    purpose: str = EmailOTP.PURPOSE_SIGNUP,
    consume: bool = True,
) -> tuple[bool, str | None]:
    """
    Validate a purpose-scoped OTP code for the given user with atomic row locking.
    Prevents race conditions, brute-force bypasses, cross-flow reuse, and timing attacks.
    When `consume=False`, checks validity without consuming the OTP or activating the user.
    """
    with transaction.atomic():
        # select_for_update() acquires an exclusive lock on this OTP row
        otp = (
            EmailOTP.objects
            .select_for_update()
            .filter(user=user, purpose=purpose, is_used=False)
            .order_by('-created_at')
            .first()
        )

        if otp is None:
            return False, 'No pending OTP found. Please request a new one.'

        if otp.is_locked:
            return False, 'Too many failed attempts. Please request a new OTP.'

        if otp.is_expired:
            return False, 'OTP has expired. Please request a new one.'

        # Constant-time comparison prevents timing attacks
        if not secrets.compare_digest(otp.code, code.strip()):
            # Atomic in-database increment
            EmailOTP.objects.filter(id=otp.id).update(attempts=models.F('attempts') + 1)
            otp.refresh_from_db(fields=['attempts'])
            remaining = OTP_MAX_ATTEMPTS - otp.attempts
            if remaining <= 0:
                return False, 'Too many failed attempts. Please request a new OTP.'
            return False, f'Invalid OTP. {remaining} attempt(s) remaining.'

        if consume:
            profile =getattr (user, 'profile', None)
            if purpose == EmailOTP.PURPOSE_SIGNUP and profile and profile.email_verified:
                # Admin-blocked accounts keep email_verified = True and must not self-reactivate.
                return False, 'Account is disabled. Please contact an administrator.'
            otp.is_used = True
            otp.save(update_fields=['is_used'])

            if purpose == EmailOTP.PURPOSE_SIGNUP:
                if not user.is_active:
                    user.is_active = True
                    user.save(update_fields=['is_active'])

                profile = getattr(user, 'profile', None)
                if profile and not profile.email_verified:
                    profile.email_verified = True
                    profile.save(update_fields=['email_verified'])

    return True, None


def can_resend(user, *, purpose: str | None = None) -> tuple[bool, int]:
    """
    Check if enough time has passed since the last OTP was sent.

    Returns (allowed, seconds_remaining).
    """
    with transaction.atomic():
        qs = EmailOTP.objects.select_for_update().filter(user=user)
        if purpose is not None:
            qs = qs.filter(purpose=purpose)
        latest = qs.order_by('-created_at').first()

    if latest is None:
        return True, 0

    elapsed = (now() - latest.created_at).total_seconds()
    if elapsed >= OTP_RESEND_COOLDOWN_SECONDS:
        return True, 0

    return False, int(OTP_RESEND_COOLDOWN_SECONDS - elapsed)
