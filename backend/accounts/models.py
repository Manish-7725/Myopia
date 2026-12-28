from django.conf import settings
from django.db import models

from .otp import EmailOTP

# Database-level functional Lower() unique indexes enforced on auth_user via
# migration 0006_case_insensitive_user_unique_indexes.
AUTH_USER_USERNAME_LOWER_INDEX = "auth_user_username_lower_uniq"
AUTH_USER_EMAIL_LOWER_INDEX = "auth_user_email_lower_uniq"
USERNAME_MAX_LENGTH = 150

__all__ = [
    "Profile",
    "EmailOTP",
    "AUTH_USER_USERNAME_LOWER_INDEX",
    "AUTH_USER_EMAIL_LOWER_INDEX",
    "USERNAME_MAX_LENGTH",
]


class Profile(models.Model):
    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="profile",
    )
    email_verified = models.BooleanField(default=False)
    token_version = models.PositiveIntegerField(default=1)

    def __str__(self) -> str:
        return f"{self.user.username} - verified={self.email_verified}"
