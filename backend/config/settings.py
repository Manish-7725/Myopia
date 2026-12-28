import os
import sys
from datetime import timedelta
from pathlib import Path
from django.core.exceptions import ImproperlyConfigured
from dotenv import load_dotenv

# Build paths inside the project like this: BASE_DIR / 'subdir'.
BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR.parent / ".env", override=False)


# --------------------------------------------------------------------------- #
# Helpers
# --------------------------------------------------------------------------- #
def env_bool(key: str, default: bool = False) -> bool:
    """Return a boolean from environment with common truthy strings."""
    val = os.getenv(key)
    if val is None:
        return default
    return val.strip().lower() in {"1", "true", "yes", "on"}


def env_list(key: str, default: str = "") -> list[str]:
    """Return a cleaned list from a comma-separated environment value."""
    raw = os.getenv(key, default)
    return [item.strip() for item in raw.split(",") if item.strip()]


# Quick-start development settings - unsuitable for production
# See https://docs.djangoproject.com/en/6.0/howto/deployment/checklist/

# SECURITY WARNING: keep the secret key used in production secret!
SECRET_KEY = os.getenv("SECRET_KEY", "django-insecure-nuclear-option-key-12345")

# SECURITY WARNING: don't run with debug turned on in production!
DEBUG = env_bool("DEBUG", True)
TESTING = "test" in sys.argv or any("pytest" in arg for arg in sys.argv)

# Fail-fast security check: Never allow production deployment with the insecure default key
if not DEBUG and SECRET_KEY == "django-insecure-nuclear-option-key-12345":
    raise ImproperlyConfigured("SECRET_KEY must be set in your .env file for production deployments!")




# Email Configuration
EMAIL_BACKEND = os.getenv('EMAIL_BACKEND', 'django.core.mail.backends.console.EmailBackend' if DEBUG else 'django.core.mail.backends.smtp.EmailBackend')
EMAIL_HOST = os.getenv('EMAIL_HOST', 'smtp.gmail.com')
EMAIL_PORT = int(os.getenv('EMAIL_PORT', '587'))
EMAIL_USE_TLS = env_bool('EMAIL_USE_TLS', True)
EMAIL_HOST_USER = os.getenv('EMAIL_HOST_USER', '')
EMAIL_HOST_PASSWORD = os.getenv('EMAIL_HOST_PASSWORD', '')
DEFAULT_FROM_EMAIL = os.getenv('DEFAULT_FROM_EMAIL', 'Myopia Study <noreply@myopia-study.com>')

# Application definition

INSTALLED_APPS = [
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',

    # Domain Apps
    'backend.core',
    'backend.accounts',
    'backend.clinic',
    'backend.face_recognition',

    # third-party
    'rest_framework',
    'corsheaders',
    'rest_framework.authtoken',
    'rest_framework_simplejwt',
    'rest_framework_simplejwt.token_blacklist',
    'simple_history',
    'drf_spectacular',
    'django_filters',
]

MIDDLEWARE = [
    'backend.config.middleware.NoCacheMiddleware',
    'backend.config.middleware.BrokenPipeLoggingMiddleware',
    'corsheaders.middleware.CorsMiddleware',   # must be high
    'django.middleware.security.SecurityMiddleware',
    "whitenoise.middleware.WhiteNoiseMiddleware",
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'backend.config.middleware.AuditLoggingMiddleware',
    'simple_history.middleware.HistoryRequestMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
]

CORS_ALLOWED_ORIGINS = env_list(
    "CORS_ALLOWED_ORIGINS",
    "http://localhost:3000,http://127.0.0.1:3000,http://127.0.0.1:5500,http://localhost:8000,http://127.0.0.1:8000,",
)
CORS_ALLOW_ALL_ORIGINS = False
# Must be True to allow the frontend to send HttpOnly auth cookies.
# The browser will block requests with `credentials: 'include'` if this is False.
CORS_ALLOW_CREDENTIALS = True

# In production, set CORS_ALLOWED_ORIGINS in your .env file to a comma-separated list of your frontend domains.
# Example: CORS_ALLOWED_ORIGINS=https://your-frontend-domain.com,https://www.your-frontend-domain.com


# Static and templates (simple)
STATIC_URL = "/static/"
STATIC_ROOT = BASE_DIR / "staticfiles"
STATIC_ROOT.mkdir(parents=True, exist_ok=True)

GCS_BUCKET_NAME = os.getenv("GCS_BUCKET_NAME", "").strip()
GCS_EXPORT_URL_EXPIRATION_SECONDS = int(os.getenv("GCS_EXPORT_URL_EXPIRATION_SECONDS") or "900")
GCS_SIGNING_SERVICE_ACCOUNT_EMAIL = os.getenv("GCS_SIGNING_SERVICE_ACCOUNT_EMAIL", "").strip()

STORAGES = {
    "default": (
        {
            "BACKEND": "storages.backends.gcloud.GoogleCloudStorage",
            "OPTIONS": {
                "bucket_name": GCS_BUCKET_NAME,
                "default_acl": None,
                "querystring_auth": True,
                "expiration": timedelta(seconds=GCS_EXPORT_URL_EXPIRATION_SECONDS),
            },
        }
        if GCS_BUCKET_NAME
        else {
            "BACKEND": "django.core.files.storage.FileSystemStorage",
        }
    ),
    "staticfiles": {
        "BACKEND": (
            "whitenoise.storage.CompressedManifestStaticFilesStorage"
            if (not DEBUG and not TESTING)
            else "whitenoise.storage.CompressedStaticFilesStorage"
        ),
    },
}

STATICFILES_DIRS = [
    ("css", BASE_DIR.parent / "frontend" / "css"),
    ("js", BASE_DIR.parent / "frontend" / "js"),
]

# If you will serve frontend from /var/www/myopia_frontend in production, set STATICFILES_DIRS accordingly.


# REST Framework + JWT
REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': (
        'backend.accounts.authentication.CookieJWTAuthentication',

    ),
    'DEFAULT_PERMISSION_CLASSES': (
        'rest_framework.permissions.IsAuthenticated',
    ),
    'DEFAULT_THROTTLE_CLASSES': [
        'rest_framework.throttling.AnonRateThrottle',
        'rest_framework.throttling.UserRateThrottle',
        'rest_framework.throttling.ScopedRateThrottle',
    ],
    'DEFAULT_THROTTLE_RATES': {
        'anon': os.getenv('THROTTLE_RATE_ANON', '100/day'),
        'user': os.getenv('THROTTLE_RATE_USER', '5000/day'),
        'auth': os.getenv('THROTTLE_RATE_AUTH', '20/minute'),
        'face_register': os.getenv('THROTTLE_RATE_FACE_REGISTER', '200/hour'),
        'face_identify': os.getenv('THROTTLE_RATE_FACE_IDENTIFY', '300/hour'),
        'face_detect': os.getenv('THROTTLE_RATE_FACE_DETECT', '300/hour'),
        'face_analyze': os.getenv('THROTTLE_RATE_FACE_ANALYZE', '200/hour'),
        'otp': os.getenv('THROTTLE_RATE_OTP', '5/minute'),
    },

    'DEFAULT_FILTER_BACKENDS': (
        'django_filters.rest_framework.DjangoFilterBackend',
    ),
    'DEFAULT_PAGINATION_CLASS': 'rest_framework.pagination.PageNumberPagination',    'PAGE_SIZE': 50,
    'DEFAULT_SCHEMA_CLASS': 'drf_spectacular.openapi.AutoSchema',
    'NUM_PROXIES': int (os.getenv('NUM_PROXIES')or  ('0' if DEBUG
    else '1')),
}

SPECTACULAR_SETTINGS = {
    'TITLE': 'Myopia Study API',
    'DESCRIPTION': 'API for managing clinical data in the Myopia research study.',
    'VERSION': '1.0.0',
    'SERVE_INCLUDE_SCHEMA': False,
    'COMPONENT_SPLIT_REQUEST': True,
    'SERVE_PERMISSIONS': ['backend.core.permissions.IsAdmin'],
}

SIMPLE_JWT = {
    'ACCESS_TOKEN_LIFETIME': timedelta(minutes=15),
    'REFRESH_TOKEN_LIFETIME': timedelta(days=7),
    'ROTATE_REFRESH_TOKENS': True,
    # Keep Bearer enabled so DRF can return a valid WWW-Authenticate header
    # on unauthenticated requests, even though cookie auth is the primary path.
    'AUTH_HEADER_TYPES': ('Bearer',),
    'ACCESS_TOKEN_COOKIE': 'access_token',
    'REFRESH_TOKEN_COOKIE': 'refresh_token',
    'BLACKLIST_AFTER_ROTATION': True,
    'SAMESITE': 'Lax',
    'COOKIE_HTTP_ONLY': True,
    'COOKIE_SECURE': not DEBUG,
}

# Client session caps & web idle policy (enforced in accounts/services.py and frontend/js/utils.js)
WEB_MAX_SESSION_HOURS = int(os.getenv('WEB_MAX_SESSION_HOURS', '12'))
MOBILE_MAX_SESSION_DAYS = int(os.getenv('MOBILE_MAX_SESSION_DAYS', '7'))
WEB_IDLE_TIMEOUT_MINUTES = int(os.getenv('WEB_IDLE_TIMEOUT_MINUTES', '15'))
WEB_IDLE_REMINDER_START_MINUTES = int(os.getenv('WEB_IDLE_REMINDER_START_MINUTES', '10'))
WEB_IDLE_REMINDER_COUNT = int(os.getenv('WEB_IDLE_REMINDER_COUNT', '2'))


ROOT_URLCONF = 'backend.config.urls'

LOGIN_URL = '/login/'
LOGIN_REDIRECT_URL = '/user-dashboard/'
LOGOUT_REDIRECT_URL = '/login/'

# Timezone & other
TIME_ZONE = 'Asia/Kolkata'
USE_TZ = True

# Include the production IP by default; override via .env if needed
ALLOWED_HOSTS = ["*"] if DEBUG else env_list("ALLOWED_HOSTS", "localhost,127.0.0.1,10.0.2.2")
# In production, set ALLOWED_HOSTS in your .env file to a comma-separated list of your domain names.
# Example: ALLOWED_HOSTS=.your-domain.com,your-domain.com

CSRF_TRUSTED_ORIGINS = env_list(
    "CSRF_TRUSTED_ORIGINS",
    "http://127.0.0.1,http://localhost,http://127.0.0.1:8000,http://localhost:8000,http://127.0.0.1:5500,http://127.0.0.1:3000,http://localhost:3000",
)


TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [BASE_DIR.parent / "frontend" / "html"],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
            ],
        },
    },
]

WSGI_APPLICATION = 'backend.config.wsgi.application'
ASGI_APPLICATION = 'backend.config.asgi.application'

# Database Configuration
# Uses PostgreSQL if DB_NAME is set in .env; otherwise falls back to SQLite.
DB_NAME = os.getenv('DB_NAME')
if DB_NAME:
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.postgresql',
            'NAME': DB_NAME,
            'USER': os.getenv('DB_USER', 'myopia_user'),
            'PASSWORD': os.getenv('DB_PASSWORD', ''),
            'HOST': os.getenv('DB_HOST', 'localhost'),
            'PORT': os.getenv('DB_PORT', '5432'),
            'CONN_MAX_AGE': int(os.getenv('DB_CONN_MAX_AGE', '600')),  # Connection pooling: 10 mins
            'CONN_HEALTH_CHECKS': True,
        }
    }

else:
    if not DEBUG:
        raise ImproperlyConfigured("DB_NAME must be set when DEBUG=False!")
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.sqlite3',
            'NAME': BASE_DIR / 'db.sqlite3',
        }
    }

# Password validation
# https://docs.djangoproject.com/en/6.0/ref/settings/#auth-password-validators

AUTH_PASSWORD_VALIDATORS = [
    {
        'NAME': 'django.contrib.auth.password_validation.UserAttributeSimilarityValidator',
    },
    {
        'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator',
    },
    {
        'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator',
    },
    {
        'NAME': 'django.contrib.auth.password_validation.NumericPasswordValidator',
    },
]

# Cache Configuration
# Uses Memorystore / Redis when REDIS_URL is set (required for multi-instance production);
# falls back to LocMemCache for single-process local development and tests.
REDIS_URL = os.getenv("REDIS_URL", "").strip()
if REDIS_URL:
    CACHES = {
        "default": {
            "BACKEND": "django_redis.cache.RedisCache",
            "LOCATION": REDIS_URL,
            "OPTIONS": {
                "CLIENT_CLASS": "django_redis.client.DefaultClient",
                "SOCKET_CONNECT_TIMEOUT": 5,
                "SOCKET_TIMEOUT": 5,
            },
            "KEY_PREFIX": "myopia",
            "TIMEOUT": 3600,
        }
    }
else:
    CACHES = {
        "default": {
            "BACKEND": "django.core.cache.backends.locmem.LocMemCache",
            "LOCATION": "myopia-cache",
            "OPTIONS": {
                "MAX_ENTRIES": 1000,
            },
            "KEY_PREFIX": "myopia",
            "TIMEOUT": 3600,
        }
    }
# https://docs.djangoproject.com/en/6.0/howto/static-files/

MEDIA_URL = '/media/'
MEDIA_ROOT = BASE_DIR / 'media'


# ============================================================================ #
# PRODUCTION SECURITY SETTINGS
# ============================================================================ #

# These settings should be enabled only in production, where the site is
# actually served over HTTPS. Keeping them on during local development causes
# browsers to upgrade requests to HTTPS, which Django's dev server does not
# support.
USE_HTTPS_IN_PRODUCTION = not DEBUG

# Ensures that session cookies are only sent over a secure (HTTPS) connection.
SESSION_COOKIE_SECURE = USE_HTTPS_IN_PRODUCTION

# Ensures that the CSRF cookie is only sent over a secure (HTTPS) connection.
CSRF_COOKIE_SECURE = USE_HTTPS_IN_PRODUCTION

# If set to True, all non-HTTPS requests will be redirected to HTTPS.
# Before enabling this, ensure that your site is properly configured to handle
# SSL/TLS connections, otherwise you may lock yourself out.
SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")
SECURE_SSL_REDIRECT = USE_HTTPS_IN_PRODUCTION
SECURE_REDIRECT_EXEMPT = [r"^healthz/$"]

# HTTP Strict Transport Security (HSTS)
# Tells the browser to always use HTTPS for your domain for the specified duration.
# This helps prevent man-in-the-middle attacks. Start with a small value (e.g., 3600 for 1 hour)
# and increase it once you are confident that HTTPS is working correctly.
# A common value for production is 2592000 (30 days).
SECURE_HSTS_SECONDS = 2592000 if USE_HTTPS_IN_PRODUCTION else 0
SECURE_HSTS_INCLUDE_SUBDOMAINS = USE_HTTPS_IN_PRODUCTION
SECURE_HSTS_PRELOAD = USE_HTTPS_IN_PRODUCTION


# ============================================================================ #
# LOGGING CONFIGURATION
# ============================================================================ #

LOGGING_HANDLERS = {
    'console': {
        'class': 'logging.StreamHandler',
    },
}
if DEBUG:
    LOGGING_HANDLERS['audit_file'] = {
        'level': 'INFO',
        'class': 'logging.FileHandler',
        'filename': BASE_DIR / 'audit.log',
        'formatter': 'audit_format',
    }

LOGGING = {
    'version': 1,
    'disable_existing_loggers': False,
    'formatters': {
        'audit_format': {
            'format': '{asctime} {levelname} {message}',
            'style': '{',
        },
    },
    'handlers': LOGGING_HANDLERS,
    'root': {
        'handlers': ['console'],
        'level': 'WARNING',
    },
    'loggers': {
        'django': {
            'handlers': ['console'],
            'level': os.getenv('DJANGO_LOG_LEVEL', 'INFO'),
            'propagate': False,
        },
        'audit': {
            'handlers': ['audit_file', 'console'] if DEBUG else ['console'],
            'level': 'INFO',
            'propagate': False,
        },
    },
}

# Allow up to 6 MB JSON/form request bodies so 5 MB base64 camera uploads reach
# application-level validation and return structured JSON errors.
DATA_UPLOAD_MAX_MEMORY_SIZE = 6 * 1024 * 1024


