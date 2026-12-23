import os
import uuid
import time
from datetime import timedelta
from django.utils import timezone
from celery import shared_task
from django.conf import settings
from django.core.files.base import ContentFile
from backend.clinic.models import ClinicalVisit, Student
from backend.clinic.data_exchange import flatten_clinical_visit, get_export_headers, write_visits_to_excel
import io
import csv

@shared_task
def send_follow_up_reminders():
    """
    Phase 4.1: Automated Notifications
    Identify students whose last visit was 6 months ago and have no follow-up scheduled.
    Cross-database compatible (works on SQLite, PostgreSQL, MySQL).
    """
    from django.db.models import Max
    six_months_ago = timezone.now().date() - timedelta(days=180)
    
    # Identify students whose most recent visit date was at least 6 months ago
    students_with_last_visit = (
        ClinicalVisit.objects.values('student')
        .annotate(latest_visit=Max('visit_date'))
        .filter(latest_visit__lte=six_months_ago)
    )
    
    reminders_sent = 0
    for entry in students_with_last_visit:
        student_id = entry['student']
        student = Student.objects.filter(pk=student_id).first()
        if not student:
            continue

        # Check if they already had a follow-up recently
        has_recent_follow_up = ClinicalVisit.objects.filter(
            student=student,
            visit_date__gt=six_months_ago
        ).exists()

        if not has_recent_follow_up:
            # Here you would integrate with an email or SMS service (e.g., SendGrid, Twilio)
            print(f"[Phase 4.1] Sending follow-up reminder for Student: {student.student_id}")
            reminders_sent += 1
            
    return f"Sent {reminders_sent} follow-up reminders."

def _filtered_export_visits(student_ids=None, from_date=None, to_date=None):
    from typing import cast, Any

    visits = cast(Any, ClinicalVisit.objects).get_full_export_data().order_by("visit_date", "id")
    if student_ids:
        visits = visits.filter(student__student_id__in=student_ids)
    if from_date:
        visits = visits.filter(visit_date__gte=from_date)
    if to_date:
        visits = visits.filter(visit_date__lte=to_date)
    return visits


@shared_task
def generate_export_task(student_ids=None, from_date=None, to_date=None, export_format="excel", sections=None):
    """
    Background task to generate an export file and save it to the media directory.
    Returns the URL to download the file.
    """
    visits = _filtered_export_visits(student_ids=student_ids, from_date=from_date, to_date=to_date)
    headers = get_export_headers(sections)

    filename = f"Study_Export_{uuid.uuid4().hex[:8]}.{'csv' if export_format == 'csv' else 'xlsx'}"
    export_dir = os.path.join(settings.MEDIA_ROOT, 'exports')
    os.makedirs(export_dir, exist_ok=True)
    filepath = os.path.join(export_dir, filename)

    if export_format == "csv":
        with open(filepath, 'w', newline='', encoding='utf-8') as f:
            writer = csv.writer(f)
            writer.writerow(headers)
            for v in visits.iterator(chunk_size=1000):
                flat = flatten_clinical_visit(v, sections=sections)
                writer.writerow([flat.get(h, "") for h in headers])
    else:
        write_visits_to_excel(visits, filepath, sections=sections)

    return f"/api/admin/exports/download/{filename}"


def generate_anonymized_export_task(export_format="csv", from_date=None, to_date=None, sections=None):
    """
    Phase 4.3: Machine Learning Preparation
    Exports clinical data stripped of PII (name, raw student ID, school) for model training.
    """
    import hashlib

    visits = _filtered_export_visits(from_date=from_date, to_date=to_date)
    fmt = (export_format or "csv").strip().lower()
    is_excel = fmt in {"excel", "xlsx"}
    ext = "xlsx" if is_excel else "csv"
    filename = f"Anonymized_ML_Export_{uuid.uuid4().hex[:8]}.{ext}"
    export_dir = os.path.join(settings.MEDIA_ROOT, 'exports', 'ml_ready')
    os.makedirs(export_dir, exist_ok=True)
    filepath = os.path.join(export_dir, filename)

    pii_headers = {
        'student_id',
        'studentid',
        'name',
        'student_name',
        'studentname',
        'school',
        'school_name',
        'schoolname',
        'created_by',
        'createdby',
    }
    headers = get_export_headers(sections)
    safe_headers = [
        h for h in headers
        if h.lower().replace(' ', '_') not in pii_headers
        and h.lower().replace('_', '').replace(' ', '') not in pii_headers
    ]
    final_headers = ['anonymized_id'] + safe_headers

    if is_excel:
        from openpyxl import Workbook
        from openpyxl.utils import get_column_letter

        wb = Workbook()
        ws = wb.active
        if ws is not None:
            ws.title = "Anonymized ML Export"
            ws.append(final_headers)
            for v in visits.iterator(chunk_size=1000):
                flat = flatten_clinical_visit(v, sections=sections)
                hashed_id = hashlib.sha256(v.student.student_id.encode()).hexdigest()[:16]
                ws.append([hashed_id] + [flat.get(h, "") for h in safe_headers])
            for col_idx, header in enumerate(final_headers, start=1):
                ws.column_dimensions[get_column_letter(col_idx)].width = max(len(str(header)) + 4, 16)
        wb.save(filepath)
    else:
        with open(filepath, 'w', newline='', encoding='utf-8') as f:
            writer = csv.writer(f)
            writer.writerow(final_headers)

            for v in visits.iterator(chunk_size=1000):
                flat = flatten_clinical_visit(v, sections=sections)
                hashed_id = hashlib.sha256(v.student.student_id.encode()).hexdigest()[:16]
                row = [hashed_id] + [flat.get(h, "") for h in safe_headers]
                writer.writerow(row)

    return f"/api/admin/exports/download/ml_ready/{filename}"

