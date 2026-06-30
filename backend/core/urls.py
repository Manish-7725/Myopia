from django.urls import path, include
from rest_framework.routers import DefaultRouter

from backend.clinic import views as clinic_views
from backend.core import views as admin
from backend.accounts import views as auth

router = DefaultRouter()
router.register(r'admin/users', admin.UserViewSet, basename='user')

urlpatterns = [

    # Auth (web / cookie-based)
    path('login/', auth.login_api, name='api-login'),
    path('signup/', auth.signup_api, name='api-signup'),
    path('signup/verify-otp/', auth.verify_otp_api, name='api-verify-otp'),
    path('signup/resend-otp/', auth.resend_otp_api, name='api-resend-otp'),
    path('signup/status/', auth.check_user_status, name='api-signup-status'),
    path('logout/', auth.logout_api, name='api-logout'),
    path('auth/logout/', auth.logout_api, name='api-auth-logout'),
    path('token/refresh/', auth.refresh_token_api, name='api-token-refresh'),
    path('user/profile/', auth.user_profile, name='user-profile'),
    path('admin/profile/', auth.admin_profile, name='admin-profile'),

    # (Mobile / Flutter apps now use the standard /login/ and /logout/ endpoints above)

    # User Dashboard
    path("user/overview/", clinic_views.user_dashboard_overview, name='user-overview'),
    path("user/students/", clinic_views.user_students, name='user-students'),
    path("user/student/<str:student_id>/details/", clinic_views.user_student_detail, name='user-student-detail'),
    path("user/student/<str:student_id>/visits/", clinic_views.user_student_visits, name='user-student-visits'),
    path("user/forms/", clinic_views.user_forms, name='user-forms'),
    path("user/recent-activity/", clinic_views.user_recent_activity, name='user-recent-activity'),
    path("user/followups/", clinic_views.user_followups, name='user-followups'),

    # Forms
    path("forms/questions/", clinic_views.form_questions, name='form-questions'),
    path("forms/submit-student/", clinic_views.submit_student_form, name='submit-student'),
    path("forms/submit-followup/", clinic_views.submit_followup_form, name='submit-followup'),
    # End Forms

    # Admin Dashboard
    path("", include(router.urls)),
    path("admin/overview/", admin.admin_overview),
    path("admin/recent-activity/", admin.admin_recent_activity),
    path("admin/students/", admin.admin_students_list),
    path("admin/student/<str:student_id>/", admin.admin_student_detail),
    path("admin/forms/", admin.admin_forms_list),
    path("admin/forms/<int:form_id>/", admin.admin_form_detail),
    path("admin/form-questions/", admin.admin_form_questions, name="admin-form-questions"),
    path("admin/form-questions/<int:question_id>/", admin.admin_form_question_detail, name="admin-form-question-detail"),
    path("admin/followups/", admin.admin_followups_list),
    path("admin/followups/<int:followup_id>/", admin.admin_followup_detail),
    path("admin/user/<int:user_id>/reset-password/", admin.admin_reset_password, name='admin-reset-password'),    
    path("admin/user/<int:user_id>/force-logout/", admin.admin_force_logout, name='admin-force-logout'),
    
    # Advanced Query Builder
    path("admin/query-builder/", admin.AdvancedQueryBuilderView.as_view(), name='query-builder'),

    # Export/Import 
    path("admin/export/excel/", admin.ExportClinicalDataView.as_view(), name='export-excel'),
    path("admin/export/ml-ready/", admin.ExportMLDataView.as_view(), name='export-ml-ready'),
    path("admin/export/student/<str:student_id>/", admin.ExportStudentDataView.as_view(), name='export-student'),
    path("admin/import/students/", admin.ImportStudentDataView.as_view(), name='import-students'),
    path("admin/task/<str:task_id>/", admin.TaskStatusView.as_view(), name='task-status'),

    # Face Recognition
    path("face/", include("backend.face_recognition.urls")),
]
