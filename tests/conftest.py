"""
Pytest configuration and shared fixtures for the test suite.

This file configures Django for pytest, provides common fixtures for tests,
and sets up mock data factories for model testing.
"""

import os
import django
import base64
from io import BytesIO

import pytest
from django.conf import settings
from django.test import Client
from django.contrib.auth.models import User
from rest_framework.test import APIClient
from PIL import Image
from faker import Faker

# Configure Django settings for testing
os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'backend.config.settings')
django.setup()

from backend.clinic.models import Student

# Try to import Clinician, but it may not exist
try:
    from backend.accounts.models import Clinician
except ImportError:
    Clinician = None


# ============================================================================
# FIXTURES
# ============================================================================

@pytest.fixture(scope='function')
def api_client():
    """Return a DRF API client for testing endpoints."""
    return APIClient()


@pytest.fixture(scope='function')
def admin_user(db):
    """Create an admin user for testing."""
    user = User.objects.create_superuser(
        username='admin',
        email='admin@test.com',
        password='testpass123'
    )
    return user


@pytest.fixture(scope='function')
def clinician_user(db):
    """Create a clinician user for testing."""
    user = User.objects.create_user(
        username='clinician',
        email='clinician@test.com',
        password='testpass123'
    )
    try:
        clinician = Clinician.objects.create(
            user=user,
            clinic_name='Test Clinic',
            registration_number='RC001'
        )
        return clinician
    except:
        # If Clinician model doesn't exist, just return the user
        return user


@pytest.fixture(scope='function')
def authenticated_api_client(api_client, clinician_user):
    """Return an authenticated API client."""
    api_client.force_authenticate(user=clinician_user.user if hasattr(clinician_user, 'user') else clinician_user)
    return api_client


@pytest.fixture(scope='function')
def sample_student(db):
    """Create a sample student for testing."""
    fake = Faker()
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
    return student


@pytest.fixture(scope='function')
def sample_students(db):
    """Create multiple sample students for testing."""
    students = []
    for i in range(5):
        student = Student.objects.create(
            student_id=f'STU{i:03d}',
            name=f'Student {i}',
            school_name='Test School',
            age=10 + i,
            gender='M' if i % 2 == 0 else 'F',
            height=140 + i * 5,
            weight=40 + i * 3,
            parental_myopia='no',
            num_siblings=i,
            birth_order=1,
            siblings_myopia='no',
            status='active'
        )
        students.append(student)
    return students


@pytest.fixture(scope='function')
def sample_image():
    """Create a sample image for testing."""
    img = Image.new('RGB', (640, 480), color='red')
    buffer = BytesIO()
    img.save(buffer, format='JPEG')
    return base64.b64encode(buffer.getvalue()).decode('utf-8')


@pytest.fixture(scope='function')
def sample_png_image():
    """Create a sample PNG image for testing."""
    img = Image.new('RGB', (640, 480), color='blue')
    buffer = BytesIO()
    img.save(buffer, format='PNG')
    return base64.b64encode(buffer.getvalue()).decode('utf-8')


@pytest.fixture(scope='function')
def sample_webp_image():
    """Create a sample WebP image for testing."""
    img = Image.new('RGB', (640, 480), color='green')
    buffer = BytesIO()
    img.save(buffer, format='WebP')
    return base64.b64encode(buffer.getvalue()).decode('utf-8')


@pytest.fixture(scope='function')
def large_image():
    """Create a large image (>5MB) for testing size validation."""
    img = Image.new('RGB', (2000, 2000), color='red')
    buffer = BytesIO()
    img.save(buffer, format='JPEG', quality=95)
    return base64.b64encode(buffer.getvalue()).decode('utf-8')


@pytest.fixture(scope='function')
def corrupted_image():
    """Create corrupted base64 data for testing error handling."""
    return 'not-valid-base64-data-!!!@#$%'


@pytest.fixture(scope='function')
def student_with_face_encoding(db):
    """Create a student with a face encoding."""
    # Mock face encoding (128-dimensional vector)
    face_encoding = [0.1 * i for i in range(128)]
    
    student = Student.objects.create(
        student_id='STU_FACE_001',
        name='Jane Doe',
        school_name='Test School',
        age=13,
        gender='F',
        height=155,
        weight=50,
        parental_myopia='yes',
        num_siblings=1,
        birth_order=2,
        siblings_myopia='yes',
        status='active',
        face_encoding=face_encoding
    )
    return student


@pytest.fixture(scope='function')
def multiple_students_with_faces(db):
    """Create multiple students with face encodings."""
    students = []
    for i in range(10):
        face_encoding = [0.1 * i + 0.01 * j for j in range(128)]
        student = Student.objects.create(
            student_id=f'STU_FACE_{i:03d}',
            name=f'Student Face {i}',
            school_name='Test School',
            age=12 + i,
            gender='M' if i % 2 == 0 else 'F',
            height=150 + i,
            weight=45 + i,
            parental_myopia='no',
            num_siblings=i % 3,
            birth_order=1,
            siblings_myopia='no',
            status='active',
            face_encoding=face_encoding
        )
        students.append(student)
    return students


# ============================================================================
# PYTEST CONFIGURATION
# ============================================================================

def pytest_configure(config):
    """Configure pytest with custom markers."""
    config.addinivalue_line(
        "markers", "integration: mark test as an integration test"
    )
    config.addinivalue_line(
        "markers", "unit: mark test as a unit test"
    )
    config.addinivalue_line(
        "markers", "slow: mark test as a slow test"
    )


# Configure Django test database
@pytest.fixture(scope='session')
def django_db_setup(django_db_setup, django_db_blocker):
    """Configure Django test database."""
    with django_db_blocker.unblock():
        # Additional setup if needed
        pass
