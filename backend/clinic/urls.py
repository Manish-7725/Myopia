"""URL routing for the clinic application (Students, Visits, and Forms)."""

from django.urls import path
from backend.clinic import views as clinic_views

urlpatterns = [
    # User Dashboard & Patients
    path("user/overview/", clinic_views.user_dashboard_overview, name="user-overview"),
    path("user/students/", clinic_views.user_students, name="user-students"),
    path("user/student/<str:student_id>/details/", clinic_views.user_student_detail, name="user-student-detail"),
    path("user/student/<str:student_id>/visits/", clinic_views.user_student_visits, name="user-student-visits"),
    path("user/forms/", clinic_views.user_forms, name="user-forms"),
    path("user/recent-activity/", clinic_views.user_recent_activity, name="user-recent-activity"),
    path("user/followups/", clinic_views.user_followups, name="user-followups"),

    # Clinical Forms
    path("forms/questions/", clinic_views.form_questions, name="form-questions"),
    path("forms/submit-student/", clinic_views.submit_student_form, name="submit-student"),
    path("forms/submit-followup/", clinic_views.submit_followup_form, name="submit-followup"),
]