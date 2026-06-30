"""Authentication service helpers."""

from django.contrib.sessions.models import Session
from django.utils.timezone import now
from django.conf import settings

def invalidate_user_sessions(user):
    """Remove all server-side Django sessions for a specific user."""
    user_id = str(user.id)
    for session in Session.objects.filter(expire_date__gte=now()).iterator():
        if session.get_decoded().get("_auth_user_id") == user_id:
            session.delete()


def set_auth_cookies(response, access_token, refresh_token):
    """
    Sets access and refresh tokens as HttpOnly cookies in the response.
    """
    access_token_age = settings.SIMPLE_JWT['ACCESS_TOKEN_LIFETIME'].total_seconds()
    refresh_token_age = settings.SIMPLE_JWT['REFRESH_TOKEN_LIFETIME'].total_seconds()

    response.set_cookie(
        'access_token',
        access_token,
        max_age=access_token_age,
        httponly=True,
        secure=not settings.DEBUG,
        samesite='Lax'
    )
    response.set_cookie(
        'refresh_token',
        refresh_token,
        max_age=refresh_token_age,
        httponly=True,
        secure=not settings.DEBUG,
        samesite='Lax'
    )
    return response
