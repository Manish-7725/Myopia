from typing import Any
from django.db.models import Max, Exists, OuterRef
from django.shortcuts import get_object_or_404
from django.utils.timezone import localdate, localtime
from rest_framework.decorators import api_view, permission_classes
from rest_framework.exceptions import ValidationError as DRFValidationError
from rest_framework.response import Response
from backend.core.filters import apply_common_filters, StandardResultsSetPagination, _parse_iso_date_param
from backend.clinic.models import ClinicalVisit, FormQuestion, Student
from backend.core.permissions import IsRegularUser
from backend.core.serializers import StudentReadSerializer
from backend.clinic.services import get_student_timeline_data
from rest_framework.permissions import IsAuthenticated
from rest_framework import status
from django.utils.timezone import localdate
from backend.clinic.models import Student
from backend.clinic.models import ClinicalVisit
from backend.core.serializers import BaselineVisitSerializer, FollowupVisitSerializer, FormQuestionSerializer

"""User-facing student endpoints (list, detail, forms, activity, followups)."""




@api_view(["GET"])
@permission_classes([IsAuthenticated])
def user_students(request):
    students = Student.objects.annotate(
        latest_visit_date=Max('clinicalvisit__visit_date')
    ).order_by("-created_at")
    
    students = apply_common_filters(students, request, ['name', 'student_id', 'school_name'])
    
    # Specific Filters
    gender_filter = request.GET.get('gender', '').strip()
    if gender_filter and gender_filter != 'All':
        students = students.filter(gender__iexact=gender_filter)

    school_filter = request.GET.get('school', '').strip()
    if school_filter:
        students = students.filter(school_name__icontains=school_filter)

    # Filter by any clinical visit within [visit_from, visit_to] using an EXISTS subquery
    # so multi-visit students are never duplicated, both bounds match the same visit row,
    # and the annotated latest_visit_date (Max) stays accurate.
    visit_from_raw = request.GET.get('visit_from', '').strip()
    visit_to_raw = request.GET.get('visit_to', '').strip()
    if visit_from_raw or visit_to_raw:
        parsed_from = _parse_iso_date_param(visit_from_raw, 'visit_from') if visit_from_raw else None
        parsed_to = _parse_iso_date_param(visit_to_raw, 'visit_to') if visit_to_raw else None
        if parsed_from and parsed_to and parsed_from > parsed_to:
            raise DRFValidationError({'visit_from': "'visit_from' cannot be after 'visit_to'."})

        visit_qs = ClinicalVisit.objects.filter(student_id=OuterRef('pk'))
        if parsed_from:
            visit_qs = visit_qs.filter(visit_date__gte=parsed_from)
        if parsed_to:
            visit_qs = visit_qs.filter(visit_date__lte=parsed_to)
        students = students.filter(Exists(visit_qs))

    paginator = StandardResultsSetPagination()
    result_page = paginator.paginate_queryset(students, request)

    data = [
        {
            "student_id": s.student_id,
            "name": s.name,
            "school_name": s.school_name or "",
            "age": s.age,
            "gender": s.gender,
            "status": s.status,
            "last_visit": s.latest_visit_date or "No visits",
        }
        for s in (result_page or [])
    ]

    return paginator.get_paginated_response(data)

@api_view(["GET"])
@permission_classes([IsRegularUser])
def user_student_visits(request, student_id):
    student = get_object_or_404(Student, student_id=student_id)
    visits = ClinicalVisit.objects.filter(student=student).order_by("-visit_date")
    return Response([{
        "visit_date": v.visit_date,
        "visit_type": v.visit_type,
    } for v in visits])

@api_view(["GET"])
@permission_classes([IsRegularUser])
def user_forms(request):
    visits = ClinicalVisit.objects.filter(visit_type="BASELINE").select_related('student').order_by("-visit_date")
    
    visits = apply_common_filters(visits, request, ['student__name', 'student__student_id', 'student__school_name'])
    
    paginator = StandardResultsSetPagination()
    result_page = paginator.paginate_queryset(visits, request)

    data = [
        {
            "student_id": v.student.student_id,
            "visit_date": v.visit_date,
            "student_name": v.student.name or "Unknown",
            "school_name": v.student.school_name or "",
            "status": v.status,
        }
        for v in (result_page or [])
    ]

    return paginator.get_paginated_response(data)

@api_view(["GET"])
@permission_classes([IsRegularUser])
def user_recent_activity(request):
    # "Recent activity" should reflect submission recency, not clinical visit date.
    visits = ClinicalVisit.objects.select_related('student').all().order_by("-created_at")
    # Search logic for activity table
    visits = apply_common_filters(visits, request, ['student__name', 'student__student_id'])

    paginator = StandardResultsSetPagination()
    
    # Paginate QuerySet first
    page_results = paginator.paginate_queryset(visits, request)
    
    if page_results is None:
        return Response([])

    data = [
        {
            "student_id": v.student.student_id,
            "student_name": v.student.name or "Unknown",
            "activity": "New Clinical Entry" if v.visit_type == "BASELINE" else "Follow-up",
            "date": localtime(v.created_at).date(),
            "action_text": "View Entry",
        }
        for v in page_results
    ]
    return paginator.get_paginated_response(data)

COMPLETED_VISIT_STATUSES = ("submitted", "validated", "locked")


@api_view(["GET"])
@permission_classes([IsRegularUser])
def user_followups(request):
    today = localdate()
    visits = ClinicalVisit.objects.filter(visit_type="FOLLOW_UP").select_related('student').order_by("-visit_date")

    visits = apply_common_filters(visits, request, ['student__name', 'student__student_id'])

    school = request.GET.get('school', '').strip()
    if school:
        visits = visits.filter(student__school_name__icontains=school)

    # Filter by status in DB to ensure pagination works correctly
    req_status = request.GET.get('status')
    if req_status:
        s = req_status.strip().lower()
        if s in ('due', 'scheduled', 'upcoming'):
            visits = visits.filter(visit_date__gte=today)
        elif s == 'overdue':
            visits = visits.filter(visit_date__lt=today).exclude(status__in=COMPLETED_VISIT_STATUSES)
        elif s == 'completed':
            visits = visits.filter(status__in=COMPLETED_VISIT_STATUSES)
        else:
            visits = visits.filter(status__iexact=s)

    paginator = StandardResultsSetPagination()
    page_results = paginator.paginate_queryset(visits, request)

    if page_results is None:
        return Response([])

    data = []
    for v in page_results:
        status_lower = (v.status or '').lower()
        if status_lower in ('draft', 'pending'):
            visit_status = "Overdue" if (v.visit_date and v.visit_date < today) else "Draft"
        elif v.visit_date and v.visit_date < today and status_lower not in COMPLETED_VISIT_STATUSES:
            visit_status = "Overdue"
        elif v.visit_date and v.visit_date >= today and status_lower not in ('validated', 'locked'):
            visit_status = "Due"
        else:
            visit_status = "Completed"

        data.append({
            "student_id": v.student.student_id,
            "student_name": v.student.name,
            "school_name": v.student.school_name,
            "last_visit": v.visit_date,
            "status": visit_status,
        })

    return paginator.get_paginated_response(data)

@api_view(["GET"])
@permission_classes([IsAuthenticated])
def user_student_detail(request, student_id):
    student = get_object_or_404(Student, student_id=student_id)
    
    data: dict[str, Any] = dict(StudentReadSerializer(student).data)
    
    data['timeline'] = get_student_timeline_data(student)
             
    return Response(data)





def _build_submission_response(message, student_id):
    return Response(
        {
            "message": message,
            "student_id": student_id,
            "status": "success",
        },
        status=status.HTTP_201_CREATED,
    )


def _submit_visit(request, serializer_class, success_message, student_id_resolver):
    serializer = serializer_class(data=request.data, context={"request": request})
    if not serializer.is_valid():
        return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)

    saved_object = serializer.save()
    student_id = student_id_resolver(saved_object)
    return _build_submission_response(success_message, student_id)


# =====================================================
# DASHBOARD OVERVIEW API
# =====================================================
@api_view(["GET"])
@permission_classes([IsAuthenticated])
def user_dashboard_overview(request):
    """
    Returns summary statistics for the user dashboard.
    Overdue counts active/flagged students whose next_follow_up_date is past due
    or who have an uncompleted past FOLLOW_UP visit (excluding submitted/validated/locked).
    """
    today = localdate()

    overdue_student_ids = set(
        Student.objects.filter(next_follow_up_date__lt=today)
        .exclude(status="inactive")
        .values_list("id", flat=True)
    )
    overdue_visit_student_ids = set(
        ClinicalVisit.objects.filter(visit_type="FOLLOW_UP", visit_date__lt=today)
        .exclude(status__in=COMPLETED_VISIT_STATUSES)
        .values_list("student_id", flat=True)
    )
    all_overdue_ids = overdue_student_ids | overdue_visit_student_ids

    pending_student_ids = set(
        Student.objects.filter(next_follow_up_date__gte=today)
        .exclude(status="inactive")
        .values_list("id", flat=True)
    )
    pending_visit_student_ids = set(
        ClinicalVisit.objects.filter(visit_type="FOLLOW_UP", visit_date__gte=today)
        .values_list("student_id", flat=True)
    )
    all_pending_ids = (pending_student_ids | pending_visit_student_ids) - all_overdue_ids

    return Response({
        "total_visits": ClinicalVisit.objects.count(),
        "total_students": Student.objects.count(),
        "today_entries": ClinicalVisit.objects.filter(created_at__date=today).count(),
        "followup_count": ClinicalVisit.objects.filter(visit_type="FOLLOW_UP").count(),
        "pending_count": len(all_pending_ids),
        "overdue_count": len(all_overdue_ids),
    })

# =====================================================
# 1. BASELINE FORM SUBMISSION (REWRITTEN FOR DEBUGGING)
# =====================================================
@api_view(["POST"])
@permission_classes([IsAuthenticated])
def submit_student_form(request):
    """
    Handles the submission of a new Student and their Baseline Clinical Visit.
    """
    return _submit_visit(
        request=request,
        serializer_class=BaselineVisitSerializer,
        success_message="Baseline submitted successfully",
        student_id_resolver=lambda student: getattr(student, "student_id", None),
    )


# =====================================================
# 2. FOLLOW-UP SUBMISSION (OPTIMIZED)
# =====================================================
@api_view(["POST"])
@permission_classes([IsAuthenticated])
def submit_followup_form(request):
    """
    Handles the submission of a Follow-up Clinical Visit for an existing student.
    """
    return _submit_visit(
        request=request,
        serializer_class=FollowupVisitSerializer,
        success_message="Follow-up submitted successfully",
        student_id_resolver=lambda visit: getattr(visit.student, "student_id", None)
        if hasattr(visit, "student")
        else None,
    )

@api_view(["GET"])
@permission_classes([IsAuthenticated])
def form_questions(request):
    """
    Returns a list of dynamic form questions.
    """
    questions = FormQuestion.objects.filter(is_active=True).order_by("section", "order", "id")
    return Response(FormQuestionSerializer(questions, many=True).data, status=200)
