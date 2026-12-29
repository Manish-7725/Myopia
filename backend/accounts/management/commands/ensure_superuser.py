"""Idempotently bootstrap a verified initial superuser from environment variables."""

import os

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from backend.accounts.models import Profile
from backend.accounts.services import validate_username_value


class Command(BaseCommand):
    help = (
        "Idempotently create or verify a superuser (with Profile.email_verified=True) "
        "using DJANGO_SUPERUSER_USERNAME, DJANGO_SUPERUSER_EMAIL, and DJANGO_SUPERUSER_PASSWORD."
    )

    def add_arguments(self, parser):
        parser.add_argument(
            "--username",
            default=None,
            help="Admin username (defaults to DJANGO_SUPERUSER_USERNAME).",
        )
        parser.add_argument(
            "--email",
            default=None,
            help="Admin email (defaults to DJANGO_SUPERUSER_EMAIL).",
        )
        parser.add_argument(
            "--if-configured",
            action="store_true",
            help="Exit 0 quietly when DJANGO_SUPERUSER_USERNAME / PASSWORD are not set.",
        )
        parser.add_argument(
            "--update-password",
            action="store_true",
            help="Overwrite password even if the superuser already exists.",
        )

    def handle(self, *args, **options):
        raw_username = (
            options["username"]
            if options["username"] is not None
            else os.getenv("DJANGO_SUPERUSER_USERNAME", "")
        ).strip()
        raw_email = (
            options["email"]
            if options["email"] is not None
            else os.getenv("DJANGO_SUPERUSER_EMAIL", "")
        ).strip()
        raw_password = os.getenv("DJANGO_SUPERUSER_PASSWORD", "")

        if not raw_username or not raw_password:
            if options["if_configured"]:
                return
            raise CommandError(
                "DJANGO_SUPERUSER_USERNAME and DJANGO_SUPERUSER_PASSWORD must be set."
            )

        try:
            username = validate_username_value(raw_username)
        except ValueError as exc:
            raise CommandError(str(exc)) from exc

        User = get_user_model()
        with transaction.atomic():
            user = User.objects.filter(username__iexact=username).first()
            if user is None and raw_email:
                user = User.objects.filter(email__iexact=raw_email).first()

            created = user is None
            if created:
                try:
                    validate_password(raw_password, User(username=username, email=raw_email))
                except DjangoValidationError as exc:
                    raise CommandError("; ".join(exc.messages)) from exc

                user = User.objects.create_superuser(
                    username=username,
                    email=raw_email,
                    password=raw_password,
                )
            else:
                updated_fields = []
                if not user.is_staff:
                    user.is_staff = True
                    updated_fields.append("is_staff")
                if not user.is_superuser:
                    user.is_superuser = True
                    updated_fields.append("is_superuser")
                if not user.is_active:
                    user.is_active = True
                    updated_fields.append("is_active")
                if raw_email and not user.email:
                    user.email = raw_email
                    updated_fields.append("email")
                if options["update_password"]:
                    try:
                        validate_password(raw_password, user)
                    except DjangoValidationError as exc:
                        raise CommandError("; ".join(exc.messages)) from exc
                    user.set_password(raw_password)
                    updated_fields.append("password")
                if updated_fields:
                    user.save(update_fields=updated_fields)

            Profile.objects.update_or_create(
                user=user,
                defaults={"email_verified": True},
            )

        action = "Created" if created else "Verified existing"
        self.stdout.write(self.style.SUCCESS(f"{action} superuser '{user.username}'."))
