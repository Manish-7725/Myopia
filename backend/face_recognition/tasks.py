"""
Async tasks for face recognition using Celery.

Heavy operations like detecting multiple faces and matching against
a large number of registered faces are dispatched as background tasks.
"""

import logging
from celery import shared_task
from django.core.cache import cache
from backend.clinic.models import Student
from backend.face_recognition.engine import FaceRecognitionService
from backend.face_recognition.exceptions import (
    CorruptedImageError,
    FaceSpoofDetectedError,
    LowQualityFaceError,
    MultipleFacesFoundError,
    ModelLoadingError,
    NoFaceFoundError,
)

logger = logging.getLogger(__name__)


@shared_task(bind=True, max_retries=3)
def detect_and_match_multiple_faces(self, image_data, request_id=None):
    """
    Background task to detect multiple faces and match against registered students.
    
    Args:
        image_data (str): Base64 encoded image data
        request_id (str, optional): Request ID for tracking
        
    Returns:
        dict: Detection results with matched faces
        
    Raises:
        Task will retry up to 3 times on failure.
    """
    try:
        logger.info(f"Starting face detection task (request_id={request_id})")
        
        # Detect faces
        detected_faces = FaceRecognitionService.detect_multiple_faces(image_data)
        logger.debug(f"Detected {len(detected_faces)} faces")
        
        if not detected_faces:
            return {
                'status': 'success',
                'message': 'No faces detected',
                'faces': [],
                'request_id': request_id
            }
        
        # Limit to 10 faces
        if len(detected_faces) > 10:
            logger.warning(f"Truncating {len(detected_faces)} faces to 10")
            detected_faces = detected_faces[:10]
        
        # Get cached face encodings for matching
        known_encodings_dict = cache.get('face_encodings_dict')
        if known_encodings_dict is None:
            # Cache miss, fetch from database
            students = Student.objects.filter(
                face_encoding__isnull=False
            ).only('student_id', 'face_encoding')
            known_encodings_dict = {
                s.student_id: s.face_encoding for s in students
            }
            cache.set('face_encodings_dict', known_encodings_dict, 3600)

        # Extract encodings from detected faces
        face_encodings = [face['encoding'] for face in detected_faces]

        # Match faces first before pre-loading student records
        match_results = []
        if known_encodings_dict:
            match_results = FaceRecognitionService.match_multiple_faces(
                face_encodings, known_encodings_dict
            )

        # Pre-load matched students in one query instead of N+1 .get() calls
        matched_ids = {
            match_results[idx]['person_id']
            for idx in range(min(len(detected_faces), len(match_results)))
            if match_results[idx].get('person_id')
        }
        students_by_id = (
            {
                s.student_id: s
                for s in Student.objects.filter(student_id__in=matched_ids).only(
                    'student_id', 'name', 'status'
                )
            }
            if matched_ids
            else {}
        )

        # Build response
        results = []
        for face_idx, face in enumerate(detected_faces):
            face_result = {
                'id': face['id'],
                'bbox': face['bbox'],
                'confidence': face['confidence'],
                'match': None
            }

            if match_results and face_idx < len(match_results):
                match_info = match_results[face_idx]
                person_id = match_info.get('person_id')
                student = students_by_id.get(person_id) if person_id else None

                if student is not None:
                    face_result['match'] = {
                        'student_id': student.student_id,
                        'name': student.name,
                        'status': student.status,
                        'confidence': match_info['confidence']
                    }

            results.append(face_result)
        
        logger.info(f"Face detection task completed (request_id={request_id}, faces={len(results)})")
        
        return {
            'status': 'success',
            'total_faces': len(results),
            'faces': results,
            'request_id': request_id
        }
        
    except CorruptedImageError as exc:
        logger.warning(f"Corrupted image in task: {str(exc)}")
        return {
            'status': 'error',
            'error': 'Image file is corrupted or invalid',
            'request_id': request_id
        }
    except ModelLoadingError as exc:
        logger.critical(f"Model loading error in task: {str(exc)}")
        # Retry with exponential backoff
        raise self.retry(exc=exc, countdown=2 ** self.request.retries)
    except NoFaceFoundError:
        return {
            'status': 'success',
            'message': 'No faces detected',
            'faces': [],
            'request_id': request_id
        }
    except (LowQualityFaceError, FaceSpoofDetectedError,ValueError) as exc:
        logger.warning(f"Face detection input error in task: {str(exc)}")
        return {
            'status': 'error',
            'error': str(exc),
            'request_id': request_id
        }
    except Exception as exc:
        logger.exception(f"Unexpected error in face detection task (request_id={request_id})")
        # Retry with exponential backoff
        raise self.retry(exc=exc, countdown=2 ** self.request.retries)


@shared_task(bind=True, max_retries=2)
def register_face_async(self, student_id, image_data, request_id=None):
    """
    Background task to register a face for a student.
    
    Args:
        student_id (str): Student ID
        image_data (str): Base64 encoded image data
        request_id (str, optional): Request ID for tracking
        
    Returns:
        dict: Registration result
    """
    try:
        logger.info(f"Starting face registration task (request_id={request_id}, student_id={student_id})")
        
        # Get face encoding
        encoding = FaceRecognitionService.get_face_encoding(image_data, is_base64=True)
        
        # Save to student record
        student = Student.objects.get(student_id=student_id)
        student.face_encoding = encoding
        student.save(update_fields=['face_encoding'])
        cache.delete('face_encodings_dict')
        
        logger.info(f"Face registration completed (request_id={request_id}, student_id={student_id})")
        
        return {
            'status': 'success',
            'message': 'Face registered successfully',
            'student_id': student_id,
            'request_id': request_id
        }
        
    except Student.DoesNotExist:
        logger.warning(f"Student not found: {student_id}")
        return {
            'status': 'error',
            'error': 'Student not found',
            'student_id': student_id,
            'request_id': request_id
        }
    except CorruptedImageError as exc:
        logger.warning(f"Corrupted image in registration task: {str(exc)}")
        return {
            'status': 'error',
            'error': 'Image file is corrupted or invalid',
            'student_id': student_id,
            'request_id': request_id
        }
    except ModelLoadingError as exc:
        logger.critical(f"Model loading error in registration task: {str(exc)}")
        raise self.retry(exc=exc, countdown=2 ** self.request.retries)

    except (
        NoFaceFoundError,
        MultipleFacesFoundError,
        LowQualityFaceError,
        FaceSpoofDetectedError,
        ValueError,
        ) as exc:
        logger.warning(f"Invalid face image in registration task: {str(exc)}")
        return {
       'status': 'error',
       'error': str(exc),
       'student_id': student_id,
       'request_id': request_id
   }
    except Exception as exc:
        logger.exception(f"Error in face registration task (request_id={request_id}, student_id={student_id})")
        raise self.retry(exc=exc, countdown=2 ** self.request.retries)
