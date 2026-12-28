"""Serializers for the Myopia study API."""

import logging
from datetime import date

from django.contrib.auth import get_user_model
from django.contrib.auth.password_validation import validate_password
from django.core.exceptions import ValidationError as DjangoValidationError
from django.db import transaction
from rest_framework import serializers

from backend.clinic.models import FormQuestion, Student
from backend.accounts.models import Profile
from backend.clinic.models import AwarenessSafety, ClinicalHistory, ClinicalVisit, EnvironmentalFactor, LifestyleBehavior, OcularExamination
from backend.accounts.serializers import (
    AdminUserCreateSerializer,
    SignupSerializer,
    UserSerializer,
)
from rest_framework_simplejwt.serializers import TokenObtainPairSerializer



__all__ = [
    "AdminUserCreateSerializer",
    "SignupSerializer",
    "UserSerializer",
    "FormQuestionSerializer",
    "LifestyleBehaviorSerializer",
    "EnvironmentalFactorSerializer",
    "ClinicalHistorySerializer",
    "AwarenessSafetySerializer",
    "OcularExaminationSerializer",
    "StudentReadSerializer",
    "StudentWriteSerializer",
    "ClinicalVisitSerializer",
    "BaselineVisitSerializer",
    "FollowupVisitSerializer",
]


User = get_user_model()
logger = logging.getLogger(__name__)

def _create_visit_sections(visit, data_dict):
    """Create related clinical sections for a visit from keyed payload."""
    section_map = {
        "lifestyle": LifestyleBehavior,
        "environment": EnvironmentalFactor,
        "history": ClinicalHistory,
        "awareness": AwarenessSafety,
        "ocular": OcularExamination,
    }
    for key, model_class in section_map.items():
        section_data = data_dict.pop(key, {})
        if section_data:
            model_class.objects.create(visit=visit, **section_data)



class FormQuestionSerializer(serializers.ModelSerializer):
    class Meta:
        model = FormQuestion
        fields = [
            "id",
            "section",
            "label",
            "input_type",
            "order",
            "is_active",
            "created_at",
            "updated_at",
        ]
        read_only_fields = ["id", "created_at", "updated_at"]

# --- Sub-Section Serializers ---
class LifestyleBehaviorSerializer(serializers.ModelSerializer):
    class Meta:
        model = LifestyleBehavior
        exclude = ["visit", "created_at"]


class EnvironmentalFactorSerializer(serializers.ModelSerializer):
    class Meta:
        model = EnvironmentalFactor
        exclude = ["visit", "created_at"]


class ClinicalHistorySerializer(serializers.ModelSerializer):
    class Meta:
        model = ClinicalHistory
        exclude = ["visit", "created_at"]


class AwarenessSafetySerializer(serializers.ModelSerializer):
    class Meta:
        model = AwarenessSafety
        exclude = ["visit", "created_at"]


class OcularExaminationSerializer(serializers.ModelSerializer):
    class Meta:
        model = OcularExamination
        exclude = ["visit", "created_at"]


class StudentReadSerializer(serializers.ModelSerializer):
    follow_up_number = serializers.SerializerMethodField()
    last_visit = serializers.SerializerMethodField()

    class Meta:
        model = Student
        fields = [
            "student_id",
            "name",
            "age",
            "gender",
            "school_name",
            "height",
            "weight",
            "parental_myopia",
            "next_follow_up_date",
            "created_at",
            "status",
            "follow_up_number",
            "last_visit",
        ]
        read_only_fields = fields

    def get_follow_up_number(self, obj):
        if hasattr(obj, 'followup_count'):
            return obj.followup_count
        return obj.clinicalvisit_set.filter(visit_type='FOLLOW_UP').count()

    def get_last_visit(self, obj):
        if hasattr(obj, 'latest_visit_date'):
            return obj.latest_visit_date
        last_visit = obj.clinicalvisit_set.order_by('-visit_date').first()
        if last_visit:
            return last_visit.visit_date
        return None

class StudentWriteSerializer(serializers.ModelSerializer):
    class Meta:
        model = Student
        fields = [
            "name",
            "age",
            "gender",
            "school_name",
            "height",
            "weight",
            "parental_myopia",
            "num_siblings",
            "birth_order",
            "siblings_myopia",
            "status",
        ]


# --- Main Visit Serializer (With Safety Checks) ---
class ClinicalVisitSerializer(serializers.ModelSerializer):
    # Using 'get_...' properties avoids "RelatedObjectDoesNotExist" errors
    lifestyle = LifestyleBehaviorSerializer(source='get_lifestyle', read_only=True)
    environment = EnvironmentalFactorSerializer(source='get_environment', read_only=True)
    history = ClinicalHistorySerializer(source='get_clinical_history', read_only=True)
    awareness = AwarenessSafetySerializer(source='get_awareness', read_only=True)
    ocular = OcularExaminationSerializer(source='get_ocular_exam', read_only=True)

    class Meta:
        model = ClinicalVisit
        fields = [
            "id",
            "visit_date",
            "visit_type",
            "lifestyle",
            "environment",
            "history",
            "awareness",
            "ocular",
            "dynamic_responses",
        ]


# --- Writable Serializers for Form Submission ---

class BaselineVisitSerializer(serializers.Serializer):
    # Student Fields
    name = serializers.CharField(max_length=100)
    age = serializers.IntegerField(min_value=1, max_value=120)
    gender = serializers.CharField(max_length=10)
    school_name = serializers.CharField(max_length=100, required=False, allow_blank=True, allow_null=True)
    height = serializers.FloatField(required=False, allow_null=True, min_value=0)
    weight = serializers.FloatField(required=False, allow_null=True, min_value=0)
    parental_myopia = serializers.CharField(max_length=20, required=False, allow_blank=True, allow_null=True)
    num_siblings = serializers.IntegerField(required=False, allow_null=True, min_value=0)
    birth_order = serializers.CharField(max_length=20, required=False, allow_blank=True, allow_null=True)
    siblings_myopia = serializers.IntegerField(required=False, allow_null=True, min_value=0)
    
    # Visit Fields
    visit_date = serializers.DateField(default=date.today)
    face_image = serializers.CharField(required=False, allow_blank=True, allow_null=True)

    # Nested Sections
    lifestyle = LifestyleBehaviorSerializer(required=False)
    environment = EnvironmentalFactorSerializer(required=False)
    history = ClinicalHistorySerializer(required=False)
    awareness = AwarenessSafetySerializer(required=False)
    ocular = OcularExaminationSerializer(required=False)
    dynamic_responses = serializers.JSONField(required=False)

    def create(self, validated_data):
        # Extract visit-specific fields
        dynamic_responses = validated_data.pop('dynamic_responses', None) or {}
        visit_date = validated_data.pop('visit_date', date.today())
        face_image = validated_data.pop('face_image', None)
        user = self.context['request'].user if 'request' in self.context else None
        if user and not user.is_authenticated: user = None

        # Extract section data so remaining validated_data belongs to Student
        sections_data = {key: validated_data.pop(key, {}) for key in ['lifestyle', 'environment', 'history', 'awareness', 'ocular']
        }

        #Run biometric extraction before opening a DB transaction.
        face_encoding = None
        if face_image:
            from backend.face_recognition.engine import FaceRecognitionService
            from backend.face_recognition.exceptions import (
                CorruptedImageError,
                FaceSpoofDetectedError,
                LowQualityFaceError,
                MultipleFacesFoundError,
                NoFaceFoundError,
                )
                
            try:
                face_encoding = FaceRecognitionService.get_face_encoding(face_image, is_base64=True
                )
            except (
                    NoFaceFoundError,
                    MultipleFacesFoundError,
                    LowQualityFaceError,
                    FaceSpoofDetectedError,
                    CorruptedImageError,
                    ValueError,
                ) as e:
                    raise serializers.ValidationError({"face_image": str(e)})
            
            except Exception:
                    logger.exception("Error extracting face encoding during student registration.")
                    raise serializers.ValidationError({"face_image": "Failed to process image."})

        with transaction.atomic():
            student = Student.objects.create(
                **validated_data,
                face_encoding=face_encoding,
            )
            visit = ClinicalVisit.objects.create(
                student=student,
                created_by=user,
                visit_date=visit_date,
                visit_type="BASELINE",
                dynamic_responses=dynamic_responses,
            )
            _create_visit_sections(visit, sections_data)

            from backend.clinic.services import update_next_follow_up_date
            update_next_follow_up_date(visit)

        return student
class FollowupVisitSerializer(serializers.Serializer):
    student_id = serializers.CharField()
    visit_date = serializers.DateField(default=date.today)
    
    lifestyle = LifestyleBehaviorSerializer(required=False)
    environment = EnvironmentalFactorSerializer(required=False)
    history = ClinicalHistorySerializer(required=False)
    awareness = AwarenessSafetySerializer(required=False)
    ocular = OcularExaminationSerializer(required=False)
    dynamic_responses = serializers.JSONField(required=False)

    def validate_student_id(self, value):
        if not Student.objects.filter(student_id=value).exists():
            raise serializers.ValidationError("Student not found.")
        return value

    def create(self, validated_data):
        student_id = validated_data.pop('student_id')
        visit_date = validated_data.pop('visit_date', date.today())
        dynamic_responses = validated_data.pop('dynamic_responses', None) or {}
        
        try:
            student = Student.objects.get(student_id=student_id)
        except Student.DoesNotExist:
            raise serializers.ValidationError({"student_id": "Student not found."})

        user = self.context['request'].user if 'request' in self.context else None
        if user and not user.is_authenticated: user = None
        
        with transaction.atomic():
            visit = ClinicalVisit.objects.create(
                student=student,
                created_by=user,
                visit_date=visit_date,
                visit_type="FOLLOW_UP",
                dynamic_responses=dynamic_responses,
            )

            _create_visit_sections(visit, validated_data)

            from backend.clinic.services import update_next_follow_up_date
            update_next_follow_up_date(visit)

        return visit
