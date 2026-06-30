import logging
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes, throttle_classes
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from django.core.cache import cache
from backend.clinic.models import Student
from backend.face_recognition.exceptions import (
    NoFaceFoundError,
    MultipleFacesFoundError,
    CorruptedImageError,
    ModelLoadingError,
)
import re
import base64
from rest_framework.throttling import ScopedRateThrottle

MAX_IMAGE_SIZE = 5 * 1024 * 1024  # 5 MB
ALLOWED_IMAGE_FORMATS = {"image/jpeg", "image/png", "image/webp", "image/jpg"}
MAX_FACES_PER_IMAGE = 10
FaceRecognitionService = None


def _get_face_recognition_service():
    global FaceRecognitionService
    if FaceRecognitionService is None:
        try:
            from backend.face_recognition.engine import FaceRecognitionService as service
        except ModuleNotFoundError as exc:
            if exc.name in {"PIL", "cv2"}:
                raise ModelLoadingError(
                    f"Missing face recognition dependency: {exc.name}"
                ) from exc
            raise
        FaceRecognitionService = service
    return FaceRecognitionService

def validate_image_data(image_data):
    if not image_data:
        raise ValueError("Image data is required.")

    if len(image_data) > MAX_IMAGE_SIZE:
        raise ValueError("Image is too large. Maximum 5MB allowed.")

    try:
        if "," in image_data:
            header, payload = image_data.split(",", 1)
            if "data:image" not in header:
                raise ValueError("Invalid image format.")
            content_type = header.split(";")[0].replace("data:", "").strip()
            if content_type not in ALLOWED_IMAGE_FORMATS:
                raise ValueError(f"Unsupported image format: {content_type}")
            base64.b64decode(payload, validate=True)
        else:
            base64.b64decode(image_data, validate=True)
    except Exception as exc:
        raise ValueError(f"Invalid image encoding: {exc}")

    return True

def validate_student_id(student_id):
    if not student_id or len(student_id) > 50:
        raise ValueError("Invalid student_id.")

    if not re.match(r"^[A-Za-z0-9\-_]+$", student_id):
        raise ValueError("Student ID contains invalid characters.")

    return True
    
            

logger = logging.getLogger(__name__)

def _validate_content_type(request):
    """Validate request content-type is application/json."""
    content_type = request.content_type or ''
    if 'application/json' not in content_type:
        return Response(
            {"error": "Content-Type must be application/json. Got: " + content_type},
            status=status.HTTP_400_BAD_REQUEST,
        )
    return None


def _get_cached_face_encodings():
    """Get cached or fresh face encodings dictionary.
    
    Caches all registered student face encodings to avoid repeated database queries.
    Cache is invalidated when any student's face_encoding is updated.
    
    Returns:
        dict: {student_id: face_encoding} mapping
    """
    cache_key = 'face_encodings_dict'
    
    # Try to get from cache
    known_encodings_dict = cache.get(cache_key)
    if known_encodings_dict is not None:
        logger.debug(f"Using cached face encodings for {len(known_encodings_dict)} students")
        return known_encodings_dict
    
    # Cache miss - fetch from database with optimization
    logger.debug("Cache miss - fetching face encodings from database")
    students_with_faces = Student.objects.filter(
        face_encoding__isnull=False
    ).only('student_id', 'face_encoding').values('student_id', 'face_encoding')
    
    known_encodings_dict = {
        student['student_id']: student['face_encoding']
        for student in students_with_faces
    }
    
    # Cache for 1 hour (3600 seconds)
    cache.set(cache_key, known_encodings_dict, 3600)
    logger.debug(f"Cached {len(known_encodings_dict)} face encodings")
    
    return known_encodings_dict


@api_view(['POST'])
@permission_classes([IsAuthenticated])
@throttle_classes([ScopedRateThrottle])
def register_face(request):
    request.throttle_scope = 'face_register'
    
    # Validate content-type
    content_type_error = _validate_content_type(request)
    if content_type_error:
        return content_type_error
    
    student_id = request.data.get('student_id')
    image_data = request.data.get('image')

    try:
        validate_student_id(student_id)
        validate_image_data(image_data)
    except ValueError as exc:
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

    try:
        student = Student.objects.get(student_id=student_id)
    except Student.DoesNotExist:
        return Response(
            {"error": "Student not found."},
            status=status.HTTP_404_NOT_FOUND,
        )

    try:
        service = _get_face_recognition_service()
        encoding = service.get_face_encoding(image_data, is_base64=True)
    except NoFaceFoundError as exc:
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)
    except MultipleFacesFoundError as exc:
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)
    except CorruptedImageError as exc:
        logger.warning(f"Corrupted image received: {str(exc)}")
        return Response(
            {"error": "Image file is corrupted or invalid. Please try a different image."},
            status=status.HTTP_400_BAD_REQUEST,
        )
    except ModelLoadingError as exc:
        logger.critical(f"Face recognition model loading failed: {str(exc)}")
        return Response(
            {"error": "Face recognition service is temporarily unavailable. Please try again later."},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )
    except ValueError as exc:
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)
    except Exception:
        logger.exception("Unexpected error extracting face encoding.")
        return Response(
            {"error": "Unable to process image. Please try again or contact support."},
            status=status.HTTP_500_INTERNAL_SERVER_ERROR,
        )

    student.face_encoding = encoding  # type: ignore[assignment]
    student.save(update_fields=['face_encoding'])

    return Response({"message": "Face registered successfully."})


@api_view(['POST'])
@permission_classes([IsAuthenticated])
@throttle_classes([ScopedRateThrottle])
def identify_face(request):
    request.throttle_scope = 'face_identify'
    
    # Validate content-type
    content_type_error = _validate_content_type(request)
    if content_type_error:
        return content_type_error
    
    image_data = request.data.get('image')

    try:
        validate_image_data(image_data)
    except ValueError as exc:
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

    students_with_faces = Student.objects.filter(face_encoding__isnull=False)
    if not students_with_faces.exists():
        return Response(
            {"error": "No faces registered in the system."},
            status=status.HTTP_404_NOT_FOUND,
        )

    # Use cached encodings instead of fetching from database
    known_encodings_dict = _get_cached_face_encodings()

    try:
        service = _get_face_recognition_service()
        matched_id = service.compare_faces(known_encodings_dict, image_data)
    except CorruptedImageError as exc:
        logger.warning(f"Corrupted image received: {str(exc)}")
        return Response(
            {"error": "Image file is corrupted or invalid. Please try a different image."},
            status=status.HTTP_400_BAD_REQUEST,
        )
    except ModelLoadingError as exc:
        logger.critical(f"Face recognition model loading failed: {str(exc)}")
        return Response(
            {"error": "Face recognition service is temporarily unavailable. Please try again later."},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )
    except Exception:
        logger.exception("Unexpected error during face comparison.")
        return Response(
            {"error": "Unable to process image. Please try again or contact support."},
            status=status.HTTP_500_INTERNAL_SERVER_ERROR,
        )

    if matched_id:
        try:
            student = Student.objects.get(student_id=matched_id)
            return Response({
                "message": "Match found.",
                "student": {
                    "student_id": student.student_id,
                    "name": student.name,
                    "status": student.status,
                },
            })
        except Student.DoesNotExist:
            return Response(
                {"error": "Matched student not found in database."},
                status=status.HTTP_404_NOT_FOUND,
            )

    return Response({"error": "No match found."}, status=status.HTTP_404_NOT_FOUND)


@api_view(['POST'])
@permission_classes([IsAuthenticated])
@throttle_classes([ScopedRateThrottle])
def detect_multiple_faces(request):
    """
    Detects all faces in an image and returns their encodings and bounding box data.
    Also attempts to match each face against registered students.
    """
    request.throttle_scope = 'face_detect'
    
    # Validate content-type
    content_type_error = _validate_content_type(request)
    if content_type_error:
        return content_type_error
    
    image_data = request.data.get('image')

    try:
        validate_image_data(image_data)
    except ValueError as exc:
        return Response({"error": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

    try:
        service = _get_face_recognition_service()
        detected_faces = service.detect_multiple_faces(image_data)
    except CorruptedImageError as exc:
        logger.warning(f"Corrupted image received: {str(exc)}")
        return Response(
            {"error": "Image file is corrupted or invalid. Please try a different image."},
            status=status.HTTP_400_BAD_REQUEST,
        )
    except ModelLoadingError as exc:
        logger.critical(f"Face recognition model loading failed: {str(exc)}")
        return Response(
            {"error": "Face recognition service is temporarily unavailable. Please try again later."},
            status=status.HTTP_503_SERVICE_UNAVAILABLE,
        )
    except Exception:
        logger.exception("Unexpected error during multiple face detection.")
        return Response(
            {"error": "Unable to process image. Please try again or contact support."},
            status=status.HTTP_500_INTERNAL_SERVER_ERROR,
        )

    if len(detected_faces) > MAX_FACES_PER_IMAGE:
        logger.warning(
            "Truncating detected faces from %d to %d",
            len(detected_faces),
            MAX_FACES_PER_IMAGE,
        )
        detected_faces = detected_faces[:MAX_FACES_PER_IMAGE]

    if not detected_faces:
        return Response({
            "message": "No faces detected in the image.",
            "faces": []
        })

    # Load all registered students for matching using cached encodings
    known_encodings_dict = _get_cached_face_encodings()

    # Extract encodings from detected faces
    face_encodings = [face['encoding'] for face in detected_faces]

    # Match all faces at once
    match_results = []
    if known_encodings_dict:
        service = _get_face_recognition_service()
        match_results = service.match_multiple_faces(face_encodings, known_encodings_dict)

    # Build response with match data
    results = []
    for face_idx, face in enumerate(detected_faces):
        face_result = {
            'id': face['id'],
            'bbox': face['bbox'],
            'confidence': face['confidence'],
            'match': None
        }

        # Add match info if available
        if match_results and face_idx < len(match_results):
            match_info = match_results[face_idx]
            if match_info['person_id']:
                try:
                    student = Student.objects.get(student_id=match_info['person_id'])
                    face_result['match'] = {
                        'student_id': student.student_id,
                        'name': student.name,
                        'status': student.status,
                        'confidence': match_info['confidence']
                    }
                except Student.DoesNotExist:
                    pass

        results.append(face_result)

    return Response({
        "message": f"Detected {len(results)} face(s).",
        "total_faces": len(results),
        "faces": results
    })
