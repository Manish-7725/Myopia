from typing import Any, cast
from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import DatabaseError, transaction
from django.db.models import CharField, Count, F, Max, Q, Value
from django.http import Http404
from django.shortcuts import get_object_or_404
from django.utils.timezone import localdate, now, timedelta
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import filters, status, viewsets
from rest_framework.exceptions import PermissionDenied as DRFPermissionDenied
from rest_framework.decorators import action, api_view, permission_classes
from rest_framework.negotiation import DefaultContentNegotiation
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.response import Response
from rest_framework.views import APIView
from pathlib import Path, PurePosixPath
from django.conf import settings
from django.http import FileResponse, HttpResponseRedirect
import logging
from backend.accounts.models import Profile

from backend.clinic.models import FormQuestion, Student
from backend.clinic.models import AwarenessSafety, ClinicalHistory, ClinicalVisit, EnvironmentalFactor, LifestyleBehavior, OcularExamination
from backend.core.serializers import (
    AwarenessSafetySerializer,
    ClinicalHistorySerializer,
    EnvironmentalFactorSerializer,
    FormQuestionSerializer,
    LifestyleBehaviorSerializer,
    OcularExaminationSerializer,
    AdminUserCreateSerializer,
    StudentReadSerializer,
    UserSerializer,
)
from backend.clinic.services import (
    build_visit_detail_payload,
    get_student_timeline_data,    
    update_student_with_clinical_data,
)
from backend.clinic.data_exchange import (
    generate_csv_response,
    generate_excel_response,
    process_student_import,
)
from backend.core.filters import (
    StandardResultsSetPagination,
    UserFilter,
    apply_common_filters,
    apply_followup_status_filters,
)
from backend.core.permissions import IsAdmin
from backend.accounts.services import invalidate_user_sessions, revoke_user_tokens

User = get_user_model()
logger = logging.getLogger(__name__)

try:
    from rest_framework_simplejwt.token_blacklist.models import BlacklistedToken, OutstandingToken
except Exception:  # pragma: no cover - supports partial installs during setup
    BlacklistedToken = None
    OutstandingToken = None

BASELINE_VISIT = "BASELINE"
FOLLOWUP_VISIT = "FOLLOW_UP"

# Common permission aliases to improve readability
ADMIN_ONLY = [IsAdmin]


def paginate(request, queryset, serializer=None, mapper=None):
    """Return a paginated response using either a serializer or a mapping function."""
    paginator = StandardResultsSetPagination()
    page = paginator.paginate_queryset(queryset, request)

    if serializer is not None:
        data = serializer(page, many=True).data
    elif mapper is not None:
        data = [mapper(item) for item in (page or [])]
    else:
        data = list(page or [])

    return paginator.get_paginated_response(data)


def _form_summary(visit):
    """Build a lightweight baseline form summary payload."""
    return {
        "id": visit.id,
        "date_submitted": visit.created_at,
        "student_id": visit.student.student_id,
        "student_name": visit.student.name,
        "school_name": visit.student.school_name,
        "status": visit.status,
        "submitted_by_username": visit.created_by.username if visit.created_by else "N/A",
    }


def _followup_summary(visit):
    """Build a lightweight follow-up summary payload."""
    return {
        "id": visit.id,
        "student_id": visit.student.student_id,
        "student_name": visit.student.name,
        "school_name": visit.student.school_name,
        "last_visit_date": visit.visit_date,
        "status": visit.status,
        "clinician": visit.created_by.username if visit.created_by else "N/A",
    }


def _update_visit_status(visit, raw_status):
    allowed_statuses = {value for value, _label in ClinicalVisit.STATUS_CHOICES}
    if not raw_status:
        return Response({"error": "Status is required."}, status=status.HTTP_400_BAD_REQUEST)
    if raw_status not in allowed_statuses:
        return Response(
            {"error": f"Invalid status. Allowed values: {', '.join(sorted(allowed_statuses))}."},
            status=status.HTTP_400_BAD_REQUEST,
        )

    visit.status = raw_status
    visit.save(update_fields=["status"])
    return Response({"message": "Status updated successfully"})


# --------------------------------------------------------------------------- #
# Helpers
# --------------------------------------------------------------------------- #
@api_view(["GET"])
@permission_classes(ADMIN_ONLY)
def admin_overview(request):
    today = localdate()
    week_ago = today - timedelta(days=7)

    due_this_week = ClinicalVisit.objects.filter(
        visit_type=FOLLOWUP_VISIT, visit_date__range=[today, today + timedelta(days=7)]
    ).count()
    overdue_student_ids = set(
        Student.objects.filter(next_follow_up_date__lt=today)
        .exclude(status="inactive")
        .values_list("id", flat=True)
    )
    overdue_visit_student_ids = set(
        ClinicalVisit.objects.filter(visit_type=FOLLOWUP_VISIT, visit_date__lt=today)
        .exclude(status__in=["submitted", "validated", "locked"])
        .values_list("student_id", flat=True)
    )
    missed_followups = len(overdue_student_ids | overdue_visit_student_ids)
    followups_due = due_this_week + missed_followups

    visit_stats = ClinicalVisit.objects.aggregate(
        total=Count("id"),
        ocular=Count("ocularexamination"),
        lifestyle=Count("lifestylebehavior"),
        environment=Count("environmentalfactor"),
        history=Count("clinicalhistory"),
        awareness=Count("awarenesssafety"),
    )
    total_visits = visit_stats["total"] or 0
    if total_visits > 0:
        filled_sections = (
            visit_stats["ocular"]
            + visit_stats["lifestyle"]
            + visit_stats["environment"]
            + visit_stats["history"]
            + visit_stats["awareness"]
        )
        data_completeness = round((filled_sections / (total_visits * 5)) * 100)
    else:
        data_completeness = 0

    flagged_students = Student.objects.filter(status="flagged").count()
    flagged_visits = ClinicalVisit.objects.filter(status="flagged").count()

    return Response(
        {
            "total_users": User.objects.count(),
            "total_students": Student.objects.count(),
            "active_users_today": User.objects.filter(last_login__date=today).count(),
            "forms_submitted_today": ClinicalVisit.objects.filter(created_at__date=today).count(),
            "total_followups": ClinicalVisit.objects.filter(visit_type=FOLLOWUP_VISIT).count(),
            "due_this_week": due_this_week,
            "missed_followups": missed_followups,
            "followups_due": followups_due,
            "flagged_students": flagged_students,
            "flagged_visits": flagged_visits,
            "flagged_records": flagged_students + flagged_visits,
            "pending_users": User.objects.filter(is_active=False, profile__email_verified=False).count(),
            "new_users_this_week": User.objects.filter(date_joined__date__gte=week_ago).count(),
            "students_added_this_week": Student.objects.filter(created_at__date__gte=week_ago).count(),
            "total_visits": total_visits,
            "data_completeness": data_completeness,
        }
    )


@api_view(["GET"])
@permission_classes(ADMIN_ONLY)
def admin_recent_activity(request):
    limit = 10

    visits = ClinicalVisit.objects.annotate(
        timestamp=F("created_at"),
        actor_username=F("created_by__username"),
        activity_type=Value("Form Submitted", CharField()),
        details=F("student__name"),
        student_id_val=F("student__student_id"),
        status_val=Value("Success", CharField()),
    ).values("timestamp", "actor_username", "activity_type", "details", "student_id_val", "status_val")

    users = User.objects.annotate(
        timestamp=F("date_joined"),
        actor_username=F("username"),
        activity_type=Value("User Created", CharField()),
        details=Value("New user", CharField()),
        student_id_val=Value(None, CharField()),
        status_val=Value("Success", CharField()),
    ).values("timestamp", "actor_username", "activity_type", "details", "student_id_val", "status_val")

    activities = list(visits.union(users).order_by("-timestamp")[:limit])
    actor_usernames = {a["actor_username"] for a in activities if a["actor_username"]}
    roles = {
        u.username: ("Admin" if u.is_staff else "User")
        for u in User.objects.filter(username__in=actor_usernames)
    }

    payload = [
        {
            "timestamp": activity["timestamp"],
            "user": activity["actor_username"] or "System User",
            "type": activity["activity_type"],
            "details": (
                f"Clinical data for {activity['details']}"
                if activity["activity_type"] == "Form Submitted"
                else f"Role: {roles.get(activity['actor_username'], 'User')}"
            ),
            "student_id": activity["student_id_val"],
            "status": activity["status_val"],
        }
        for activity in activities
    ]
    return Response(payload)


# --------------------------------------------------------------------------- #
# User management
# --------------------------------------------------------------------------- #
class UserViewSet(viewsets.ModelViewSet):
    permission_classes = ADMIN_ONLY
    queryset = User.objects.select_related("profile").all().order_by("-date_joined")
    serializer_class = UserSerializer
    filter_backends = [DjangoFilterBackend, filters.SearchFilter, filters.OrderingFilter]
    filterset_class = UserFilter
    search_fields = ["username", "email", "first_name", "last_name"]
    pagination_class = StandardResultsSetPagination

    def destroy(self, request, *args, **kwargs):
        user = self.get_object()
        if request.user.id == user.id:
            return Response({"error": "You cannot delete your own active account."}, status=status.HTTP_400_BAD_REQUEST)
        if user.is_superuser and not request.user.is_superuser:
            return Response({"error": "Only a superuser can delete a superuser account."}, status=status.HTTP_403_FORBIDDEN)
        try:
            revoke_user_tokens(user)
            user.delete()
            return Response(status=status.HTTP_204_NO_CONTENT)
        except Exception:
            logger.exception("Failed to delete user_id=%s", user.id)
            # Catch DB constraints or other unexpected errors and return as clean JSON
            return Response({"error": "Failed to delete user."}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)

    def perform_update(self, serializer):
        was_active = serializer.instance.is_active
        user = serializer.save()
        if was_active and not user.is_active:
            invalidate_user_sessions(user)
            revoke_user_tokens(user)

    @action(detail=True, methods=["post"])
    def approve(self, request, pk=None):
        user = self.get_object()
        user.is_active = True
        user.save()

        Profile.objects.update_or_create(
            user=user,
            defaults = {"email_verified": True},
        )

        serializer = self.get_serializer(user)
        return Response(serializer.data)

    @action(detail=True, methods=["delete"])
    def reject(self, request, pk=None):
        user = self.get_object()
        if request.user.id == user.id:
            return Response({"error": "You cannot reject your own account."}, status=status.HTTP_400_BAD_REQUEST) 
        if user.is_superuser and not request.user.is_superuser:
            return Response({"error": "Only a superuser can reject a superuser account."}, status=status.HTTP_403_FORBIDDEN) 
        if user.is_active:
            return Response({"error": "Cannot reject an already active user."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            user.delete()
            return Response(status=status.HTTP_204_NO_CONTENT)
        except Exception:
            logger.exception("Failed to reject user_id=%s", user.id)
            return Response({"error": "Failed to reject user."}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)

    @action(detail=False, methods=["get"])
    def pending(self, request):
        users = self.get_queryset().filter(is_active=False, profile__email_verified=False)
        serializer = self.get_serializer(users, many=True)
        return Response(serializer.data)

    @action(detail=False, methods=["get"])
    def summary(self, request):
        return Response(
            {
                "total_users": User.objects.count(),
                "active_users": User.objects.filter(is_active=True).count(),
                "inactive_users": User.objects.filter(is_active=False).count(),
                "blocked_users": User.objects.filter(is_active=False, profile__email_verified=True).count(),
            }
        )

    @action(detail=False, methods=["get"])
    def options(self, request):
        """Lightweight list of users for dropdown filters."""
        users = User.objects.all().values("id", "username", "first_name", "last_name").order_by("first_name", "username")
        data = []
        for user in users:
            name = f"{user['first_name']} {user['last_name']}".strip() or user["username"]
            data.append({"id": user["id"], "name": name})
        return Response(data)

    def create(self, request, *args, **kwargs):
        serializer = AdminUserCreateSerializer(data=request.data)
        if not serializer.is_valid():
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

        if serializer.validated_data.get("role") == "Admin" and not request.user.is_superuser:
            return Response(
                {"error": "Only a superuser can create admin accounts."},
                status=status.HTTP_403_FORBIDDEN,
            )

        user = cast(Any, serializer.save())
        return Response(
            {"message": "User created successfully", "user": self.get_serializer(user).data},
            status=status.HTTP_201_CREATED,
        )

# --------------------------------------------------------------------------- #
# User account helpers
# --------------------------------------------------------------------------- #
@api_view(["POST"])
@permission_classes(ADMIN_ONLY)
def admin_reset_password(request, user_id):
    user = get_object_or_404(User, id=user_id)
    if user.is_superuser and not request.user.is_superuser:
        return Response(
            {"error": "Only a superuser can reset a superuser password."},
            status=status.HTTP_403_FORBIDDEN,
        )
    new_password = request.data.get("new_password")

    if not new_password:
        return Response({"error": "New password is required."}, status=status.HTTP_400_BAD_REQUEST)

    try:
        validate_password(new_password, user=user)
        with transaction.atomic():
            user.set_password(new_password)
            user.save(update_fields=["password"])
            blacklisted_count = revoke_user_tokens(user)

        invalidate_user_sessions(user)

        return Response({
            "message": "Password reset successfully. All existing sessions and tokens have been revoked.",
            "revoked_tokens": blacklisted_count,
        })
    except DjangoValidationError as exc:
        return Response({"password": list(exc.messages)}, status=status.HTTP_400_BAD_REQUEST)
    except DatabaseError:
        return Response(
            {"error": "Token revocation tables are unavailable. Please try again."},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )
    except Exception as exc:  # noqa: B902
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)


@api_view(["POST"])
@permission_classes(ADMIN_ONLY)
def admin_force_logout(request, user_id):
    user = get_object_or_404(User, id=user_id)
    if user.is_superuser and not request.user.is_superuser:
        return Response(
            {"error": "Only a superuser can force logout a superuser account."},
            status=status.HTTP_403_FORBIDDEN,
        )
    invalidate_user_sessions(user)

    try:
        with transaction.atomic():
            blacklisted_count = revoke_user_tokens(user)
    except DatabaseError:
        return Response(
            {"error": "Token blacklist tables are not migrated yet."},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )

    return Response(
        {
            "message": "User sessions invalidated successfully.",
            "blacklisted_tokens": blacklisted_count,
        }
    )

# --------------------------------------------------------------------------- #
# Students
# --------------------------------------------------------------------------- #
@api_view(["GET"])
@permission_classes(ADMIN_ONLY)
def admin_students_list(request):
    qs = (
        Student.objects.all()
        .annotate(
            followup_count=Count("clinicalvisit", filter=Q(clinicalvisit__visit_type=FOLLOWUP_VISIT)),
            latest_visit_date=Max("clinicalvisit__visit_date"),
        )
        .order_by("-created_at")
    )

    qs = apply_common_filters(qs, request, ["name", "student_id", "school_name"])

    gender = request.GET.get("gender")
    if gender:
        qs = qs.filter(gender__iexact=gender)

    school = request.GET.get("school")
    if school:
        qs = qs.filter(school_name__icontains=school)

    return paginate(request, qs, serializer=StudentReadSerializer)


@api_view(["GET", "PUT", "DELETE"])
@permission_classes(ADMIN_ONLY)
def admin_student_detail(request, student_id):
    student = get_object_or_404(Student, student_id=student_id)

    if request.method == "DELETE":
        student.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)

    if request.method == "PUT":
        user = request.user if request.user.is_authenticated else None
        success, errors = update_student_with_clinical_data(student, request.data, user)
        if success:
            return Response({"message": "Updated successfully"})
        return Response(errors, status=status.HTTP_400_BAD_REQUEST)

    data: dict[str, Any] = dict(StudentReadSerializer(student).data)

    baseline = ClinicalVisit.objects.filter(student=student, visit_type=BASELINE_VISIT).select_related(
     'ocularexamination', 'lifestylebehavior', 'environmentalfactor', 'clinicalhistory', 'awarenesssafety').first()    
    if baseline:
        data["baseline"] = {
            "ocular": OcularExaminationSerializer(baseline.get_ocular_exam).data 
            if baseline.get_ocular_exam else {},
            "lifestyle": LifestyleBehaviorSerializer(baseline.get_lifestyle).data
            if baseline.get_lifestyle else {},
            "environment": EnvironmentalFactorSerializer(baseline.get_environment).data 
            if baseline.get_environment else {},
            "history": ClinicalHistorySerializer(baseline.get_clinical_history).data
            if baseline.get_clinical_history else {},
            "awareness": AwarenessSafetySerializer(baseline.get_awareness).data
            if baseline.get_awareness else {},

        }
    data["timeline"] = get_student_timeline_data(student)
    return Response(data)


class ImportStudentDataView(APIView):
    permission_classes = ADMIN_ONLY
    parser_classes = (MultiPartParser, FormParser)

    def post(self, request):
        file_obj = request.FILES.get("file")
        preview = request.data.get("preview") == "true"
        if not file_obj:
            return Response({"error": "No file provided."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            user = request.user if request.user.is_authenticated else None
            result = process_student_import(file_obj, user, preview)
            return Response(result)
        except (ValueError, DjangoValidationError) as exc:
            return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)
        except Exception as exc:  # noqa: B902
            return Response({"error": f"Processing failed: {str(exc)}"}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)


import uuid
from django.core.cache import cache
from rest_framework import generics, serializers
from django_filters.rest_framework import DjangoFilterBackend
from backend.core.tasks import (
    generate_anonymized_export_task,
    generate_export_task,
    generate_gcs_signed_export_url,
)
from backend.clinic.filters import AdvancedClinicalVisitFilter
from backend.core.serializers import ClinicalVisitSerializer, StudentReadSerializer

TASK_CACHE_PREFIX = "task_export_result:"
TASK_CACHE_TIMEOUT = 86400  # 24 hours

class AdvancedQueryVisitSerializer(ClinicalVisitSerializer):
    student = StudentReadSerializer(read_only=True)
    
    class Meta(ClinicalVisitSerializer.Meta):
        fields = ClinicalVisitSerializer.Meta.fields + ["student"]

class AdvancedQueryBuilderView(generics.ListAPIView):
    permission_classes = ADMIN_ONLY
    queryset = ClinicalVisit.objects.select_related(
        'student', 'lifestylebehavior', 'environmentalfactor', 'clinicalhistory', 'awarenesssafety', 'ocularexamination'
    ).order_by('-visit_date', '-id')
    serializer_class = AdvancedQueryVisitSerializer
    filter_backends = [DjangoFilterBackend]
    filterset_class = AdvancedClinicalVisitFilter

# --------------------------------------------------------------------------- #
# Export
# --------------------------------------------------------------------------- #
def _store_task_result(task_id: str, file_url: str):
    """Store task result in Django cache (Redis in production, LocMem in local dev)."""
    cache.set(f"{TASK_CACHE_PREFIX}{task_id}", file_url, TASK_CACHE_TIMEOUT)


def _parse_sections_param(raw_sections):
    if not raw_sections:
        return None
    from backend.clinic.data_exchange import normalize_export_sections

    return normalize_export_sections(raw_sections)


class _ExportContentNegotiation(DefaultContentNegotiation):
    """Prevent DRF `?format=` renderer negotiation from returning 404 on `?format=csv|excel`."""

    class _Settings:
        URL_FORMAT_OVERRIDE = "__drf_export_disabled__"

    settings = _Settings()


class _ExportBaseAPIView(APIView):
    permission_classes = ADMIN_ONLY
    content_negotiation_class = _ExportContentNegotiation


class ExportMLDataView(_ExportBaseAPIView):
    def get(self, request):
        export_format = request.GET.get("format", "csv")
        from_date = request.GET.get("from_date") or None
        to_date = request.GET.get("to_date") or None
        sections = _parse_sections_param(request.GET.get("sections"))
        file_url = generate_anonymized_export_task(
            export_format=export_format,
            from_date=from_date,
            to_date=to_date,
            sections=sections,
        )
        task_id = str(uuid.uuid4())
        _store_task_result(task_id, file_url)
        return Response({"task_id": task_id, "result": file_url}, status=status.HTTP_202_ACCEPTED)


class ExportClinicalDataView(_ExportBaseAPIView):
    def get(self, request):
        from_date = request.GET.get("from_date") or None
        to_date = request.GET.get("to_date") or None
        export_format = request.GET.get("format", "excel")
        sections = _parse_sections_param(request.GET.get("sections"))

        file_url = generate_export_task(
            student_ids=None,
            from_date=from_date,
            to_date=to_date,
            export_format=export_format,
            sections=sections,
        )
        task_id = str(uuid.uuid4())
        _store_task_result(task_id, file_url)
        return Response({"task_id": task_id, "result": file_url}, status=status.HTTP_202_ACCEPTED)

    def post(self, request):
        student_ids = request.data.get("student_ids", [])
        if not student_ids:
            return Response({"error": "No student IDs provided."}, status=status.HTTP_400_BAD_REQUEST)

        sections = _parse_sections_param(request.data.get("sections"))
        file_url = generate_export_task(
            student_ids=student_ids,
            export_format=request.data.get("format", "excel"),
            sections=sections,
        )
        task_id = str(uuid.uuid4())
        _store_task_result(task_id, file_url)
        return Response({"task_id": task_id, "result": file_url}, status=status.HTTP_202_ACCEPTED)


class ExportStudentDataView(_ExportBaseAPIView):
    def get(self, request, student_id):
        student = get_object_or_404(Student, student_id=student_id)
        export_format = request.GET.get("format", "excel")
        sections = _parse_sections_param(request.GET.get("sections"))
        file_url = generate_export_task(
            student_ids=[student.student_id],
            export_format=export_format,
            sections=sections,
        )
        task_id = str(uuid.uuid4())
        _store_task_result(task_id, file_url)
        return Response({"task_id": task_id, "result": file_url}, status=status.HTTP_202_ACCEPTED)


class TaskStatusView(APIView):
    permission_classes = ADMIN_ONLY

    def get(self, request, task_id):
        # 1. Check Django cache (Redis across all Cloud Run containers / workers)
        file_url = cache.get(f"{TASK_CACHE_PREFIX}{task_id}")

        # 2. Check Celery AsyncResult if celery is configured
        if not file_url:
            try:
                from celery.result import AsyncResult
                async_res = AsyncResult(task_id)
                if async_res.state == "SUCCESS":
                    file_url = async_res.result
                elif async_res.state == "FAILURE":
                    return Response({"task_id": task_id, "status": "FAILURE", "error": str(async_res.result)}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)
                elif async_res.state in ("PENDING", "STARTED", "RETRY"):
                    return Response({"task_id": task_id, "status": async_res.state})
            except Exception:
                pass

        if file_url:
            return Response({
                "task_id": task_id,
                "status": "SUCCESS",
                "result": file_url
            })

        return Response({
            "task_id": task_id,
            "status": "NOT_FOUND"
        }, status=status.HTTP_404_NOT_FOUND)


EXPORT_CONTENT_TYPES = {
    ".csv": "text/csv",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
}


class DownloadExportView(APIView):
    """Serve generated export files to authenticated admins without exposing /media/."""

    permission_classes = ADMIN_ONLY

    def get(self, request, file_path):
        if "\x00" in file_path:
            raise Http404("Export file not found.")

        normalized_rel = PurePosixPath(file_path.replace("\\", "/"))
        if normalized_rel.is_absolute() or ".." in normalized_rel.parts:
            raise Http404("Export file not found.")

        suffix = normalized_rel.suffix.lower()
        if suffix not in EXPORT_CONTENT_TYPES:
            raise Http404("Export file not found.")

        # In production (GCS configured), issue a fresh short-lived V4 signed URL.
        bucket_name = getattr(settings, "GCS_BUCKET_NAME", "").strip()
        if bucket_name:
            from google.cloud import storage

            blob_name = f"exports/{normalized_rel.as_posix().lstrip('/')}"
            blob = storage.Client().bucket(bucket_name).blob(blob_name)
            if not blob.exists():
                raise Http404("Export file not found.")
            signed_url = generate_gcs_signed_export_url(
                blob_name=blob_name,
                filename=normalized_rel.name,
                content_type=EXPORT_CONTENT_TYPES[suffix],
            )
            return HttpResponseRedirect(signed_url)

        exports_root = (Path(settings.MEDIA_ROOT) / "exports").resolve()
        try:
            target = (exports_root / file_path).resolve()
        except (ValueError, OSError):
            raise Http404("Export file not found.")

        # Block path traversal (../, symlinks), unexpected extensions, and missing files.
        if (
            not target.is_relative_to(exports_root)
            or not target.is_file()
        ):
            raise Http404("Export file not found.")

        return FileResponse(
            target.open("rb"),
            as_attachment=True,
            filename=target.name,
            content_type=EXPORT_CONTENT_TYPES[suffix],
        )

@api_view(["GET", "POST"])
@permission_classes(ADMIN_ONLY)
def admin_form_questions(request):
    if request.method == "GET":
        questions = FormQuestion.objects.all().order_by("section", "order", "id")
        return Response(FormQuestionSerializer(questions, many=True).data)

    serializer = FormQuestionSerializer(data=request.data)
    if serializer.is_valid():
        serializer.save()
        return Response(serializer.data, status=status.HTTP_201_CREATED)
    return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)


@api_view(["GET", "PUT", "PATCH", "DELETE"])
@permission_classes(ADMIN_ONLY)
def admin_form_question_detail(request, question_id):
    question = get_object_or_404(FormQuestion, id=question_id)

    if request.method == "DELETE":
        question.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)

    if request.method == "GET":
        return Response(FormQuestionSerializer(question).data)

    serializer = FormQuestionSerializer(
        question,
        data=request.data,
        partial=request.method == "PATCH",
    )
    if serializer.is_valid():
        serializer.save()
        return Response(serializer.data)
    return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)


# --------------------------------------------------------------------------- #
# Forms & Follow-ups
# --------------------------------------------------------------------------- #
@api_view(["GET"])
@permission_classes(ADMIN_ONLY)
def admin_forms_list(request):
    qs = ClinicalVisit.objects.filter(visit_type=BASELINE_VISIT).select_related("student", "created_by").order_by("-created_at")
    qs = apply_common_filters(qs, request, ["student__name", "student__student_id", "student__school_name"])

    user_id = request.GET.get("user")
    if user_id:
        try:
            qs = qs.filter(created_by_id=int(user_id))
        except (TypeError, ValueError):
            return Response({"error": "Invalid user filter."}, status=status.HTTP_400_BAD_REQUEST)

    return paginate(request, qs, mapper=_form_summary)


@api_view(["GET", "DELETE", "PATCH"])
@permission_classes(ADMIN_ONLY)
def admin_form_detail(request, form_id):
    visit = get_object_or_404(ClinicalVisit.objects.get_full_export_data(), id=form_id, visit_type=BASELINE_VISIT)
    if request.method == "DELETE":
        visit.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
    if request.method == "PATCH":
        return _update_visit_status(visit, request.data.get("status"))

    return Response(build_visit_detail_payload(visit))


@api_view(["GET"])
@permission_classes(ADMIN_ONLY)
def admin_followups_list(request):
    qs = (
        ClinicalVisit.objects.filter(visit_type=FOLLOWUP_VISIT)
        .select_related("student", "created_by")
        .order_by("-visit_date")
    )

    qs = apply_common_filters(qs, request, ["student__name", "student__student_id"])

    school = request.GET.get("school")
    if school:
        qs = qs.filter(student__school_name__icontains=school)

    clinician_id = request.GET.get("clinician")
    if clinician_id:
        try:
            qs = qs.filter(created_by_id=int(clinician_id))
        except (TypeError, ValueError):
            return Response({"error": "Invalid clinician filter."}, status=status.HTTP_400_BAD_REQUEST)

    qs = apply_followup_status_filters(qs, request.GET.get("status"))

    return paginate(request, qs, mapper=_followup_summary)


@api_view(["GET", "DELETE", "PATCH"])
@permission_classes(ADMIN_ONLY)
def admin_followup_detail(request, followup_id):
    visit = get_object_or_404(ClinicalVisit.objects.get_full_export_data(), id=followup_id, visit_type=FOLLOWUP_VISIT)
    if request.method == "DELETE":
        visit.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
    if request.method == "PATCH":
        return _update_visit_status(visit, request.data.get("status"))

    return Response(build_visit_detail_payload(visit))
