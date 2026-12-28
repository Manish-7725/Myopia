"""
Unit and Integration Tests for Face Recognition and Biometric Security.
Tests Quality Gates, Anti-Spoofing Detection, and API Endpoints.
"""
import numpy as np
import cv2
from unittest.mock import patch
from django.core.cache import cache
from django.test import TestCase
from django.contrib.auth.models import User
from rest_framework.test import APITestCase
from rest_framework import status

from backend.clinic.models import Student
from backend.accounts.models import Profile
from backend.face_recognition.engine import FaceRecognitionService
from backend.face_recognition.exceptions import (
     CorruptedImageError,
    FaceSpoofDetectedError,
    LowQualityFaceError,
    ModelLoadingError,
    MultipleFacesFoundError,
    NoFaceFoundError,
)


class BiometricQualityAndLivenessTests(TestCase):
    """Unit tests for the biometric image processing pipeline."""

    def setUp(self):
        # Create a standard synthetic RGB image (300x300)
        self.img = np.full((300, 300, 3), 120, dtype=np.uint8)

        # Standard synthetic face_data array:
        # [x, y, w, h, x_re, y_re, x_le, y_le, x_nt, y_nt, x_rc, y_rc, x_lc, y_lc, score]
        self.valid_face_data = np.array([
            50.0, 50.0, 100.0, 100.0,  # x, y, w, h
            80.0, 80.0,                # right eye
            120.0, 80.0,               # left eye
            100.0, 100.0,              # nose (perfectly centered: dist=20 to each eye)
            85.0, 125.0,               # right mouth
            115.0, 125.0,              # left mouth
            0.95                       # confidence
        ], dtype=np.float32)

    def test_face_too_small_raises_quality_error(self):
        """Faces smaller than 80x80px should be rejected."""
        small_face = self.valid_face_data.copy()
        small_face[2] = 50.0  # width = 50px
        small_face[3] = 50.0  # height = 50px

        with self.assertRaises(LowQualityFaceError) as ctx:
            FaceRecognitionService.validate_face_quality(self.img, small_face, min_size=80)
        self.assertIn("resolution is too low", str(ctx.exception))

    def test_blurry_face_raises_quality_error(self):
        """Flat / completely blurred face crops should fail the Laplacian sharpness check."""
        # A solid color image has a Laplacian variance of 0.0 (maximum blur)
        with self.assertRaises(LowQualityFaceError) as ctx:
            FaceRecognitionService.validate_face_quality(
                self.img,
                self.valid_face_data,
                min_size=80,
                blur_threshold=60.0
            )
        self.assertIn("too blurry", str(ctx.exception))

    def test_extreme_head_angle_raises_quality_error(self):
        """Profiles turned sharply away from the camera should be rejected."""
        # Build sharp image so it passes blur check
        sharp_img = np.random.randint(0, 255, (300, 300, 3), dtype=np.uint8)

        # Skew nose so one eye is 2px away and other is 40px away (ratio = 20 > 3.5)
        angle_face = self.valid_face_data.copy()
        angle_face[4] = 98.0   # right eye x
        angle_face[8] = 100.0  # nose x (dist = 2px)
        angle_face[6] = 140.0  # left eye x (dist = 40px)

        with self.assertRaises(LowQualityFaceError) as ctx:
            FaceRecognitionService.validate_face_quality(
                sharp_img,
                angle_face,
                min_size=80,
                blur_threshold=0.0  # bypass blur check to isolate pose check
            )
        self.assertIn("turned at an angle", str(ctx.exception))

    def test_specular_screen_glare_fails_liveness(self):
        """Images with harsh specular glare from phone screens should fail liveness."""
        glare_img = self.img.copy()
        # Paint a bright white saturated glare patch (V=255, S=0) over 30% of face ROI
        glare_img[50:110, 50:110] = (255, 255, 255)

        is_live, message = FaceRecognitionService.check_liveness(
            glare_img,
            self.valid_face_data,
            max_glare_ratio=0.12
        )
        self.assertFalse(is_live)
        self.assertIn("glare", message.lower())

    def test_grayscale_photo_print_fails_liveness(self):
        """Black-and-white or desaturated photocopies should fail chrominance variance."""
        # In a grayscale BGR image, R=G=B, so Cr and Cb variance is near 0
        gray_val = np.random.randint(50, 200, (300, 300), dtype=np.uint8)
        gray_bgr = cv2.cvtColor(gray_val, cv2.COLOR_GRAY2BGR)

        is_live, message = FaceRecognitionService.check_liveness(
            gray_bgr,
            self.valid_face_data,
            min_chroma_var=3.0
        )
        self.assertFalse(is_live)
        self.assertIn("chrominance", message.lower())


class FaceRecognitionAPITests(APITestCase):
    """Integration tests for the Face Recognition REST endpoints."""
    def setUp(self):
        self.user = User.objects.create_user(
            username='doctor_test',
            password='Password123!',
            email='doctor@example.com',
            is_active=True
        )
        self.profile = Profile.objects.create(
            user=self.user,
            email_verified=True
        )
        
        self.client.force_authenticate(user=self.user)

    def test_register_face_requires_authentication(self):
        """Unauthenticated requests must be rejected with 401."""
        self.client.logout()
        response = self.client.post('/api/face/register/', {}, format='json')
        self.assertEqual(response.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_register_face_missing_payload_returns_400(self):
        """Missing student_id or image data should return HTTP 400."""
        response = self.client.post('/api/face/register/', {}, format='json')
        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    def test_register_face_nonexistent_student_returns_404(self):
        """Registering a face for a non-existent student ID should return HTTP 404."""
        payload = {
            'student_id': 'NONEXISTENT-999',
            'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='
        }
        response = self.client.post('/api/face/register/', payload, format='json')
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)

    def test_identify_face_no_registered_faces_returns_404(self):
        """When no students have face encodings registered, identify should return 404."""
        payload = {
            'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='
        }
        response = self.client.post('/api/face/identify/', payload, format='json')
        self.assertEqual(response.status_code, status.HTTP_404_NOT_FOUND)
        self.assertIn("error", response.data)


class _FakeCosineRecognizer:
    """Deterministic cosine recognizer for unit/stress testing without ONNX weights."""

    @staticmethod
    def match(known_feature, target_feature, _metric):
        v1 = known_feature[0]
        v2 = target_feature[0]
        denom = float(np.linalg.norm(v1) * np.linalg.norm(v2))
        if denom == 0.0:
            return 0.0
        return float(np.dot(v1, v2) / denom)


class BiometricStressTests(APITestCase):
    """Tier 5 stress tests for matching thresholds, corrupted encodings, cache sync, and limits."""

    def setUp(self):
        cache.clear()
        self.user = User.objects.create_user(
            username='biometric_doctor',
            password='Password123!',
            email='bio_doctor@example.com',
            is_active=True,
        )
        Profile.objects.create(user=self.user, email_verified=True)
        self.client.force_authenticate(user=self.user)

    def tearDown(self):
        cache.clear()

    def test_identify_rejects_malformed_non_string_and_oversized_inputs(self):
        """Non-string payloads, unsupported MIMEs, and oversized payloads return 400 cleanly."""
        bad_payloads = [
            {'image': 12345},
            {'image': 'data:image/gif;base64,R0lGODlhAQABAAAAACw='},
            {'image': 'not-valid-base64!!!'},
            {'image': 'A' * (5 * 1024 * 1024 + 10)},
        ]
        for payload in bad_payloads:
            response = self.client.post('/api/face/identify/', payload, format='json')
            self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
            self.assertIn('error', response.data)

    def test_compare_faces_skips_corrupted_vectors_and_picks_highest_score(self):
        """Corrupted DB face encodings must not crash identification of valid students."""
        query_vec = [1.0, 0.0, 0.0, 0.0]
        known_encodings = {
            'STU-CORRUPT-EMPTY': [],
            'STU-CORRUPT-SHAPE': [0.5, 0.5],
            'STU-CORRUPT-STR': ['bad', 'vec', 'data', 'x'],
            'STU-WEAK': [0.40, 0.91, 0.0, 0.0],   # cosine ~0.40 >= 0.363
            'STU-BEST': [0.98, 0.19, 0.0, 0.0],   # cosine ~0.98 >= 0.363
        }

        with (
            patch.object(FaceRecognitionService, 'get_face_encoding', return_value=query_vec),
            patch.object(FaceRecognitionService, '_initialize_models'),
            patch.object(FaceRecognitionService, '_recognizer', _FakeCosineRecognizer()),
        ):
            matched_id = FaceRecognitionService.compare_faces(
                known_encodings,
                'data:image/jpeg;base64,/9j/4AAQSkZJRg==',
                tolerance=0.363,
            )
            self.assertEqual(matched_id, 'STU-BEST')

            # Unknown stranger below threshold returns None
            below_threshold = FaceRecognitionService.compare_faces(
                {'STU-STRANGER': [0.10, 0.99, 0.0, 0.0]},
                'data:image/jpeg;base64,/9j/4AAQSkZJRg==',
                tolerance=0.363,
            )
            self.assertIsNone(below_threshold)

    def test_register_face_invalidates_cache_for_immediate_identify(self):
        """Registering a face after cache warm-up invalidates cache and allows immediate match."""
        student = Student.objects.create(
            student_id='STU-BIO-100',
            name='Rohan Das',
            age=10,
            gender='Male',
        )
        # Pre-warm stale cache
        self.client.post(
            '/api/face/identify/',
            {'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='},
            format='json',
        )

        encoding = [1.0, 0.0, 0.0, 0.0]
        with (
            patch.object(FaceRecognitionService, 'get_face_encoding', return_value=encoding),
            patch.object(FaceRecognitionService, '_initialize_models'),
            patch.object(FaceRecognitionService, '_recognizer', _FakeCosineRecognizer()),
        ):
            reg_resp = self.client.post(
                '/api/face/register/',
                {
                    'student_id': student.student_id,
                    'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg==',
                },
                format='json',
            )
            self.assertEqual(reg_resp.status_code, status.HTTP_200_OK)

            id_resp = self.client.post(
                '/api/face/identify/',
                {'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='},
                format='json',
            )
            self.assertEqual(id_resp.status_code, status.HTTP_200_OK)
            self.assertEqual(id_resp.data['student']['student_id'], 'STU-BIO-100')

    def test_identify_maps_domain_exceptions_and_unmatched_face_cleanly(self):
        """Multi-face, no-face, spoof, quality errors map to 400; model load error maps to 503."""
        Student.objects.create(
            student_id='STU-BIO-200',
            name='Ananya Sen',
            age=9,
            gender='Female',
            face_encoding=[1.0, 0.0, 0.0, 0.0],
        )

        cases = [
            (NoFaceFoundError('No face detected in the image.'), status.HTTP_400_BAD_REQUEST),
            (MultipleFacesFoundError('Multiple faces detected.'), status.HTTP_400_BAD_REQUEST),
            (LowQualityFaceError('Face crop is too blurry.'), status.HTTP_400_BAD_REQUEST),
            (FaceSpoofDetectedError('Excessive glare detected.'), status.HTTP_400_BAD_REQUEST),
            (CorruptedImageError('Corrupt jpeg header'), status.HTTP_400_BAD_REQUEST),
            (ModelLoadingError('ONNX missing'), status.HTTP_503_SERVICE_UNAVAILABLE),
        ]

        for exc, expected_code in cases:
            with patch.object(FaceRecognitionService, 'compare_faces', side_effect=exc):
                resp = self.client.post(
                    '/api/face/identify/',
                    {'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='},
                    format='json',
                )
                self.assertEqual(resp.status_code, expected_code)
                self.assertIn('error', resp.data)

    def test_detect_multiple_faces_truncates_crowded_frames_to_max_limit(self):
        """Group frames exceeding 10 faces truncate cleanly and return batch matches."""
        Student.objects.create(
            student_id='STU-CROWD-1',
            name='Crowd Child',
            age=11,
            gender='Male',
            face_encoding=[1.0, 0.0, 0.0, 0.0],
        )
        synthetic_faces = [
            {
                'id': idx,
                'encoding': [1.0, 0.0, 0.0, 0.0] if idx == 0 else [0.0, 1.0, 0.0, 0.0],
                'bbox': {'x': idx * 20, 'y': 10, 'width': 80, 'height': 80},
                'confidence': 0.95,
            }
            for idx in range(15)
        ]

        with (
            patch.object(FaceRecognitionService, 'detect_multiple_faces', return_value=synthetic_faces),
            patch.object(FaceRecognitionService, '_initialize_models'),
            patch.object(FaceRecognitionService, '_recognizer', _FakeCosineRecognizer()),
        ):
            resp = self.client.post(
                '/api/face/detect-multiple/',
                {'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='},
                format='json',
            )
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertEqual(resp.data['total_faces'], 10)
            self.assertEqual(len(resp.data['faces']), 10)
            self.assertEqual(resp.data['faces'][0]['match']['student_id'], 'STU-CROWD-1')
            self.assertIsNone(resp.data['faces'][1]['match'])

    def test_student_delete_invalidates_cached_face_encodings(self):
        """Deleting a Student removes stale face encodings from cache via post_delete signal."""
        student = Student.objects.create(
            student_id='STU-DEL-999',
            name='Delete Target',
            age=10,
            gender='Female',
            face_encoding=[1.0, 0.0, 0.0, 0.0],
        )
        cache.set('face_encodings_dict', {'STU-DEL-999': np.array([1.0, 0.0, 0.0, 0.0])})
        self.assertIn('STU-DEL-999', cache.get('face_encodings_dict'))
        student.delete()
        self.assertIsNone(cache.get('face_encodings_dict'))

    def test_extract_face_feature_runs_under_model_lock(self):
        """ONNX alignCrop/feature hold _model_lock, while vectorized _find_best_match runs lock-free."""
        observed_locks = []

        class _LockAssertingRecognizer:
            def alignCrop(self, img, face):
                observed_locks.append(('alignCrop', FaceRecognitionService._model_lock.locked()))
                return np.zeros((112, 112, 3), dtype=np.uint8)

            def feature(self, aligned):
                observed_locks.append(('feature', FaceRecognitionService._model_lock.locked()))
                return np.array([[0.25, 0.75, 0.0, 0.0]], dtype=np.float32)

            def match(self, vec_a, vec_b, metric):
                raise AssertionError("_find_best_match must use vectorized NumPy outside _recognizer/_model_lock")

        fake_face = np.array([[50, 50, 100, 100, 80, 80, 120, 80, 100, 100, 85, 120, 115, 120, 0.99]], dtype=np.float32)
        dummy_img = np.zeros((200, 200, 3), dtype=np.uint8)

        with (
            patch.object(FaceRecognitionService, '_decode_base64_image', return_value=dummy_img),
            patch.object(FaceRecognitionService, '_detect_faces', return_value=(1, fake_face)),
            patch.object(FaceRecognitionService, 'validate_face_quality'),
            patch.object(FaceRecognitionService, 'check_liveness', return_value=(True, 'ok')),
            patch.object(FaceRecognitionService, '_recognizer', _LockAssertingRecognizer()),
        ):
            vec = FaceRecognitionService.get_face_encoding('dummy', is_base64=True)
            self.assertEqual(len(vec), 4)

            # Prove _find_best_match and match_multiple_faces execute without acquiring _model_lock
            with FaceRecognitionService._model_lock:
                best_id, best_score = FaceRecognitionService._find_best_match(
                    np.array([vec], dtype=np.float32),
                    {'STU-LOCK-1': [0.25, 0.75, 0.0, 0.0]},
                    tolerance=0.363,
                )
                multi_res = FaceRecognitionService.match_multiple_faces(
                    [vec],
                    {'STU-LOCK-1': [0.25, 0.75, 0.0, 0.0]},
                    tolerance=0.363,
                )

            self.assertEqual(best_id, 'STU-LOCK-1')
            self.assertAlmostEqual(best_score, 1.0, places=5)
            self.assertEqual(multi_res[0]['person_id'], 'STU-LOCK-1')
            self.assertAlmostEqual(multi_res[0]['confidence'], 1.0, places=4)

        self.assertEqual(
            observed_locks,
            [('alignCrop', True), ('feature', True)],
        )

    def test_decode_base64_image_applies_exif_transpose(self):
        """Mobile portrait JPEGs with EXIF orientation=6 are rotated upright on decode."""
        import base64
        import io
        from PIL import Image

        # Raw stored pixels are landscape (240w x 120h): left half red, right half blue.
        # EXIF orientation 6 (Rotate 90 CW) should rotate it to portrait (120w x 240h)
        # with the red region at the top and the blue region at the bottom.
        raw_img = Image.new("RGB", (240, 120), color=(255, 0, 0))
        blue_half = Image.new("RGB", (120, 120), color=(0, 0, 255))
        raw_img.paste(blue_half, (120, 0))

        exif = raw_img.getexif()
        exif[274] = 6  # Orientation = Rotate 90 CW

        buf = io.BytesIO()
        raw_img.save(buf, format="JPEG", exif=exif.tobytes(), quality=95)
        data_uri = "data:image/jpeg;base64," + base64.b64encode(buf.getvalue()).decode("ascii")

        decoded_bgr = FaceRecognitionService._decode_base64_image(data_uri)
        self.assertEqual(decoded_bgr.shape[:2], (240, 120))  # (height, width) -> upright portrait

        # OpenCV BGR: top should be predominantly Red (R>200, B<50); bottom predominantly Blue (B>200, R<50)
        top_pixel = decoded_bgr[20, 60]
        bottom_pixel = decoded_bgr[220, 60]
        self.assertGreater(int(top_pixel[2]), 200)
        self.assertLess(int(top_pixel[0]), 50)
        self.assertGreater(int(bottom_pixel[0]), 200)
        self.assertLess(int(bottom_pixel[2]), 50)

    def test_vectorized_matching_handles_nonfinite_zero_and_128d_vectors(self):
        """Vectorized cosine matching skips zero/NaN/Inf vectors and ranks 128-d matches accurately."""
        rng = np.random.default_rng(42)
        target = rng.normal(size=128).astype(np.float32)
        near_match = (target + rng.normal(scale=0.05, size=128).astype(np.float32)).tolist()
        far_match = (-target).tolist()

        known = {
            'STU-ZERO': [0.0] * 128,
            'STU-NAN': [float('nan')] + [0.1] * 127,
            'STU-INF': [float('inf')] + [0.1] * 127,
            'STU-FAR': far_match,
            'STU-NEAR': near_match,
        }

        best_id, best_score = FaceRecognitionService._find_best_match(
            np.array([target], dtype=np.float32),
            known,
            tolerance=0.363,
        )
        self.assertEqual(best_id, 'STU-NEAR')
        expected = float(
            np.dot(target, np.asarray(near_match, dtype=np.float32))
            / (np.linalg.norm(target) * np.linalg.norm(near_match))
        )
        self.assertAlmostEqual(best_score, expected, places=5)

    def test_biometric_throttle_rates_support_school_camps(self):
        """face_register and face_identify throttle rates support school camp throughput."""
        from django.conf import settings

        rates = settings.REST_FRAMEWORK['DEFAULT_THROTTLE_RATES']
        reg_count, reg_period = rates['face_register'].split('/')
        id_count, id_period = rates['face_identify'].split('/')
        self.assertEqual(reg_period, 'hour')
        self.assertEqual(id_period, 'hour')
        self.assertGreaterEqual(int(reg_count), 150)
        self.assertGreaterEqual(int(id_count), 250)
        self.assertEqual(rates['otp'], '5/minute')



class EyeAnalysisAPITests(APITestCase):
    """Unit and API tests for /api/face/analyze-eye/ ephemeral ocular pre-screening."""

    def setUp(self):
        cache.clear()
        self.user = User.objects.create_user(
            username='eye_doctor',
            password='Password123!',
            email='eye_doctor@example.com',
            is_active=True,
        )
        Profile.objects.create(user=self.user, email_verified=True)

        # Build a valid synthetic 300x300 textured RGB JPEG data URI for real decoding
        synthetic = np.full((300, 300, 3), 120, dtype=np.uint8)
        cv2.circle(synthetic, (110, 120), 16, (30, 30, 30), -1)
        cv2.circle(synthetic, (190, 120), 16, (30, 30, 30), -1)
        cv2.circle(synthetic, (110, 120), 5, (210, 210, 210), -1)
        cv2.circle(synthetic, (190, 120), 5, (210, 210, 210), -1)
        ok, encoded = cv2.imencode('.jpg', synthetic)
        self.assertTrue(ok)
        import base64
        self.sample_data_uri = (
            'data:image/jpeg;base64,' + base64.b64encode(encoded.tobytes()).decode('ascii')
        )

    def tearDown(self):
        cache.clear()

    def test_analyze_eye_requires_authentication(self):
        resp = self.client.post(
            '/api/face/analyze-eye/',
            {'image': self.sample_data_uri},
            format='json',
        )
        self.assertEqual(resp.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_analyze_eye_rejects_invalid_and_handles_model_load_error(self):
        self.client.force_authenticate(user=self.user)
        for bad_image in ('', 123, 'data:image/gif;base64,R0lGODlhAQABAAAAACw='):
            resp = self.client.post('/api/face/analyze-eye/', {'image': bad_image}, format='json')
            self.assertEqual(resp.status_code, status.HTTP_400_BAD_REQUEST)

        # Valid base64 string that cannot decode to an image -> CorruptedImageError -> 400
        corrupt_resp = self.client.post(
            '/api/face/analyze-eye/',
            {'image': 'data:image/jpeg;base64,/9j/4AAQSkZJRg=='},
            format='json',
        )
        self.assertEqual(corrupt_resp.status_code, status.HTTP_400_BAD_REQUEST)

        with patch.object(FaceRecognitionService, '_detect_faces', side_effect=ModelLoadingError('Missing ONNX')):
            err_resp = self.client.post(
                '/api/face/analyze-eye/',
                {'image': self.sample_data_uri},
                format='json',
            )
            self.assertEqual(err_resp.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)

    def test_analyze_eye_handles_zero_and_multiple_faces(self):
        self.client.force_authenticate(user=self.user)

        with patch.object(FaceRecognitionService, '_detect_faces', return_value=(1, None)):
            zero_resp = self.client.post(
                '/api/face/analyze-eye/',
                {'image': self.sample_data_uri},
                format='json',
            )
            self.assertEqual(zero_resp.status_code, status.HTTP_200_OK)
            self.assertEqual(zero_resp.data['face_count'], 0)
            self.assertIsNone(zero_resp.data['eye_crops'])
            self.assertIsNone(zero_resp.data['metrics'])

        multi_faces = np.array(
            [
                [40, 40, 120, 120, 80, 90, 120, 90, 100, 110, 85, 130, 115, 130, 0.91],
                [170, 40, 110, 110, 200, 85, 240, 85, 220, 105, 205, 125, 235, 125, 0.89],
            ],
            dtype=np.float32,
        )
        with patch.object(FaceRecognitionService, '_detect_faces', return_value=(1, multi_faces)):
            multi_resp = self.client.post(
                '/api/face/analyze-eye/',
                {'image': self.sample_data_uri},
                format='json',
            )
            self.assertEqual(multi_resp.status_code, status.HTTP_200_OK)
            self.assertEqual(multi_resp.data['face_count'], 2)
            self.assertEqual(multi_resp.data['prediction'], 'Multiple Faces Detected')
            self.assertIsNone(multi_resp.data['eye_crops'])

    def test_analyze_eye_single_face_returns_eye_crops_metrics_and_custom_hook(self):
        self.client.force_authenticate(user=self.user)
        single_face = np.array(
            [[50, 50, 200, 200, 110, 120, 190, 120, 150, 160, 125, 200, 175, 200, 0.96]],
            dtype=np.float32,
        )

        with patch.object(FaceRecognitionService, '_detect_faces', return_value=(1, single_face)):
            resp = self.client.post(
                '/api/face/analyze-eye/',
                {'image': self.sample_data_uri},
                format='json',
            )
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertEqual(resp.data['face_count'], 1)
            self.assertFalse(resp.data['custom_model_loaded'])
            self.assertIn('disclaimer', resp.data)
            self.assertTrue(resp.data['eye_crops']['right_eye'].startswith('data:image/jpeg;base64,'))
            self.assertTrue(resp.data['eye_crops']['left_eye'].startswith('data:image/jpeg;base64,'))
            metrics = resp.data['metrics']
            self.assertAlmostEqual(metrics['inter_pupillary_distance_px'], 80.0, places=1)
            self.assertAlmostEqual(metrics['head_tilt_degrees'], 0.0, places=1)
            self.assertAlmostEqual(metrics['eye_nose_symmetry_ratio'], 1.0, places=1)
            self.assertGreater(metrics['right_eye_sharpness'], 0.0)
            self.assertEqual(Student.objects.count(), 0)

        from backend.face_recognition.eye_analyzer import EyeAnalysisService
        with (
            patch.object(FaceRecognitionService, '_detect_faces', return_value=(1, single_face)),
            patch.object(
                EyeAnalysisService,
                '_run_custom_eye_model',
                return_value={
                    'prediction': 'Moderate Myopia Risk',
                    'confidence': 0.884,
                    'message': 'Custom ONNX eye model assessment complete.',
                },
            ),
        ):
            custom_resp = self.client.post(
                '/api/face/analyze-eye/',
                {'image': self.sample_data_uri},
                format='json',
            )
            self.assertEqual(custom_resp.status_code, status.HTTP_200_OK)
            self.assertTrue(custom_resp.data['custom_model_loaded'])
            self.assertEqual(custom_resp.data['prediction'], 'Moderate Myopia Risk')
            self.assertAlmostEqual(custom_resp.data['confidence'], 0.884, places=3)


class WebFaceCaptureRegressionTests(TestCase):
    """Regression guards for the Web SPA webcam modal lifecycle bindings."""

    def test_face_capture_js_binds_bootstrap_modal_show_event(self):
        from pathlib import Path
        from django.conf import settings

        js_path = Path(settings.BASE_DIR).parent / "frontend" / "js" / "face_capture.js"
        source = js_path.read_text(encoding="utf-8")
        self.assertIn("addEventListener('show.bs.modal'", source)
        self.assertIn("addEventListener('hidden.bs.modal'", source)
        self.assertNotIn("show.bs.model", source)


