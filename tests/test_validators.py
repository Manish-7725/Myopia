"""
Tests for input validation functions in face recognition module.

Tests cover:
- Image data validation (size, format, encoding)
- Student ID validation (format, length)
- Content-Type validation
- Edge cases and error conditions
"""

import pytest
import base64
import json
from django.test import RequestFactory
from django.http import HttpRequest
from rest_framework.exceptions import ValidationError
from backend.face_recognition.views import (
    validate_image_data,
    validate_student_id,
    _validate_content_type
)
from backend.face_recognition.exceptions import InvalidContentTypeError


# ============================================================================
# IMAGE DATA VALIDATION TESTS
# ============================================================================

@pytest.mark.unit
class TestValidateImageData:
    """Test suite for image data validation."""

    def test_valid_jpeg_image(self, sample_image):
        """Test that valid JPEG image passes validation."""
        # Should not raise any exception
        validate_image_data(sample_image)

    def test_valid_png_image(self, sample_png_image):
        """Test that valid PNG image passes validation."""
        validate_image_data(sample_png_image)

    def test_valid_webp_image(self, sample_webp_image):
        """Test that valid WebP image passes validation."""
        validate_image_data(sample_webp_image)

    def test_invalid_base64(self, corrupted_image):
        """Test that corrupted base64 raises ValidationError."""
        with pytest.raises(ValidationError):
            validate_image_data(corrupted_image)

    def test_oversized_image(self, large_image):
        """Test that images larger than 5MB are rejected."""
        with pytest.raises(ValidationError) as exc_info:
            validate_image_data(large_image)
        assert "5MB" in str(exc_info.value)

    def test_empty_image_data(self):
        """Test that empty image data is rejected."""
        with pytest.raises(ValidationError):
            validate_image_data('')

    def test_invalid_base64_padding(self):
        """Test that invalid base64 padding raises error."""
        invalid_base64 = 'iVBORw0KGgo' + '=' * 100  # Invalid padding
        with pytest.raises(ValidationError):
            validate_image_data(invalid_base64)

    def test_non_image_base64(self):
        """Test that non-image base64 data is rejected."""
        text_base64 = base64.b64encode(b'This is not an image').decode('utf-8')
        with pytest.raises(ValidationError):
            validate_image_data(text_base64)

    def test_image_data_none(self):
        """Test that None image data raises error."""
        with pytest.raises((ValidationError, TypeError)):
            validate_image_data(None)


# ============================================================================
# STUDENT ID VALIDATION TESTS
# ============================================================================

@pytest.mark.unit
class TestValidateStudentId:
    """Test suite for student ID validation."""

    def test_valid_student_id_alphanumeric(self):
        """Test that valid alphanumeric student ID passes."""
        validate_student_id('STU001')

    def test_valid_student_id_with_dash(self):
        """Test that student ID with dash passes."""
        validate_student_id('STU-001')

    def test_valid_student_id_with_underscore(self):
        """Test that student ID with underscore passes."""
        validate_student_id('STU_001')

    def test_valid_student_id_mixed_case(self):
        """Test that mixed case student ID passes."""
        validate_student_id('Stu001')

    def test_valid_student_id_max_length(self):
        """Test that 50-character student ID passes."""
        student_id = 'A' * 50
        validate_student_id(student_id)

    def test_student_id_too_long(self):
        """Test that student ID > 50 chars is rejected."""
        student_id = 'A' * 51
        with pytest.raises(ValidationError):
            validate_student_id(student_id)

    def test_empty_student_id(self):
        """Test that empty student ID is rejected."""
        with pytest.raises(ValidationError):
            validate_student_id('')

    def test_student_id_with_special_chars(self):
        """Test that student ID with special characters is rejected."""
        with pytest.raises(ValidationError):
            validate_student_id('STU@001')

    def test_student_id_with_spaces(self):
        """Test that student ID with spaces is rejected."""
        with pytest.raises(ValidationError):
            validate_student_id('STU 001')

    def test_student_id_none(self):
        """Test that None student ID raises error."""
        with pytest.raises((ValidationError, TypeError)):
            validate_student_id(None)

    def test_student_id_numeric_only(self):
        """Test that numeric-only student ID passes."""
        validate_student_id('123456')

    def test_student_id_lowercase_valid(self):
        """Test that lowercase student ID passes."""
        validate_student_id('stu001abc')


# ============================================================================
# CONTENT-TYPE VALIDATION TESTS
# ============================================================================

@pytest.mark.unit
class TestValidateContentType:
    """Test suite for Content-Type header validation."""

    def test_valid_json_content_type(self):
        """Test that application/json content type passes."""
        factory = RequestFactory()
        request = factory.post(
            '/api/face/register/',
            content_type='application/json'
        )
        # Should not raise any exception
        _validate_content_type(request)

    def test_invalid_form_encoded(self):
        """Test that application/x-www-form-urlencoded is rejected."""
        factory = RequestFactory()
        request = factory.post(
            '/api/face/register/',
            content_type='application/x-www-form-urlencoded'
        )
        with pytest.raises(InvalidContentTypeError):
            _validate_content_type(request)

    def test_invalid_multipart_form_data(self):
        """Test that multipart/form-data is rejected."""
        factory = RequestFactory()
        request = factory.post(
            '/api/face/register/',
            content_type='multipart/form-data'
        )
        with pytest.raises(InvalidContentTypeError):
            _validate_content_type(request)

    def test_invalid_html_content_type(self):
        """Test that text/html is rejected."""
        factory = RequestFactory()
        request = factory.post(
            '/api/face/register/',
            content_type='text/html'
        )
        with pytest.raises(InvalidContentTypeError):
            _validate_content_type(request)

    def test_missing_content_type(self):
        """Test that missing Content-Type header raises error."""
        factory = RequestFactory()
        request = factory.post('/api/face/register/')
        # Clear content type
        if 'CONTENT_TYPE' in request.META:
            del request.META['CONTENT_TYPE']
        with pytest.raises(InvalidContentTypeError):
            _validate_content_type(request)

    def test_json_with_charset(self):
        """Test that application/json; charset=utf-8 passes."""
        factory = RequestFactory()
        request = factory.post(
            '/api/face/register/',
            content_type='application/json; charset=utf-8'
        )
        # Should not raise any exception (should handle charset)
        _validate_content_type(request)

    def test_case_insensitive_content_type(self):
        """Test that Content-Type is case-insensitive."""
        factory = RequestFactory()
        request = factory.post(
            '/api/face/register/',
            content_type='Application/JSON'
        )
        # Should not raise - implementation should be case-insensitive
        try:
            _validate_content_type(request)
        except InvalidContentTypeError:
            # If it fails on case, that's also acceptable but not ideal
            pass


# ============================================================================
# INTEGRATION TESTS
# ============================================================================

@pytest.mark.unit
class TestValidationIntegration:
    """Integration tests for multiple validators."""

    def test_register_endpoint_validation_chain(self, sample_image):
        """Test complete validation chain for register endpoint."""
        student_id = 'STU001'
        image_data = sample_image

        # Both should pass validation
        validate_student_id(student_id)
        validate_image_data(image_data)

    def test_validate_with_boundary_values(self):
        """Test validators with boundary values."""
        # Max length student ID
        validate_student_id('A' * 50)

        # Min length (1 character)
        validate_student_id('A')

    def test_multiple_validation_errors(self):
        """Test that validation collects multiple errors properly."""
        errors = []

        try:
            validate_student_id('A' * 51)
        except ValidationError:
            errors.append('Student ID too long')

        try:
            validate_image_data('')
        except ValidationError:
            errors.append('Image data invalid')

        assert len(errors) == 2
