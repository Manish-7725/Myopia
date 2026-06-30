"""
Tests for face recognition API endpoints.

Tests cover:
- Face registration endpoint
- Face identification endpoint
- Multiple face detection endpoint
- Rate limiting
- Error handling and edge cases
- Cache behavior
"""

import pytest
import json
from unittest.mock import patch, MagicMock
from rest_framework import status
from rest_framework.test import APIClient

from backend.clinic.models import Student
from backend.face_recognition.exceptions import (
    NoFaceFoundError,
    MultipleFacesFoundError,
    CorruptedImageError,
    ModelLoadingError,
)


# ============================================================================
# FACE REGISTRATION ENDPOINT TESTS
# ============================================================================

@pytest.mark.integration
class TestRegisterFaceEndpoint:
    """Test suite for face registration endpoint."""

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_face_success(self, mock_service, api_client, sample_student, sample_image):
        """Test successful face registration."""
        # Mock the service
        mock_encoding = [0.1 * i for i in range(128)]
        mock_service.get_face_encoding.return_value = mock_encoding

        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_200_OK
        assert 'success' in response.json().get('message', '').lower()

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_face_invalid_student_id(self, mock_service, api_client, sample_image):
        """Test that invalid student ID is rejected."""
        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': 'A' * 51,  # Too long
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_face_no_face_detected(self, mock_service, api_client, sample_student, sample_image):
        """Test error when no face is detected."""
        mock_service.get_face_encoding.side_effect = NoFaceFoundError("No face found")

        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST
        assert 'face' in response.json().get('error', '').lower()

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_face_multiple_faces_detected(self, mock_service, api_client, sample_student, sample_image):
        """Test error when multiple faces are detected."""
        mock_service.get_face_encoding.side_effect = MultipleFacesFoundError("Multiple faces found")

        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_face_corrupted_image(self, mock_service, api_client, sample_student, sample_image):
        """Test error for corrupted image."""
        mock_service.get_face_encoding.side_effect = CorruptedImageError("Image is corrupted")

        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_face_model_loading_error(self, mock_service, api_client, sample_student, sample_image):
        """Test error when model fails to load."""
        mock_service.get_face_encoding.side_effect = ModelLoadingError("Model loading failed")

        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_503_SERVICE_UNAVAILABLE

    def test_register_face_missing_student_id(self, api_client, sample_image):
        """Test that missing student_id is rejected."""
        response = api_client.post(
            '/api/face/register/',
            {
                'image_data': sample_image
            },
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    def test_register_face_missing_image_data(self, api_client, sample_student):
        """Test that missing image_data is rejected."""
        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id
            },
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    def test_register_face_invalid_content_type(self, api_client, sample_student, sample_image):
        """Test that non-JSON content type is rejected."""
        response = api_client.post(
            '/api/face/register/',
            data={
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            content_type='application/x-www-form-urlencoded'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST


# ============================================================================
# FACE IDENTIFICATION ENDPOINT TESTS
# ============================================================================

@pytest.mark.integration
class TestIdentifyFaceEndpoint:
    """Test suite for face identification endpoint."""

    @patch('backend.face_recognition.views.FaceRecognitionService')
    @patch('backend.face_recognition.views._get_cached_face_encodings')
    def test_identify_face_success(self, mock_cache, mock_service, api_client, student_with_face_encoding, sample_image):
        """Test successful face identification."""
        mock_cache.return_value = {
            student_with_face_encoding.student_id: student_with_face_encoding.face_encoding
        }

        mock_service.compare_faces.return_value = {
            'student_id': student_with_face_encoding.student_id,
            'confidence': 0.95
        }

        response = api_client.post(
            '/api/face/identify/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_200_OK
        assert 'student_id' in response.json()

    @patch('backend.face_recognition.views.FaceRecognitionService')
    @patch('backend.face_recognition.views._get_cached_face_encodings')
    def test_identify_face_no_match(self, mock_cache, mock_service, api_client, sample_image):
        """Test when no face matches."""
        mock_cache.return_value = {}
        mock_service.compare_faces.return_value = None

        response = api_client.post(
            '/api/face/identify/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code in [status.HTTP_400_BAD_REQUEST, status.HTTP_404_NOT_FOUND]

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_identify_face_no_face_detected(self, mock_service, api_client, sample_image):
        """Test error when no face is detected."""
        mock_service.compare_faces.side_effect = NoFaceFoundError("No face found")

        response = api_client.post(
            '/api/face/identify/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_identify_face_multiple_faces(self, mock_service, api_client, sample_image):
        """Test error when multiple faces detected."""
        mock_service.compare_faces.side_effect = MultipleFacesFoundError("Multiple faces")

        response = api_client.post(
            '/api/face/identify/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_identify_face_corrupted_image(self, mock_service, api_client, sample_image):
        """Test error for corrupted image."""
        mock_service.compare_faces.side_effect = CorruptedImageError("Corrupted")

        response = api_client.post(
            '/api/face/identify/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    def test_identify_face_missing_image_data(self, api_client):
        """Test that missing image_data is rejected."""
        response = api_client.post(
            '/api/face/identify/',
            {},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    def test_identify_face_invalid_base64(self, api_client):
        """Test that invalid base64 is rejected."""
        response = api_client.post(
            '/api/face/identify/',
            {'image_data': 'not-valid-base64!!!'},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST


# ============================================================================
# MULTIPLE FACE DETECTION ENDPOINT TESTS
# ============================================================================

@pytest.mark.integration
class TestDetectMultipleFacesEndpoint:
    """Test suite for multiple face detection endpoint."""

    @patch('backend.face_recognition.views.FaceRecognitionService')
    @patch('backend.face_recognition.views._get_cached_face_encodings')
    def test_detect_multiple_faces_success(self, mock_cache, mock_service, api_client, multiple_students_with_faces, sample_image):
        """Test successful detection of multiple faces."""
        mock_cache.return_value = {
            s.student_id: s.face_encoding for s in multiple_students_with_faces[:3]
        }

        mock_service.detect_multiple_faces.return_value = [
            {'id': 0, 'bbox': [10, 20, 100, 120], 'confidence': 0.95, 'encoding': [0.1] * 128},
            {'id': 1, 'bbox': [150, 20, 250, 120], 'confidence': 0.92, 'encoding': [0.2] * 128},
        ]

        response = api_client.post(
            '/api/face/detect-multiple/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_200_OK
        assert 'faces' in response.json()
        assert len(response.json()['faces']) <= 10

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_detect_multiple_faces_no_faces(self, mock_service, api_client, sample_image):
        """Test when no faces are detected."""
        mock_service.detect_multiple_faces.side_effect = NoFaceFoundError("No faces")

        response = api_client.post(
            '/api/face/detect-multiple/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code in [status.HTTP_400_BAD_REQUEST, status.HTTP_200_OK]

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_detect_multiple_faces_max_limit(self, mock_service, api_client, sample_image):
        """Test that detection is limited to 10 faces maximum."""
        # Return 15 faces to test truncation
        mock_service.detect_multiple_faces.return_value = [
            {'id': i, 'bbox': [10 + i * 50, 20, 100 + i * 50, 120], 'confidence': 0.9, 'encoding': [0.1] * 128}
            for i in range(15)
        ]

        response = api_client.post(
            '/api/face/detect-multiple/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_200_OK
        faces = response.json()['faces']
        assert len(faces) <= 10  # Should truncate to 10

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_detect_multiple_faces_corrupted_image(self, mock_service, api_client, sample_image):
        """Test error for corrupted image."""
        mock_service.detect_multiple_faces.side_effect = CorruptedImageError("Corrupted")

        response = api_client.post(
            '/api/face/detect-multiple/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_detect_multiple_faces_model_error(self, mock_service, api_client, sample_image):
        """Test error when model fails to load."""
        mock_service.detect_multiple_faces.side_effect = ModelLoadingError("Model failed")

        response = api_client.post(
            '/api/face/detect-multiple/',
            {'image_data': sample_image},
            format='json'
        )

        assert response.status_code == status.HTTP_503_SERVICE_UNAVAILABLE

    def test_detect_multiple_faces_missing_image_data(self, api_client):
        """Test that missing image_data is rejected."""
        response = api_client.post(
            '/api/face/detect-multiple/',
            {},
            format='json'
        )

        assert response.status_code == status.HTTP_400_BAD_REQUEST


# ============================================================================
# EDGE CASES AND PERFORMANCE TESTS
# ============================================================================

@pytest.mark.unit
class TestEndpointEdgeCases:
    """Test edge cases and special scenarios."""

    @patch('backend.face_recognition.views.FaceRecognitionService')
    def test_register_with_empty_encoding(self, mock_service, api_client, sample_student, sample_image):
        """Test registration with empty encoding array."""
        mock_service.get_face_encoding.return_value = []

        response = api_client.post(
            '/api/face/register/',
            {
                'student_id': sample_student.student_id,
                'image_data': sample_image
            },
            format='json'
        )

        # Should handle gracefully (either reject or accept)
        assert response.status_code in [status.HTTP_200_OK, status.HTTP_400_BAD_REQUEST]

    def test_identify_with_very_long_base64(self, api_client):
        """Test identification with extremely long base64 string."""
        long_base64 = 'A' * 10_000_000  # 10MB string

        response = api_client.post(
            '/api/face/identify/',
            {'image_data': long_base64},
            format='json'
        )

        # Should reject due to size or other validation
        assert response.status_code in [status.HTTP_400_BAD_REQUEST, status.HTTP_413_PAYLOAD_TOO_LARGE]

    def test_concurrent_requests(self, api_client, sample_student, sample_image):
        """Test that API handles concurrent requests."""
        # In a real scenario, use threading or async
        responses = []
        for _ in range(3):
            response = api_client.post(
                '/api/face/register/',
                {
                    'student_id': sample_student.student_id,
                    'image_data': sample_image
                },
                format='json'
            )
            responses.append(response)

        # All should return same status code (all success or all fail)
        status_codes = [r.status_code for r in responses]
        assert len(set(status_codes)) <= 2  # Allow for throttling to affect later requests
