"""Clinical data service helpers."""

from django.db import transaction
from django.utils.timezone import now
from backend.clinic.models import Student
from backend.clinic.models import AwarenessSafety, ClinicalHistory, ClinicalVisit, EnvironmentalFactor, LifestyleBehavior, OcularExamination
from backend.core.serializers import (
    AwarenessSafetySerializer,
    ClinicalHistorySerializer,
    ClinicalVisitSerializer,
    EnvironmentalFactorSerializer,
    LifestyleBehaviorSerializer,
    OcularExaminationSerializer,
    StudentWriteSerializer,
)

def update_next_follow_up_date(visit: ClinicalVisit):
    """
    Calculates and updates the student's next follow-up date based on the visit date.
    """
    if visit.status in ['submitted', 'validated', 'locked']:
        from datetime import timedelta
        new_date = visit.visit_date + timedelta(days=180)
        if not visit.student.next_follow_up_date or new_date > visit.student.next_follow_up_date:
            visit.student.next_follow_up_date = new_date
            visit.student.save(update_fields=['next_follow_up_date'])

def get_student_timeline_data(student):
    """
    Constructs the timeline of clinical visits for a given student.
    """
    visits = ClinicalVisit.objects.filter(student=student).select_related(
        'lifestylebehavior',
        'environmentalfactor',
        'clinicalhistory',
        'awarenesssafety',
        'ocularexamination'
    ).order_by('visit_date', 'created_at', 'id')

    serializer = ClinicalVisitSerializer(visits, many=True)
    return serializer.data

def build_visit_detail_payload(visit):
    """Serialize a clinical visit with its related section data for detail views."""
    return {
        "id": visit.id,
        "visit_date": visit.visit_date,
        "visit_type": visit.visit_type,
        "student_name": visit.student.name,
        "student_id": visit.student.student_id,
        "lifestyle": LifestyleBehaviorSerializer(visit.get_lifestyle).data if visit.get_lifestyle else None,
        "ocular": OcularExaminationSerializer(visit.get_ocular_exam).data if visit.get_ocular_exam else None,
        "environment": EnvironmentalFactorSerializer(visit.get_environment).data if visit.get_environment else None,
        "history": ClinicalHistorySerializer(visit.get_clinical_history).data if visit.get_clinical_history else None,
        "awareness": AwarenessSafetySerializer(visit.get_awareness).data if visit.get_awareness else None,
    }

def update_student_with_clinical_data(student, payload, user):
    """
    Updates student details and their baseline clinical visit data.
    Returns (success, error_data).
    """
    clean_payload = dict(payload)
    if clean_payload.get("school") and not clean_payload.get("school_name"):
        clean_payload["school_name"] = clean_payload.get("school")

    serializer = StudentWriteSerializer(student, data=clean_payload, partial=True)
    if serializer.is_valid():
        with transaction.atomic():
            serializer.save()

            baseline = ClinicalVisit.objects.filter(student=student, visit_type='BASELINE').first()
            section_keys = ('ocular', 'lifestyle', 'environment', 'history', 'awareness', 'dynamic_responses')
            has_non_empty_section_data = any(
                val is not None and val != ""
                for k in section_keys
                if  isinstance(clean_payload.get(k), dict)
                for val in clean_payload[k].values()
            )

            if not baseline and has_non_empty_section_data:
                baseline = ClinicalVisit.objects.create(
                    student=student,
                    visit_type='BASELINE',
                    visit_date=now().date(),
                    created_by=user,
                    status='submitted'
                )

            if baseline:
                def update_section(model_class, serializer_class, data_key):
                    if data_key in clean_payload and isinstance(clean_payload[data_key], dict):
                        sec_ser = serializer_class(data=clean_payload[data_key], partial=True)
                        if sec_ser.is_valid(raise_exception=True):
                            model_class.objects.update_or_create(visit=baseline, defaults=sec_ser.validated_data)

                update_section(OcularExamination, OcularExaminationSerializer, 'ocular')
                update_section(LifestyleBehavior, LifestyleBehaviorSerializer, 'lifestyle')
                update_section(EnvironmentalFactor, EnvironmentalFactorSerializer, 'environment')
                update_section(ClinicalHistory, ClinicalHistorySerializer, 'history')
                update_section(AwarenessSafety, AwarenessSafetySerializer, 'awareness')

                if isinstance(clean_payload.get('dynamic_responses'), dict):
                    merged = dict(baseline.dynamic_responses or {})
                    merged.update(clean_payload['dynamic_responses'])
                    baseline.dynamic_responses = merged
                    baseline.save(update_fields=['dynamic_responses'])

                update_next_follow_up_date(baseline)
        
        return True, None
    return False, serializer.errors
