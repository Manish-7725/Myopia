from typing import Any, cast
from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import DatabaseError, transaction
from django.db.models import CharField, Count, F, Max, Q, Value
from django.shortcuts import get_object_or_404
from django.utils.timezone import now, timedelta
from django_filters.rest_framework import DjangoFilterBackend
from rest_framework import filters, status, viewsets
from rest_framework.decorators import action, api_view, permission_classes
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.response import Response
from rest_framework.views import APIView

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
from backend.accounts.services import invalidate_user_sessions

User = get_user_model()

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
        "submitted_by_username": "N/A",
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
        "clinician": "N/A",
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
    today = now().date()
    return Response(
        {
            "total_users": User.objects.count(),
            "total_students": Student.objects.count(),
            "active_users_today": User.objects.filter(last_login__date=today).count(),
            "forms_submitted_today": ClinicalVisit.objects.filter(created_at__date=today).count(),
            "total_followups": ClinicalVisit.objects.filter(visit_type=FOLLOWUP_VISIT).count(),
            "due_this_week": ClinicalVisit.objects.filter(
                visit_type=FOLLOWUP_VISIT, visit_date__range=[today, today + timedelta(days=7)]
            ).count(),
            "missed_followups": ClinicalVisit.objects.filter(visit_type=FOLLOWUP_VISIT, visit_date__lt=today).count(),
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
        try:
            user = self.get_object()
            if request.user.id == user.id:
                return Response({"error": "You cannot delete your own active account."}, status=status.HTTP_400_BAD_REQUEST)
            
            user.delete()
            return Response(status=status.HTTP_204_NO_CONTENT)
        except Exception as e:
            # Catch DB constraints or other unexpected errors and return as clean JSON
            return Response({"error": f"Failed to delete user: {str(e)}"}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)

    @action(detail=True, methods=["post"])
    def approve(self, request, pk=None):
        user = self.get_object()
        user.is_active = True
        user.save()

        if hasattr(user, "profile"):
            user.profile.email_verified = True
            user.profile.save(update_fields=["email_verified"])

        serializer = self.get_serializer(user)
        return Response(serializer.data)

    @action(detail=True, methods=["delete"])
    def reject(self, request, pk=None):
        try:
            user = self.get_object()
            user.delete()
            return Response(status=status.HTTP_204_NO_CONTENT)
        except Exception as e:
            return Response({"error": f"Failed to reject user: {str(e)}"}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)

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
                "blocked_users": 0,  # Placeholder if no blocked field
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
    new_password = request.data.get("new_password")

    if not new_password:
        return Response({"error": "New password is required."}, status=status.HTTP_400_BAD_REQUEST)

    try:
        validate_password(new_password, user=user)
        user.set_password(new_password)
        user.save(update_fields=["password"])
        return Response({"message": "Password reset successfully. User's other sessions will remain active until they expire."})
    except DjangoValidationError as exc:
        return Response({"password": list(exc.messages)}, status=status.HTTP_400_BAD_REQUEST)
    except Exception as exc:  # noqa: B902
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)


@api_view(["POST"])
@permission_classes(ADMIN_ONLY)
def admin_force_logout(request, user_id):
    user = get_object_or_404(User, id=user_id)
    invalidate_user_sessions(user)

    blacklisted_count = 0
    if OutstandingToken is not None and BlacklistedToken is not None:
        try:
            with transaction.atomic():
                for token in OutstandingToken.objects.filter(user=user):
                    _blacklisted, created = BlacklistedToken.objects.get_or_create(token=token)
                    if created:
                        blacklisted_count += 1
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
        'ocularexamination', 'lifestylebehavior', 'environmentalfactor'
    ).first()
    if baseline:
        data["baseline"] = {
            "ocular": OcularExaminationSerializer(baseline.get_ocular_exam).data if baseline.get_ocular_exam else {},
            "lifestyle": LifestyleBehaviorSerializer(baseline.get_lifestyle).data if baseline.get_lifestyle else {},
            "environment": EnvironmentalFactorSerializer(baseline.get_environment).data if baseline.get_environment else {},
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
        except ValueError as exc:
            return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)
        except Exception as exc:  # noqa: B902
            return Response({"error": f"Processing failed: {str(exc)}"}, status=status.HTTP_500_INTERNAL_SERVER_ERROR)


import uuid
from rest_framework import generics, serializers
from django_filters.rest_framework import DjangoFilterBackend
from backend.core.tasks import generate_export_task, generate_anonymized_export_task
from backend.clinic.filters import AdvancedClinicalVisitFilter
from backend.core.serializers import ClinicalVisitSerializer, StudentReadSerializer

# Memory mock for tasks if frontend polls
_task_results = {}

class AdvancedQueryVisitSerializer(ClinicalVisitSerializer):
    student = StudentReadSerializer(read_only=True)
    
    class Meta(ClinicalVisitSerializer.Meta):
        fields = ClinicalVisitSerializer.Meta.fields + ["student"]

class AdvancedQueryBuilderView(generics.ListAPIView):
    permission_classes = ADMIN_ONLY
    queryset = ClinicalVisit.objects.select_related(
        'student', 'lifestylebehavior', 'environmentalfactor', 'clinicalhistory', 'ocularexamination'
    )
    serializer_class = AdvancedQueryVisitSerializer
    filter_backends = [DjangoFilterBackend]
    filterset_class = AdvancedClinicalVisitFilter

# --------------------------------------------------------------------------- #
# Export
# --------------------------------------------------------------------------- #
class ExportMLDataView(APIView):
    permission_classes = ADMIN_ONLY

    def get(self, request):
        export_format = request.GET.get("format", "csv")
        file_url = generate_anonymized_export_task(export_format=export_format)
        task_id = str(uuid.uuid4())
        _task_results[task_id] = file_url
        return Response({"task_id": task_id}, status=status.HTTP_202_ACCEPTED)

class ExportClinicalDataView(APIView):
    permission_classes = ADMIN_ONLY

    def get(self, request):
        from_date = request.GET.get("from_date")
        to_date = request.GET.get("to_date")
        export_format = request.GET.get("format", "excel")

        file_url = generate_export_task(
            student_ids=None,
            from_date=from_date,
            to_date=to_date,
            export_format=export_format
        )
        task_id = str(uuid.uuid4())
        _task_results[task_id] = file_url
        return Response({"task_id": task_id}, status=status.HTTP_202_ACCEPTED)

    def post(self, request):
        student_ids = request.data.get("student_ids", [])
        if not student_ids:
            return Response({"error": "No student IDs provided."}, status=status.HTTP_400_BAD_REQUEST)

        file_url = generate_export_task(
            student_ids=student_ids,
            export_format="excel"
        )
        task_id = str(uuid.uuid4())
        _task_results[task_id] = file_url
        return Response({"task_id": task_id}, status=status.HTTP_202_ACCEPTED)


class ExportStudentDataView(APIView):
    permission_classes = ADMIN_ONLY

    def get(self, request, student_id):
        student = get_object_or_404(Student, student_id=student_id)
        file_url = generate_export_task(
            student_ids=[student_id],
            export_format="excel"
        )
        task_id = str(uuid.uuid4())
        _task_results[task_id] = file_url
        return Response({"task_id": task_id}, status=status.HTTP_202_ACCEPTED)


class TaskStatusView(APIView):
    permission_classes = ADMIN_ONLY

    def get(self, request, task_id):
        result = {
            "task_id": task_id,
            "status": "SUCCESS",
            "result": _task_results.get(task_id)
        }
        return Response(result)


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
    qs = ClinicalVisit.objects.filter(visit_type=BASELINE_VISIT).select_related("student").order_by("-created_at")
    qs = apply_common_filters(qs, request, ["student__name", "student__student_id", "student__school_name"])

    user_id = request.GET.get("user")
    if user_id:
        qs = qs.filter(created_by_id=user_id)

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
        .select_related("student")
        .order_by("-visit_date")
    )

    qs = apply_common_filters(qs, request, ["student__name", "student__student_id"])

    school = request.GET.get("school")
    if school:
        qs = qs.filter(student__school_name__icontains=school)

    clinician_id = request.GET.get("clinician")
    if clinician_id:
        qs = qs.filter(created_by_id=clinician_id)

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
