import csv
import os
import tempfile
import uuid
from datetime import timedelta
from django.utils import timezone
from celery import shared_task
from django.conf import settings
from backend.clinic.models import ClinicalVisit, Student
from backend.clinic.data_exchange import flatten_clinical_visit, get_export_headers, sanitize_export_cell, write_visits_to_excel

EXPORT_CONTENT_TYPES = {
    ".csv": "text/csv",
    ".xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
}


def generate_gcs_signed_export_url(blob_name: str, filename: str, content_type: str) -> str:
    """Generate a V4 signed download URL for a GCS export object.

    Supports both static service-account key credentials (local/keyfile) and
    Cloud Run Workload Identity / GCE Metadata ADC via IAM SignBlob.
    """
    from google.auth import default as google_auth_default
    from google.auth.transport.requests import Request as GoogleAuthRequest
    from google.cloud import storage

    bucket_name = getattr(settings, "GCS_BUCKET_NAME", "").strip()
    if not bucket_name:
        raise ValueError("GCS_BUCKET_NAME is not configured.")

    expiration_seconds = int(getattr(settings, "GCS_EXPORT_URL_EXPIRATION_SECONDS", 900))
    client = storage.Client()
    blob = client.bucket(bucket_name).blob(blob_name)

    sign_kwargs = {
        "version": "v4",
        "expiration": timedelta(seconds=expiration_seconds),
        "method": "GET",
        "response_disposition": f'attachment; filename="{filename}"',
        "response_type": content_type,
    }

    credentials, _ = google_auth_default()
    if not hasattr(credentials, "signer"):
        credentials.refresh(GoogleAuthRequest())
        signing_email = (
            getattr(settings, "GCS_SIGNING_SERVICE_ACCOUNT_EMAIL", "").strip()
            or getattr(credentials, "service_account_email", "")
        )
        if signing_email:
            sign_kwargs["service_account_email"] = signing_email
            sign_kwargs["access_token"] = credentials.token

    return blob.generate_signed_url(**sign_kwargs)


def _upload_export_to_gcs(local_filepath: str, relative_export_path: str, filename: str, content_type: str) -> str:
    """Upload a generated export file to private GCS and return a V4 signed URL."""
    from google.cloud import storage

    bucket_name = getattr(settings, "GCS_BUCKET_NAME", "").strip()
    blob_name = f"exports/{relative_export_path.lstrip('/')}"
    client = storage.Client()
    blob = client.bucket(bucket_name).blob(blob_name)
    blob.content_disposition = f'attachment; filename="{filename}"'
    blob.upload_from_filename(local_filepath, content_type=content_type)
    return generate_gcs_signed_export_url(blob_name, filename, content_type)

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
    Generate an export file and store it in GCS (returning a V4 signed URL) when
    GCS_BUCKET_NAME is configured, or in local MEDIA_ROOT/exports/ for local dev.
    """
    visits = _filtered_export_visits(student_ids=student_ids, from_date=from_date, to_date=to_date)
    headers = get_export_headers(sections)

    fmt = (export_format or "excel").strip().lower()
    is_csv = fmt == "csv"
    ext = "csv" if is_csv else "xlsx"
    filename = f"Study_Export_{uuid.uuid4().hex[:8]}.{ext}"
    content_type = EXPORT_CONTENT_TYPES[f".{ext}"]

    def _write_file(filepath: str):
        if is_csv:
            with open(filepath, "w", newline="", encoding="utf-8") as f:
                writer = csv.writer(f)
                writer.writerow(headers)
                for v in visits.iterator(chunk_size=1000):
                    flat = flatten_clinical_visit(v, sections=sections)
                    writer.writerow([sanitize_export_cell(flat.get(h, "")) for h in headers])
        else:
            write_visits_to_excel(visits, filepath, sections=sections)

    if getattr(settings, "GCS_BUCKET_NAME", "").strip():
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp_path = os.path.join(tmpdir, filename)
            _write_file(tmp_path)
            return _upload_export_to_gcs(tmp_path, filename, filename, content_type)

    export_dir = os.path.join(settings.MEDIA_ROOT, "exports")
    os.makedirs(export_dir, exist_ok=True)
    filepath = os.path.join(export_dir, filename)
    _write_file(filepath)
    return f"/api/admin/exports/download/{filename}"


@shared_task
def generate_anonymized_export_task(export_format="csv", from_date=None, to_date=None, sections=None):
    """
    Phase 4.3: Machine Learning Preparation
    Exports clinical data stripped of PII (name, raw student ID, school) for model training.
    """
    import hashlib
    import hmac

    visits = _filtered_export_visits(from_date=from_date, to_date=to_date)
    fmt = (export_format or "csv").strip().lower()
    is_excel = fmt in {"excel", "xlsx"}
    ext = "xlsx" if is_excel else "csv"
    filename = f"Anonymized_ML_Export_{uuid.uuid4().hex[:8]}.{ext}"
    content_type = EXPORT_CONTENT_TYPES[f".{ext}"]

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

    pseudonym_key = f"ml-export:{settings.SECRET_KEY}".encode()

    def _pseudonym(student_id: str) -> str:
        return hmac.new(pseudonym_key, student_id.encode(), hashlib.sha256).hexdigest()[:16]

    def _write_file(filepath: str):
        if is_excel:
            from openpyxl import Workbook
            from openpyxl.utils import get_column_letter

            wb = Workbook(write_only=True)
            ws = wb.create_sheet(title="Anonymized ML Export")
            for col_idx, header in enumerate(final_headers, start=1):
                ws.column_dimensions[get_column_letter(col_idx)].width = max(len(str(header)) + 4, 16)
            ws.append(final_headers)
            for v in visits.iterator(chunk_size=1000):
                flat = flatten_clinical_visit(v, sections=sections)
                row = [_pseudonym(v.student.student_id)] + [
                    sanitize_export_cell(flat.get(h, "")) for h in safe_headers
                ]
                ws.append(row)
            wb.save(filepath)
        else:
            with open(filepath, 'w', newline='', encoding='utf-8') as f:
                writer = csv.writer(f)
                writer.writerow(final_headers)

                for v in visits.iterator(chunk_size=1000):
                    flat = flatten_clinical_visit(v, sections=sections)
                    row = [_pseudonym(v.student.student_id)] + [
                        sanitize_export_cell(flat.get(h, "")) for h in safe_headers
                    ]
                    writer.writerow(row)

    relative_path = f"ml_ready/{filename}"
    if getattr(settings, "GCS_BUCKET_NAME", "").strip():
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp_path = os.path.join(tmpdir, filename)
            _write_file(tmp_path)
            return _upload_export_to_gcs(tmp_path, relative_path, filename, content_type)

    export_dir = os.path.join(settings.MEDIA_ROOT, 'exports', 'ml_ready')
    os.makedirs(export_dir, exist_ok=True)
    filepath = os.path.join(export_dir, filename)
    _write_file(filepath)
    return f"/api/admin/exports/download/{relative_path}"
