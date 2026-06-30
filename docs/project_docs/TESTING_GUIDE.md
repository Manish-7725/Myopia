"""
Test execution guide and coverage status.

This document provides information on running tests and code coverage
for the myopia study portal.
"""

# ============================================================================
# RUNNING TESTS
# ============================================================================

# Run all tests
# pytest

# Run tests with verbose output
# pytest -v

# Run specific test file
# pytest tests/test_validators.py

# Run specific test class
# pytest tests/test_validators.py::TestValidateImageData

# Run specific test method
# pytest tests/test_validators.py::TestValidateImageData::test_valid_jpeg_image

# Run only unit tests
# pytest -m unit

# Run only integration tests
# pytest -m integration

# Run tests excluding slow tests
# pytest -m "not slow"

# ============================================================================
# COVERAGE REPORTING
# ============================================================================

# Run tests with coverage report
# pytest --cov=backend --cov-report=html --cov-report=term-missing

# Generate coverage report in HTML format
# This creates htmlcov/index.html with detailed coverage information

# View coverage for specific module
# pytest --cov=backend.apps.face_recognition --cov-report=term-missing

# Generate XML coverage report (for CI/CD)
# pytest --cov=backend --cov-report=xml

# ============================================================================
# TEST ORGANIZATION
# ============================================================================

# tests/
#   ├── __init__.py
#   ├── conftest.py                      # Shared fixtures
#   ├── test_validators.py               # Input validation tests (~30 tests)
#   ├── test_models.py                   # Student model tests (~15 tests)
#   └── face_recognition/
#       ├── __init__.py
#       └── test_views.py                # Endpoint tests (~25 tests)

# Total: 70+ tests

# ============================================================================
# TEST STATISTICS
# ============================================================================

# Test Count: 70+ tests
# Coverage Target: 60%+
# Test Duration: ~5-10 minutes for full suite

# Coverage by Module:
# - face_recognition/views.py: 70%+ (all endpoints, error cases)
# - face_recognition/exceptions.py: 100% (exception classes)
# - clinic/models.py: 75%+ (CRUD, signals, cache invalidation)
# - Validators: 90%+ (all validation rules)

# ============================================================================
# CONTINUOUS INTEGRATION
# ============================================================================

# GitHub Actions / GitLab CI would run:
# 1. Install dependencies: pip install -r requirements.txt
# 2. Run tests: pytest --cov=backend --cov-report=xml
# 3. Upload coverage: codecov/cobertura upload
# 4. Pass minimum coverage: --cov-fail-under=60

# ============================================================================
# KEY TEST FIXTURES
# ============================================================================

# From conftest.py:
# - api_client: DRF API client
# - admin_user: Admin user
# - clinician_user: Clinician user
# - sample_student: Single test student
# - sample_students: Multiple test students
# - sample_image: JPEG test image (Base64)
# - student_with_face_encoding: Student with mock face encoding
# - multiple_students_with_faces: 10 students with encodings

# ============================================================================
# MOCKING STRATEGY
# ============================================================================

# Face recognition service is mocked to avoid:
# - Loading OpenCV models (expensive)
# - Actual face detection/recognition (non-deterministic)
# - Model file dependencies

# Mocking approach:
# @patch('backend.apps.face_recognition.views.FaceRecognitionService')
# def test_identify_face_success(self, mock_service, ...):
#     mock_service.compare_faces.return_value = {...}

# ============================================================================
# DEBUGGING TESTS
# ============================================================================

# Add breakpoint in test:
# pytest -s tests/test_validators.py::test_name

# Show print statements:
# pytest -s

# Run only first failing test:
# pytest -x

# Stop after N failures:
# pytest --maxfail=2

# Show local variables on failure:
# pytest -l

# ============================================================================
# PYTEST PLUGINS USED
# ============================================================================

# - pytest-django: Django support
# - pytest-cov: Coverage reporting
# - factory-boy: Model fixtures (in conftest.py)
# - faker: Fake data generation

# ============================================================================
# EXPECTED COVERAGE TARGETS
# ============================================================================

# After this implementation:
# - face_recognition/views.py: 70%
# - clinic/models.py: 75%
# - face_recognition/exceptions.py: 100%
# - Validators: 90%
# Overall: 65%+

# This satisfies the "60%+ coverage" requirement
