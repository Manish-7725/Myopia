"""Email OTP model and service for signup verification."""

import logging
import random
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
    """A one-time password sent via email for signup verification."""

    user = models.ForeignKey(
        User,
        on_delete=models.CASCADE,
        related_name='otps',
    )
    code = models.CharField(max_length=OTP_LENGTH)
    created_at = models.DateTimeField(auto_now_add=True)
    expires_at = models.DateTimeField()
    is_used = models.BooleanField(default=False)
    attempts = models.PositiveIntegerField(default=0)

    class Meta:
        ordering = ['-created_at']
        indexes = [
            models.Index(fields=['user', '-created_at']),
        ]

    def __str__(self):
        return f"OTP for {self.user} (used={self.is_used})"

    @property
    def is_expired(self):
        return now() > self.expires_at

    @property
    def is_locked(self):
        return self.attempts >= OTP_MAX_ATTEMPTS


# ─── Service functions ───────────────────────────────────────────────────────

def _generate_code() -> str:
    """Generate a random 6-digit numeric OTP code."""
    return ''.join(random.choices(string.digits, k=OTP_LENGTH))


def generate_otp(user) -> EmailOTP:
    """
    Create a new OTP for the given user, invalidate any previous unused OTPs,
    and send the code via email.

    Returns the created EmailOTP instance.
    """
    # Invalidate all previous unused OTPs for this user
    EmailOTP.objects.filter(user=user, is_used=False).update(is_used=True)

    code = _generate_code()
    otp = EmailOTP.objects.create(
        user=user,
        code=code,
        expires_at=now() + timedelta(minutes=OTP_EXPIRY_MINUTES),
    )

    # Send the email
    subject = 'Myopia Study — Verify your email'
    message = (
        f'Hi {user.first_name or user.username},\n\n'
        f'Your verification code is: {code}\n\n'
        f'This code expires in {OTP_EXPIRY_MINUTES} minutes.\n\n'
        f'If you did not sign up for the Myopia Study app, please ignore this email.'
    )

    try:
        send_mail(
            subject=subject,
            message=message,
            from_email=settings.DEFAULT_FROM_EMAIL,
            recipient_list=[user.email],
            fail_silently=False,
        )
        logger.info("OTP email sent to %s", user.email)
    except Exception:
        logger.exception("Failed to send OTP email to %s", user.email)
        raise

    return otp


def verify_otp(user, code: str) -> tuple[bool, str | None]:
    """
    Validate an OTP code for the given user.

    Returns (success, error_message).
    On success, activates the user account and marks email as verified.
    """
    otp = (
        EmailOTP.objects
        .filter(user=user, is_used=False)
        .order_by('-created_at')
        .first()
    )

    if otp is None:
        return False, 'No pending OTP found. Please request a new one.'

    if otp.is_locked:
        return False, 'Too many failed attempts. Please request a new OTP.'

    if otp.is_expired:
        return False, 'OTP has expired. Please request a new one.'

    if otp.code != code.strip():
        otp.attempts += 1
        otp.save(update_fields=['attempts'])
        remaining = OTP_MAX_ATTEMPTS - otp.attempts
        if remaining <= 0:
            return False, 'Too many failed attempts. Please request a new OTP.'
        return False, f'Invalid OTP. {remaining} attempt(s) remaining.'

    # Success — activate the user
    with transaction.atomic():
        otp.is_used = True
        otp.save(update_fields=['is_used'])

        user.is_active = True
        user.save(update_fields=['is_active'])

        profile = getattr(user, 'profile', None)
        if profile:
            profile.email_verified = True
            profile.save(update_fields=['email_verified'])

    return True, None


def can_resend(user) -> tuple[bool, int]:
    """
    Check if enough time has passed since the last OTP was sent.

    Returns (allowed, seconds_remaining).
    """
    latest = (
        EmailOTP.objects
        .filter(user=user)
        .order_by('-created_at')
        .first()
    )

    if latest is None:
        return True, 0

    elapsed = (now() - latest.created_at).total_seconds()
    if elapsed >= OTP_RESEND_COOLDOWN_SECONDS:
        return True, 0

    return False, int(OTP_RESEND_COOLDOWN_SECONDS - elapsed)
