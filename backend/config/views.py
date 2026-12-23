from django.shortcuts import redirect, render
from django.views.decorators.csrf import ensure_csrf_cookie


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
