from django.db import models
from django.conf import settings

from .otp import EmailOTP

__all__ = ["Profile", "EmailOTP"]

class Profile(models.Model):
    user = models.OneToOneField(settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name ="profile",)
    email_verified = models.BooleanField(default=False)
    token_version = models.PositiveIntegerField(default=1)

    def __str__(self) -> str:
        return f"{self.user.username} - verified={self.email_verified}"

    