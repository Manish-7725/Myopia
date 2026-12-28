from django.db import connection
from django.http import JsonResponse
from django.shortcuts import redirect, render
from django.views.decorators.csrf import ensure_csrf_cookie


def healthz_view(request):
    """Lightweight liveness/readiness probe exempted from SECURE_SSL_REDIRECT."""
    try:
        with connection.cursor() as cursor:
            cursor.execute("SELECT 1")
        return JsonResponse({"status": "ok"}, status=200)
    except Exception:
        return JsonResponse({"status": "error", "database": "unavailable"}, status=503)


def home_view(request):
    return redirect('login')


@ensure_csrf_cookie
def login_view(request):
    return render(request, 'login.html')


@ensure_csrf_cookie
def signup_view(request):
    return render(request, 'signup.html')


@ensure_csrf_cookie
def admin_dashboard_view(request):
    return render(request, 'admin_dash.html')


@ensure_csrf_cookie
def user_dashboard_view(request):
    return render(request, 'user_dash.html')
