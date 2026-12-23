from django.urls import path
from . import views

urlpatterns = [
    path('register/', views.register_face, name='face_register'),
    path('identify/', views.identify_face, name='face_identify'),
    path('detect-multiple/', views.detect_multiple_faces, name='face_detect_multiple'),
    path('analyze-eye/', views.analyze_eye_image, name='face_analyze_eye'),
]
