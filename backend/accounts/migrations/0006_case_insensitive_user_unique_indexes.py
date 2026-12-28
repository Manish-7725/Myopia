"""Enforce case-insensitive unique username and non-empty email indexes on auth_user."""

from django.conf import settings
from django.db import migrations

from backend.accounts.models import (
    AUTH_USER_EMAIL_LOWER_INDEX,
    AUTH_USER_USERNAME_LOWER_INDEX,
)


def _assert_no_case_insensitive_duplicates(apps, schema_editor):
    """Fail with an actionable error if legacy case-variant duplicates exist in auth_user."""
    with schema_editor.connection.cursor() as cursor:
        cursor.execute(
            "SELECT LOWER(username), COUNT(*) FROM auth_user "
            "GROUP BY LOWER(username) HAVING COUNT(*) > 1"
        )
        dup_usernames = cursor.fetchall()
        if dup_usernames:
            sample = ", ".join(f"{val!r} ({cnt} rows)" for val, cnt in dup_usernames[:5])
            raise RuntimeError(
                f"Cannot create {AUTH_USER_USERNAME_LOWER_INDEX}: duplicate case-insensitive "
                f"usernames exist in auth_user ({sample}). Deduplicate them before migrating."
            )

        cursor.execute(
            "SELECT LOWER(email), COUNT(*) FROM auth_user "
            "WHERE email <> '' GROUP BY LOWER(email) HAVING COUNT(*) > 1"
        )
        dup_emails = cursor.fetchall()
        if dup_emails:
            sample = ", ".join(f"{val!r} ({cnt} rows)" for val, cnt in dup_emails[:5])
            raise RuntimeError(
                f"Cannot create {AUTH_USER_EMAIL_LOWER_INDEX}: duplicate case-insensitive "
                f"emails exist in auth_user ({sample}). Deduplicate them before migrating."
            )


class Migration(migrations.Migration):

    dependencies = [
        ("accounts", "0005_remove_emailotp_accounts_em_user_id_214752_idx_and_more"),
        ("auth", "0012_alter_user_first_name_max_length"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.RunPython(
            _assert_no_case_insensitive_duplicates,
            migrations.RunPython.noop,
        ),
        migrations.RunSQL(
            sql=[
                (
                    f"CREATE UNIQUE INDEX IF NOT EXISTS {AUTH_USER_USERNAME_LOWER_INDEX} "
                    "ON auth_user (LOWER(username));"
                ),
                (
                    f"CREATE UNIQUE INDEX IF NOT EXISTS {AUTH_USER_EMAIL_LOWER_INDEX} "
                    "ON auth_user (LOWER(email)) WHERE email <> '';"
                ),
            ],
            reverse_sql=[
                f"DROP INDEX IF EXISTS {AUTH_USER_USERNAME_LOWER_INDEX};",
                f"DROP INDEX IF EXISTS {AUTH_USER_EMAIL_LOWER_INDEX};",
            ],
        ),
    ]
