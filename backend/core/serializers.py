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

from rest_framework_simplejwt.serializers import TokenObtainPairSerializer


class MyTokenObtainPairSerializer(TokenObtainPairSerializer):
    @classmethod
    def get_token(cls, user):
        token = super().get_token(user)
        return token

    def validate(self, attrs):
        username = attrs.get(self.username_field)
        password = attrs.get("password")

        from django.contrib.auth import get_user_model
        User = get_user_model()

        # Check if user exists (resolving email if necessary, but assuming username or email)
        user = User.objects.filter(username=username).first()
        if not user:
            user = User.objects.filter(email__iexact=username).first()

        if not user:
            raise serializers.ValidationError({"detail": "user/Admin not found"})

        if not user.check_password(password):
            raise serializers.ValidationError({"detail": "password does not match"})

        if not user.is_active:
            raise serializers.ValidationError({"detail": "inactive"})

        # Store the user for later access in the view
        self.user = user

        # Proceed with normal validation now that we've checked the specifics
        # We need to pass the resolved username back into attrs in case it was an email
        attrs[self.username_field] = user.username
        data = super().validate(attrs)
        # The tokens are handled by the view to be set as cookies,
        # so they are not included in the final response body.
        return data

__all__ = [
    "MyTokenObtainPairSerializer",
    "SignupSerializer",
    "AdminUserCreateSerializer",
    "UserSerializer",
    "StudentReadSerializer",
    "StudentWriteSerializer",
    "ClinicalVisitSerializer",
    "FormQuestionSerializer",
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

class SignupSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True, min_length=8)
    confirm_password = serializers.CharField(write_only=True)

    class Meta:
        model = User
        fields = (
            "username",
            "email",
            "password",
            "confirm_password",
            "first_name",
            "last_name",
        )

    def validate(self, attrs):
        if attrs.get('password') != attrs.get('confirm_password'):
            raise serializers.ValidationError({"password": "Passwords must match."})

        email = attrs.get('email')
        if email and User.objects.filter(email__iexact=email).exists():
            raise serializers.ValidationError({"email": "This email address is already in use."})

        pwd = attrs.get('password')
        if pwd:
            try:
                validate_password(pwd)
            except DjangoValidationError as e:
                raise serializers.ValidationError({'password': list(e.messages)})
        return attrs

    def create(self, validated_data):
        validated_data.pop('confirm_password')

        with transaction.atomic():
            user = User.objects.create_user(
                username=validated_data['username'],
                email=validated_data['email'],
                password=validated_data['password'],
                first_name=validated_data.get('first_name', ''),
                last_name=validated_data.get('last_name', ''),
                is_active=False
            )
            Profile.objects.create(user=user)
        return user


class AdminUserCreateSerializer(SignupSerializer):
    role = serializers.ChoiceField(choices=("Admin", "User"), required=False, default="User")

    class Meta(SignupSerializer.Meta):
        fields = SignupSerializer.Meta.fields + ("role",)

    def create(self, validated_data):
        role = validated_data.pop("role", "User")
        user = super().create(validated_data)
        user.is_active = True
        user.is_staff = role == "Admin"
        user.save(update_fields=["is_active", "is_staff"])

        if hasattr(user, "profile"):
            user.profile.email_verified = True
            user.profile.save(update_fields=["email_verified"])
        return user

class UserSerializer(serializers.ModelSerializer):
    role = serializers.SerializerMethodField()
    full_name = serializers.SerializerMethodField()
    email_verified = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = (
            "id",
            "username",
            "email",
            "first_name",
            "last_name",
            "full_name",
            "role",
            "is_active",
            "date_joined",
            "last_login",
            "email_verified",
            "is_staff",
        )

    def get_role(self, obj):
        return "admin" if obj.is_staff else "user"

    def get_full_name(self, obj):
        return f"{obj.first_name} {obj.last_name}".strip()

    def get_email_verified(self, obj):
        try:
            return obj.profile.email_verified
        except (AttributeError, Profile.DoesNotExist):
            return False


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
    age = serializers.IntegerField()
    gender = serializers.CharField(max_length=10)
    school_name = serializers.CharField(required=False, allow_blank=True, allow_null=True)
    height = serializers.FloatField(required=False, allow_null=True)
    weight = serializers.FloatField(required=False, allow_null=True)
    parental_myopia = serializers.CharField(required=False, allow_blank=True, allow_null=True)
    num_siblings = serializers.IntegerField(required=False, allow_null=True)
    birth_order = serializers.CharField(required=False, allow_blank=True, allow_null=True)
    siblings_myopia = serializers.IntegerField(required=False, allow_null=True)
    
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
        dynamic_responses = validated_data.pop('dynamic_responses', {})
        visit_date = validated_data.pop('visit_date', date.today())
        face_image = validated_data.pop('face_image', None)
        user = self.context['request'].user if 'request' in self.context else None
        if user and not user.is_authenticated: user = None

        # Extract section data so remaining validated_data belongs to Student
        sections_data = {key: validated_data.pop(key, {}) for key in ['lifestyle', 'environment', 'history', 'awareness', 'ocular']}

        with transaction.atomic():
            # Remaining validated_data belongs to Student
            student = Student.objects.create(**validated_data)

            if face_image:
                from backend.face_recognition.engine import FaceRecognitionService
                from backend.face_recognition.exceptions import NoFaceFoundError, MultipleFacesFoundError
                try:
                    encoding = FaceRecognitionService.get_face_encoding(face_image, is_base64=True)
                    student.face_encoding = encoding
                    student.save(update_fields=['face_encoding'])
                except (NoFaceFoundError, MultipleFacesFoundError, ValueError) as e:
                    raise serializers.ValidationError({"face_image": str(e)})
                except Exception as e:
                    import logging
                    logger = logging.getLogger(__name__)
                    logger.exception("Error extracting face encoding during student registration.")
                    raise serializers.ValidationError({"face_image": "Failed to process image."})

            visit = ClinicalVisit.objects.create(                student=student,
                created_by=user,
                visit_date=visit_date,
                visit_type="BASELINE",
                dynamic_responses=dynamic_responses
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

    def validate_student_id(self, value):
        if not Student.objects.filter(student_id=value).exists():
            raise serializers.ValidationError("Student not found.")
        return value

    def create(self, validated_data):
        student_id = validated_data.pop('student_id')
        visit_date = validated_data.pop('visit_date', date.today())
        student = Student.objects.get(student_id=student_id)
        user = self.context['request'].user if 'request' in self.context else None
        if user and not user.is_authenticated: user = None
        
        with transaction.atomic():
            visit = ClinicalVisit.objects.create(
                student=student,
                created_by=user,
                visit_date=visit_date,
                visit_type="FOLLOW_UP"
            )

            _create_visit_sections(visit, validated_data)

            from backend.clinic.services import update_next_follow_up_date
            update_next_follow_up_date(visit)

        return visit
