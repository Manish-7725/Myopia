from django.conf import settings
from rest_framework_simplejwt.authentication import JWTAuthentication


class CookieJWTAuthentication(JWTAuthentication):
    """
    An authentication class that extracts the JWT from a cookie.
    """
    def authenticate(self, request):
        cookie_name = settings.SIMPLE_JWT.get("ACCESS_TOKEN_COOKIE", "access_token")
        raw_token = request.COOKIES.get(cookie_name)
        if raw_token is None:
            return super().authenticate(request)

        validated_token = self.get_validated_token(raw_token)
        return self.get_user(validated_token), validated_token
