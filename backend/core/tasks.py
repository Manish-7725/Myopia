import os
import uuid
import time
from datetime import timedelta
from django.utils import timezone
from celery import shared_task
from django.conf import settings
from django.core.files.base import ContentFile
from backend.clinic.models import ClinicalVisit, Student
from backend.clinic.data_exchange import flatten_clinical_visit
import io
import csv

@shared_task
def send_follow_up_reminders():
    """
    Phase 4.1: Automated Notifications
    Identify students whose last visit was 6 months ago and have no follow-up scheduled.
    """
    six_months_ago = timezone.now().date() - timedelta(days=180)
    
    # Get students whose most recent visit was approximately 6 months ago
    recent_visits = ClinicalVisit.objects.filter(visit_date__lte=six_months_ago).select_related('student').order_by('student', '-visit_date').distinct('student')
    
    reminders_sent = 0
    for visit in recent_visits:
        # Check if they already had a follow-up recently
        has_recent_follow_up = ClinicalVisit.objects.filter(
            student=visit.student,
            visit_date__gt=six_months_ago
        ).exists()

        if not has_recent_follow_up:
            # Here you would integrate with an email or SMS service (e.g., SendGrid, Twilio)
            print(f"[Phase 4.1] Sending follow-up reminder for Student: {visit.student.student_id}")
            reminders_sent += 1
            
    return f"Sent {reminders_sent} follow-up reminders."

@shared_task
def generate_export_task(student_ids=None, from_date=None, to_date=None, export_format="excel"):
    """
    Background task to generate an export file and save it to the media directory.
    Returns the URL to download the file.
    """
    from typing import cast, Any
    visits = cast(Any, ClinicalVisit.objects).get_full_export_data()

    if student_ids:
        visits = visits.filter(student__student_id__in=student_ids)
    if from_date:
        visits = visits.filter(visit_date__gte=from_date)
    if to_date:
        visits = visits.filter(visit_date__lte=to_date)

    filename = f"Study_Export_{uuid.uuid4().hex[:8]}.{'csv' if export_format == 'csv' else 'xlsx'}"
    export_dir = os.path.join(settings.MEDIA_ROOT, 'exports')
    os.makedirs(export_dir, exist_ok=True)
    filepath = os.path.join(export_dir, filename)

    if export_format == "csv":
        with open(filepath, 'w', newline='', encoding='utf-8') as f:
            writer = csv.writer(f)
            first_visit = visits.first()
            if first_visit:
                headers = list(flatten_clinical_visit(first_visit).keys())
                writer.writerow(headers)
                for v in visits.iterator(chunk_size=1000):
                    flat = flatten_clinical_visit(v)
                    writer.writerow([flat.get(h, "") for h in headers])
    else:
        from openpyxl import Workbook
        from openpyxl.cell import WriteOnlyCell
        from openpyxl.styles import PatternFill, Font, Alignment, Border, Side
        
        wb = Workbook(write_only=True)
        ws = wb.create_sheet()
        header_fill = PatternFill(start_color="0EA5E9", end_color="0EA5E9", fill_type="solid")
        header_font = Font(color="FFFFFF", bold=True)
        row_fill_even = PatternFill(start_color="F0F9FF", end_color="F0F9FF", fill_type="solid")
        thin_border = Border(left=Side(style='thin'), right=Side(style='thin'), top=Side(style='thin'), bottom=Side(style='thin'))
        alignment = Alignment(horizontal='center', vertical='center')

        first_visit = visits.first()
        if first_visit:
            headers = list(flatten_clinical_visit(first_visit).keys())
            header_row = []
            for h in headers:
                cell = WriteOnlyCell(ws, value=h)
                cell.fill = header_fill
                cell.font = header_font
                cell.alignment = alignment
                cell.border = thin_border
                header_row.append(cell)
            ws.append(header_row)

            for i, v in enumerate(visits.iterator(chunk_size=1000), start=2):
                flat = flatten_clinical_visit(v)
                row = []
                fill = row_fill_even if i % 2 == 0 else None
                for h in headers:
                    val = flat.get(h, "")
                    cell = WriteOnlyCell(ws, value=val)
                    if fill:
                        cell.fill = fill
                    cell.border = thin_border
                    cell.alignment = alignment
                    row.append(cell)
                ws.append(row)
        wb.save(filepath)

    return f"{settings.MEDIA_URL}exports/{filename}"

def generate_anonymized_export_task(export_format="csv"):
    """
    Phase 4.3: Machine Learning Preparation
    Exports clinical data stripped of PII (name, raw student ID) for model training.
    """
    import hashlib
    from typing import cast, Any
    
    visits = cast(Any, ClinicalVisit.objects).get_full_export_data()
    filename = f"Anonymized_ML_Export_{uuid.uuid4().hex[:8]}.csv"
    export_dir = os.path.join(settings.MEDIA_ROOT, 'exports', 'ml_ready')
    os.makedirs(export_dir, exist_ok=True)
    filepath = os.path.join(export_dir, filename)

    with open(filepath, 'w', newline='', encoding='utf-8') as f:
        writer = csv.writer(f)
        first_visit = visits.first()
        if first_visit:
            headers = list(flatten_clinical_visit(first_visit).keys())
            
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
            safe_headers = [
                h for h in headers
                if h.lower().replace(' ', '_') not in pii_headers
                and h.lower().replace('_', '').replace(' ', '') not in pii_headers
            ]
            
            # Add hashed ID for tracking within the dataset without revealing identity
            final_headers = ['anonymized_id'] + safe_headers
            writer.writerow(final_headers)
            
            for v in visits.iterator(chunk_size=1000):
                flat = flatten_clinical_visit(v)
                
                # Generate a consistent hash for the student ID
                hashed_id = hashlib.sha256(v.student.student_id.encode()).hexdigest()[:16]
                
                row = [hashed_id] + [flat.get(h, "") for h in safe_headers]
                writer.writerow(row)
                
    return f"{settings.MEDIA_URL}exports/ml_ready/{filename}"

