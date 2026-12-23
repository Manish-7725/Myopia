from django.urls import path, include
from rest_framework.routers import DefaultRouter
from backend.core import views as admin

router = DefaultRouter()
router.register(r'admin/users', admin.UserViewSet, basename='user')

urlpatterns = [
    # Modular domain applications (SRP)
    path("", include("backend.accounts.urls")),
    path("", include("backend.clinic.urls")),
    path("face/", include("backend.face_recognition.urls")),

    # Admin Dashboard & Management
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

    # Export & Import Pipelines
    path("admin/export/excel/", admin.ExportClinicalDataView.as_view(), name='export-excel'),
    path("admin/export/ml-ready/", admin.ExportMLDataView.as_view(), name='export-ml-ready'),
    path("admin/export/student/<str:student_id>/", admin.ExportStudentDataView.as_view(), name='export-student'),
    path("admin/import/students/", admin.ImportStudentDataView.as_view(), name='import-students'),
    path("admin/task/<str:task_id>/", admin.TaskStatusView.as_view(), name='task-status'),
    path("admin/exports/download/<path:file_path>", admin.DownloadExportView.as_view(), name="download-export"),
]