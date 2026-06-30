"""
Tests for Student model and clinic app functionality.

Tests cover:
- Student model CRUD operations
- Student model methods
- Cache invalidation signals
- Student status transitions
- Model constraints and validations
"""

import pytest
from django.test import TestCase
from django.core.cache import cache
from django.db import IntegrityError

from backend.clinic.models import Student


# ============================================================================
# STUDENT MODEL TESTS
# ============================================================================

@pytest.mark.unit
class TestStudentModel:
    """Test suite for Student model."""

    @pytest.mark.django_db
    def test_create_student_success(self):
        """Test successful student creation."""
        student = Student.objects.create(
            student_id='STU001',
            name='John Doe',
            school_name='Test School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=2,
            birth_order=1,
            siblings_myopia='no',
            status='active'
        )

        assert student.student_id == 'STU001'
        assert student.name == 'John Doe'
        assert student.status == 'active'
        assert student.age == 12

    @pytest.mark.django_db
    def test_student_unique_student_id(self):
        """Test that student_id is unique."""
        Student.objects.create(
            student_id='STU001',
            name='John',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no'
        )

        # Attempt to create another student with same ID
        with pytest.raises(IntegrityError):
            Student.objects.create(
                student_id='STU001',
                name='Jane',
                school_name='School',
                age=13,
                gender='F',
                height=155,
                weight=48,
                parental_myopia='no',
                num_siblings=0,
                birth_order=1,
                siblings_myopia='no'
            )

    @pytest.mark.django_db
    def test_student_status_choices(self):
        """Test valid status choices."""
        valid_statuses = ['active', 'inactive', 'locked', 'flagged']

        for status_choice in valid_statuses:
            student = Student.objects.create(
                student_id=f'STU_{status_choice}',
                name='Test',
                school_name='School',
                age=12,
                gender='M',
                height=150,
                weight=45,
                parental_myopia='no',
                num_siblings=0,
                birth_order=1,
                siblings_myopia='no',
                status=status_choice
            )
            assert student.status == status_choice

    @pytest.mark.django_db
    def test_student_gender_choices(self):
        """Test valid gender choices."""
        valid_genders = ['M', 'F']

        for gender in valid_genders:
            student = Student.objects.create(
                student_id=f'STU_GENDER_{gender}',
                name='Test',
                school_name='School',
                age=12,
                gender=gender,
                height=150,
                weight=45,
                parental_myopia='no',
                num_siblings=0,
                birth_order=1,
                siblings_myopia='no'
            )
            assert student.gender == gender

    @pytest.mark.django_db
    def test_student_parental_myopia_choices(self):
        """Test valid parental_myopia choices."""
        valid_choices = ['yes', 'no', 'unknown']

        for choice in valid_choices:
            student = Student.objects.create(
                student_id=f'STU_MYOPIA_{choice}',
                name='Test',
                school_name='School',
                age=12,
                gender='M',
                height=150,
                weight=45,
                parental_myopia=choice,
                num_siblings=0,
                birth_order=1,
                siblings_myopia='no'
            )
            assert student.parental_myopia == choice

    @pytest.mark.django_db
    def test_student_string_representation(self):
        """Test student __str__ method."""
        student = Student.objects.create(
            student_id='STU001',
            name='John Doe',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no'
        )

        assert str(student) == 'John Doe'

    @pytest.mark.django_db
    def test_student_with_face_encoding(self):
        """Test student with face encoding."""
        face_encoding = [0.1 * i for i in range(128)]

        student = Student.objects.create(
            student_id='STU_FACE_001',
            name='Face Test',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no',
            face_encoding=face_encoding
        )

        assert student.face_encoding is not None
        assert len(student.face_encoding) == 128

    @pytest.mark.django_db
    def test_student_cache_invalidation_on_save(self):
        """Test that cache is invalidated when student is saved."""
        # Set cache
        test_data = {'test': 'data'}
        cache.set('face_encodings_dict', test_data, 3600)

        # Create student with face encoding
        face_encoding = [0.1 * i for i in range(128)]
        student = Student.objects.create(
            student_id='STU_CACHE_001',
            name='Cache Test',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no',
            face_encoding=face_encoding
        )

        # Cache should be invalidated
        cached_data = cache.get('face_encodings_dict')
        assert cached_data is None

    @pytest.mark.django_db
    def test_student_queryset_filter_by_status(self):
        """Test filtering students by status."""
        # Create students with different statuses
        for i, status in enumerate(['active', 'active', 'inactive', 'locked']):
            Student.objects.create(
                student_id=f'STU_STATUS_{i}',
                name=f'Student {i}',
                school_name='School',
                age=12,
                gender='M',
                height=150,
                weight=45,
                parental_myopia='no',
                num_siblings=0,
                birth_order=1,
                siblings_myopia='no',
                status=status
            )

        # Filter by active status
        active_students = Student.objects.filter(status='active')
        assert active_students.count() == 2

        # Filter by inactive status
        inactive_students = Student.objects.filter(status='inactive')
        assert inactive_students.count() == 1

    @pytest.mark.django_db
    def test_student_queryset_filter_by_face_encoding(self):
        """Test filtering students with face encodings."""
        # Create students with and without encodings
        encoding = [0.1 * i for i in range(128)]

        Student.objects.create(
            student_id='STU_WITH_FACE',
            name='With Face',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no',
            face_encoding=encoding
        )

        Student.objects.create(
            student_id='STU_NO_FACE',
            name='No Face',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no'
        )

        # Filter with face encodings
        with_faces = Student.objects.filter(face_encoding__isnull=False)
        assert with_faces.count() == 1

        # Filter without face encodings
        without_faces = Student.objects.filter(face_encoding__isnull=True)
        assert without_faces.count() == 1

    @pytest.mark.django_db
    def test_student_update(self):
        """Test updating student record."""
        student = Student.objects.create(
            student_id='STU_UPDATE',
            name='Original Name',
            school_name='Original School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no',
            status='active'
        )

        # Update student
        student.name = 'Updated Name'
        student.status = 'inactive'
        student.save()

        # Verify update
        updated_student = Student.objects.get(student_id='STU_UPDATE')
        assert updated_student.name == 'Updated Name'
        assert updated_student.status == 'inactive'

    @pytest.mark.django_db
    def test_student_deletion(self):
        """Test deleting a student."""
        student = Student.objects.create(
            student_id='STU_DELETE',
            name='To Delete',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no'
        )

        student_id = student.student_id
        student.delete()

        # Verify deletion
        assert not Student.objects.filter(student_id=student_id).exists()

    @pytest.mark.django_db
    def test_student_created_at_field(self):
        """Test that created_at is auto-set."""
        student = Student.objects.create(
            student_id='STU_CREATED_AT',
            name='Test',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no'
        )

        assert student.created_at is not None

    @pytest.mark.django_db
    def test_student_updated_at_field(self):
        """Test that updated_at is auto-updated."""
        student = Student.objects.create(
            student_id='STU_UPDATED_AT',
            name='Test',
            school_name='School',
            age=12,
            gender='M',
            height=150,
            weight=45,
            parental_myopia='no',
            num_siblings=0,
            birth_order=1,
            siblings_myopia='no'
        )

        original_updated_at = student.updated_at

        # Update student
        student.name = 'Updated'
        student.save()

        # Verify updated_at changed
        assert student.updated_at >= original_updated_at
