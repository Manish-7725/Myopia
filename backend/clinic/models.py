import uuid
from django.db import models
from simple_history.models import HistoricalRecords
from django.conf import settings
from django.core.exceptions import ObjectDoesNotExist
from django.db.models.signals import post_delete, post_save
from django.dispatch import receiver
from django.core.cache import cache


def generate_student_id():
    return f"STU-{uuid.uuid4().hex[:8].upper()}"

class Student(models.Model):
    STATUS_CHOICES = (
        ('active', 'Active'),
        ('locked', 'Locked'),
        ('flagged', 'Flagged'),
        ('inactive', 'Inactive'),
    )
    student_id = models.CharField(
        max_length=20, unique=True, db_index=True, editable=False
    )
    name = models.CharField(max_length=100)
    school_name = models.CharField(max_length=100, blank=True, null=True)
    age = models.PositiveSmallIntegerField()
    gender = models.CharField(max_length=10)
    height = models.FloatField(blank=True, null=True)
    weight = models.FloatField(blank=True, null=True)
    parental_myopia = models.CharField(max_length=20, blank=True, null=True)
    num_siblings = models.PositiveSmallIntegerField(blank=True, null=True)
    birth_order = models.CharField(max_length=20, blank=True, null=True)
    siblings_myopia = models.PositiveSmallIntegerField(blank=True, null=True)
    status = models.CharField(max_length=10, choices=STATUS_CHOICES, default='active')
    next_follow_up_date = models.DateField(blank=True, null=True, help_text="Calculated date for the next follow-up visit (usually 6 months from last visit)")

    # Facial Biometrics
    face_encoding = models.JSONField(blank=True, null=True, help_text="128-d vector representation of the student's face")
    face_image = models.ImageField(upload_to='student_faces/', blank=True, null=True)

    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    class Meta:
        indexes = [
            models.Index(fields=['student_id'], name='student_id_idx'),
            models.Index(fields=['gender'], name='student_gender_idx'),
            models.Index(fields=['status'], name='student_status_idx'),
            models.Index(fields=['created_at'], name='student_created_idx'),
            models.Index(fields=['student_id'], condition=models.Q(face_encoding__isnull=False), 
            name='student_has_face_idx',
            ),
        ]

    def __str__(self):
        return f"{self.name} ({self.student_id})"

    def save(self, *args, **kwargs):
        if not self.student_id:
            new_id = generate_student_id()
            while Student.objects.filter(student_id=new_id).exists():
                new_id = generate_student_id()
            self.student_id = new_id
        super().save(*args, **kwargs)
        # Invalidate cache when student is saved
        self._invalidate_face_encoding_cache()
    
    @staticmethod
    def _invalidate_face_encoding_cache():
        """Clear the face encoding cache when student data changes."""
        cache.delete('face_encodings_dict')
        import logging
        logger = logging.getLogger('face_recognition')
        logger.debug("Invalidated face encoding cache")


class ClinicalVisitManager(models.Manager):
    """Custom manager to optimize export queries."""

    def get_full_export_data(self):
        return self.get_queryset().select_related(
            'student',
            'lifestylebehavior',
            'environmentalfactor',
            'clinicalhistory',
            'awarenesssafety',
            'ocularexamination'
        )

class ClinicalVisit(models.Model):
    STATUS_CHOICES = (
        ('draft', 'Draft'),
        ('submitted', 'Submitted'),
        ('validated', 'Validated'),
        ('flagged', 'Flagged'),
        ('locked', 'Locked'),
        ('invalid', 'Invalid'),
    )
    student = models.ForeignKey(Student, on_delete=models.CASCADE)
    visit_date = models.DateField()
    visit_type = models.CharField(
        max_length=15,
        choices=[("BASELINE", "Baseline"), ("FOLLOW_UP", "Follow-up")]
    )
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default='submitted')
    created_by = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.SET_NULL, null=True, blank=True, related_name='clinical_visits')
    dynamic_responses = models.JSONField(default=dict, blank=True, help_text="Stores answers for dynamic form questions")
    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    objects = ClinicalVisitManager()

    class Meta:
        constraints = [
            models.UniqueConstraint(
                fields=["student"],
                condition=models.Q(visit_type="BASELINE"),
                name="one_baseline_per_student"
            )
        ]
        indexes = [
            models.Index(fields=['visit_date']),
            models.Index(fields=['visit_type']),
            models.Index(fields=['status']),
            models.Index(fields=['created_at']),
        ]

    def _get_related_safe(self, related_name):
        """Helper to safely retrieve related one-to-one objects."""
        try:
            return getattr(self, related_name)
        except ObjectDoesNotExist:
            return None

    @property
    def get_lifestyle(self):
        return self._get_related_safe('lifestylebehavior')

    @property
    def get_environment(self):
        return self._get_related_safe('environmentalfactor')

    @property
    def get_clinical_history(self):
        return self._get_related_safe('clinicalhistory')

    @property
    def get_awareness(self):
        return self._get_related_safe('awarenesssafety')

    @property
    def get_ocular_exam(self):
        return self._get_related_safe('ocularexamination')

    def __str__(self):
        return f"{self.student.student_id} - {self.visit_date} ({self.visit_type})"


class LifestyleBehavior(models.Model):
    visit = models.OneToOneField(ClinicalVisit, on_delete=models.CASCADE)
    outdoor_time = models.TimeField(blank=True, null=True)
    outdoor_duration = models.CharField(max_length=20, blank=True, null=True, help_text="e.g. '1-2 hrs'")
    sun_exposure = models.CharField(max_length=20, blank=True, null=True)
    near_work_hours = models.CharField(max_length=20, blank=True, null=True, help_text="e.g. '2-3 hrs'")
    screen_time = models.CharField(max_length=20, blank=True, null=True, help_text="e.g. '30 mins'")
    primary_device = models.CharField(max_length=20, blank=True, null=True)
    reading_distance = models.CharField(max_length=20, blank=True, null=True)
    viewing_posture_ratio = models.CharField(max_length=20, blank=True, null=True)
    dietary_habit = models.CharField(max_length=255, blank=True, null=True)
    dietary_other = models.CharField(max_length=100, blank=True, null=True)
    sleep_duration = models.CharField(max_length=20, blank=True, null=True, help_text="e.g. '8 hrs'")
    usual_bedtime = models.CharField(max_length=20, blank=True, null=True, help_text="e.g. '10 PM'")
    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    def __str__(self):
        return f"Lifestyle for {self.visit}"

class EnvironmentalFactor(models.Model):
    visit = models.OneToOneField(ClinicalVisit, on_delete=models.CASCADE)
    school_type = models.CharField(max_length=20, blank=True, null=True)
    classroom_strength = models.CharField(max_length=20, blank=True, null=True, help_text="e.g. '>50'")
    seating_position = models.CharField(max_length=20, blank=True, null=True)
    teaching_methodology = models.CharField(max_length=30, blank=True, null=True)
    lighting = models.CharField(max_length=20, blank=True, null=True)
    sunlight_source = models.CharField(max_length=25, blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    def __str__(self):
        return f"Environment for {self.visit}"

class ClinicalHistory(models.Model):
    visit = models.OneToOneField(ClinicalVisit, on_delete=models.CASCADE)
    diagnosed_earlier = models.BooleanField(default=False)
    age_at_diagnosis = models.PositiveSmallIntegerField(blank=True, null=True)
    power_changed_last_3yrs = models.BooleanField(default=False)
    compliance = models.CharField(max_length=20, blank=True, null=True)
    previous_re = models.DecimalField(max_digits=5, decimal_places=2, blank=True, null=True)
    previous_le = models.DecimalField(max_digits=5, decimal_places=2, blank=True, null=True)
    current_re = models.DecimalField(max_digits=5, decimal_places=2, blank=True, null=True)
    current_le = models.DecimalField(max_digits=5, decimal_places=2, blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    def __str__(self):
        return f"History for {self.visit}"

class AwarenessSafety(models.Model):
    visit = models.OneToOneField(ClinicalVisit, on_delete=models.CASCADE)
    aware_eye_strain = models.BooleanField(default=False)
    access_to_vision_care = models.BooleanField(default=False)
    follows_preventive_measures = models.CharField(max_length=20, blank=True, null=True)
    source_of_awareness = models.CharField(max_length=255, blank=True, null=True)
    source_other = models.CharField(max_length=100, blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    def __str__(self):
        return f"Awareness for {self.visit}"

class OcularExamination(models.Model):
    visit = models.OneToOneField(ClinicalVisit, on_delete=models.CASCADE)
    uncorrectedvisual_acuity_right_eye = models.CharField(max_length=20, blank=True, null=True)
    uncorrectedvisual_acuity_left_eye = models.CharField(max_length=20, blank=True, null=True)
    bestcorrectedvisual_acuity_right_eye = models.CharField(max_length=20, blank=True, null=True)
    bestcorrectedvisual_acuity_left_eye = models.CharField(max_length=20, blank=True, null=True)
    cycloplegic_auto_refraction_right_eye = models.CharField(max_length=20, blank=True, null=True)
    cycloplegic_auto_refraction_left_eye = models.CharField(max_length=20, blank=True, null=True)
    spherical_power_right_eye = models.CharField(max_length=20, blank=True, null=True)
    spherical_power_left_eye = models.CharField(max_length=20, blank=True, null=True)
    axial_length_right_eye = models.CharField(max_length=20, blank=True, null=True)
    axial_length_left_eye = models.CharField(max_length=20, blank=True, null=True)
    corneal_curvature_right_eye = models.CharField(max_length=20, blank=True, null=True)
    corneal_curvature_left_eye = models.CharField(max_length=20, blank=True, null=True)
    central_corneal_thickness_right_eye = models.CharField(max_length=20, blank=True, null=True)
    central_corneal_thickness_left_eye = models.CharField(max_length=20, blank=True, null=True)
    anterior_segment_finding_right_eye = models.TextField(blank=True, null=True)
    anterior_segment_finding_left_eye = models.TextField(blank=True, null=True)
    amblyopia_or_strabismus = models.BooleanField(default=False)
    fundus_examination_finding_right_eye = models.TextField(blank=True, null=True)
    fundus_examination_finding_left_eye = models.TextField(blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    history = HistoricalRecords()

    def __str__(self):
        return f"Ocular Exam for {self.visit}"


class FormQuestion(models.Model):
    SECTION_CHOICES = (
        ('A', 'Demographics'),
        ('B', 'Lifestyle'),
        ('C', 'Environment'),
        ('D', 'History'),
        ('E', 'Awareness'),
        ('F', 'Ocular'),
    )
    INPUT_TYPE_CHOICES = (
        ('text', 'Text'),
        ('number', 'Number'),
        ('textarea', 'Textarea'),
        ('boolean', 'Boolean'),
    )

    section = models.CharField(max_length=1, choices=SECTION_CHOICES, db_index=True)
    label = models.CharField(max_length=255)
    input_type = models.CharField(max_length=20, choices=INPUT_TYPE_CHOICES)
    order = models.PositiveSmallIntegerField(default=0)
    is_active = models.BooleanField(default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['section', 'order', 'id']
        indexes = [
            models.Index(fields=['section', 'order']),
            models.Index(fields=['is_active']),
        ]

    def __str__(self):
        return f"Section {self.section}: {self.label}"


# ============================================================================
# CACHE INVALIDATION SIGNALS
# ============================================================================

@receiver(post_save, sender=Student)
def invalidate_face_encoding_cache(sender, instance, created, **kwargs):
    """Invalidate face encoding cache when a student is saved.
    
    Ensures that identify_face and detect_multiple_faces endpoints use fresh data
    after any student record (especially face_encoding) is updated.
    """
    if instance.face_encoding:
        cache.delete('face_encodings_dict')
        import logging
        logger = logging.getLogger('face_recognition')
        logger.debug(f"Cache invalidated for student {instance.student_id}")


@receiver(post_delete, sender=Student)
def invalidate_face_encoding_cache_on_delete(sender, instance, **kwargs):
    """Invalidate face encoding cache when a student is deleted."""
    cache.delete('face_encodings_dict')
    import logging
    logger = logging.getLogger('face_recognition')
    logger.debug(f"Cache invalidated after deleting student {instance.student_id}")
