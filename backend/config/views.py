from django.shortcuts import render, redirect

def home_view(request):
    return redirect('login')

def login_view(request):
    return render(request, 'login.html')

def signup_view(request):
    return render(request, 'signup.html')

def admin_dashboard_view(request):
    return render(request, 'admin_dash.html')

def user_dashboard_view(request):
    return render(request, 'user_dash.html')
