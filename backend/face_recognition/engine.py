import base64
import io
import logging
import os
import numpy as np
from PIL import Image
import cv2

from .exceptions import (
    NoFaceFoundError,
    MultipleFacesFoundError,
    CorruptedImageError,
    ModelLoadingError,
)

logger = logging.getLogger(__name__)

# Paths to the ONNX models
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
MODELS_DIR = os.path.join(BASE_DIR, 'models_data')
YUNET_MODEL_PATH = os.path.join(MODELS_DIR, 'face_detection_yunet_2023mar.onnx')
SFACE_MODEL_PATH = os.path.join(MODELS_DIR, 'face_recognition_sface_2021dec.onnx')

class FaceRecognitionService:
    """
    Core service for handling face recognition tasks using OpenCV and ONNX models.
    (YuNet for detection, SFace for recognition).
    Separated from Django models/views for easier testing, modularity, and later implementation.
    """
    
    _detector = None
    _recognizer = None

    @classmethod
    def _initialize_models(cls, image_shape=(320, 320)):
        """Initialize or resize the AI models if they haven't been loaded yet."""
        # Check model files exist
        if not os.path.exists(YUNET_MODEL_PATH):
            error_msg = (
                f"YuNet model not found at {YUNET_MODEL_PATH}. "
                f"Please download and place it in {MODELS_DIR}"
            )
            logger.critical(error_msg)
            raise ModelLoadingError(error_msg)
        
        if not os.path.exists(SFACE_MODEL_PATH):
            error_msg = (
                f"SFace model not found at {SFACE_MODEL_PATH}. "
                f"Please download and place it in {MODELS_DIR}"
            )
            logger.critical(error_msg)
            raise ModelLoadingError(error_msg)
            
        if cls._detector is None:
            try:
                # Initialize YuNet detector
                cls._detector = cv2.FaceDetectorYN.create(
                    model=YUNET_MODEL_PATH,
                    config="",
                    input_size=image_shape,
                    score_threshold=0.8,
                    nms_threshold=0.3,
                    top_k=5000
                )
                logger.info("YuNet detector initialized successfully")
            except cv2.error as exc:
                error_msg = f"Failed to initialize YuNet detector: {str(exc)}"
                logger.critical(error_msg)
                raise ModelLoadingError(error_msg)
            except Exception as exc:
                error_msg = f"Unexpected error initializing YuNet detector: {str(exc)}"
                logger.critical(error_msg)
                raise ModelLoadingError(error_msg)
        else:
            try:
                cls._detector.setInputSize(image_shape)
            except cv2.error as exc:
                error_msg = f"Failed to set detector input size: {str(exc)}"
                logger.error(error_msg)
                raise ModelLoadingError(error_msg)

        if cls._recognizer is None:
            try:
                # Initialize SFace recognizer
                cls._recognizer = cv2.FaceRecognizerSF.create(
                    model=SFACE_MODEL_PATH,
                    config=""
                )
                logger.info("SFace recognizer initialized successfully")
            except cv2.error as exc:
                error_msg = f"Failed to initialize SFace recognizer: {str(exc)}"
                logger.critical(error_msg)
                raise ModelLoadingError(error_msg)
            except Exception as exc:
                error_msg = f"Unexpected error initializing SFace recognizer: {str(exc)}"
                logger.critical(error_msg)
                raise ModelLoadingError(error_msg)

    @staticmethod
    def _decode_base64_image(base64_string: str) -> np.ndarray:
        """
        Converts a base64 encoded image string to a numpy array (BGR format for OpenCV).
        Raises CorruptedImageError if the image data is invalid or corrupted.
        """
        try:
            if ',' in base64_string:
                base64_string = base64_string.split(',')[1]
            
            # Decode base64
            try:
                img_data = base64.b64decode(base64_string)
            except Exception as exc:
                raise CorruptedImageError(
                    f"Invalid base64 encoding: {str(exc)}"
                )
            
            # Open and validate image
            try:
                img_bytes = io.BytesIO(img_data)
                img_pil = Image.open(img_bytes)
                img_pil = img_pil.convert('RGB')
            except (IOError, OSError, Image.UnidentifiedImageError) as exc:
                raise CorruptedImageError(
                    f"Image file is corrupted or invalid: {str(exc)}"
                )
            except Exception as exc:
                raise CorruptedImageError(
                    f"Unexpected error decoding image: {str(exc)}"
                )
            
            # Convert PIL image to numpy array (RGB)
            try:
                img_np = np.array(img_pil)
                if img_np.size == 0:
                    raise CorruptedImageError("Image has no pixel data")
                # OpenCV expects BGR
                img_bgr = cv2.cvtColor(img_np, cv2.COLOR_RGB2BGR)
                return img_bgr
            except cv2.error as exc:
                raise CorruptedImageError(
                    f"Error converting image format: {str(exc)}"
                )
        except CorruptedImageError:
            raise
        except Exception as exc:
            raise CorruptedImageError(
                f"Unexpected error in image decoding: {str(exc)}"
            )

    @classmethod
    def get_face_encoding(cls, image_data: str, is_base64: bool = True) -> list:
        """
        Extracts a 128-dimensional face encoding from an image using OpenCV SFace.
        Returns a list of floats (ready to be serialized to JSON).
        Raises NoFaceFoundError if no face or MultipleFacesFoundError if multiple faces are found.
        """
        if is_base64:
            img = cls._decode_base64_image(image_data)
        else:
            # Assume image_data is a file path
            img = cv2.imread(image_data)
            if img is None:
                raise ValueError(f"Could not load image from {image_data}")

        height, width, _ = img.shape
        cls._initialize_models(image_shape=(width, height))
        
        # Detect faces
        # faces is an array containing bounding box and landmarks
        success, faces = cls._detector.detect(img)
        
        if not success or faces is None or len(faces) == 0:
            raise NoFaceFoundError("No face detected in the image.")
        if len(faces) > 1:
            raise MultipleFacesFoundError("Multiple faces detected. Please ensure only one face is in the frame.")

        # Align the face (Crop and align based on landmarks)
        aligned_face = cls._recognizer.alignCrop(img, faces[0])
        
        # Extract features (128-d vector)
        feature = cls._recognizer.feature(aligned_face)
        
        # Normalize the feature to a 1D list of floats for JSON serialization
        return feature[0].tolist()

    @classmethod
    def compare_faces(cls, known_encodings_dict: dict, unknown_image_data: str, tolerance: float = 0.363) -> str:
        """
        Compares an unknown face image against a dictionary of known encodings.
        
        :param known_encodings_dict: Dictionary mapping IDs (e.g., student_id) to 128-d lists.
        :param unknown_image_data: Base64 string of the unknown face.
        :param tolerance: Cosine similarity threshold (higher means more similar). 
                          0.363 is recommended for SFace.
        :return: The ID of the matched person, or None if no match.
        """
        try:
            unknown_encoding = cls.get_face_encoding(unknown_image_data, is_base64=True)
        except (NoFaceFoundError, MultipleFacesFoundError, ValueError) as e:
            logger.error(f"Error extracting encoding for comparison: {e}")
            return None

        # SFace expects a numpy array with shape (1, 128) and float32 type
        unknown_feature = np.array([unknown_encoding], dtype=np.float32)
        
        best_match_id = None
        best_match_score = -1.0 # Cosine similarity ranges from -1 to 1
        
        if not known_encodings_dict:
            return None
            
        # Ensure models are initialized before matching
        cls._initialize_models()

        for person_id, known_encoding in known_encodings_dict.items():
            known_feature = np.array([known_encoding], dtype=np.float32)
            
            # Match using Cosine Similarity (cv2.FaceRecognizerSF_FR_COSINE = 0)
            score = cls._recognizer.match(
                known_feature, 
                unknown_feature, 
                cv2.FaceRecognizerSF_FR_COSINE
            )
            
            # If the score is above threshold and is the best one found so far
            if score >= tolerance and score > best_match_score:
                best_match_score = score
                best_match_id = person_id

        return best_match_id

    @classmethod
    def detect_multiple_faces(cls, image_data: str, is_base64: bool = True) -> list:
        """
        Detects all faces in an image and returns their encodings and bounding box data.
        
        :param image_data: Base64 string or file path of the image.
        :param is_base64: Boolean indicating if image_data is base64 encoded.
        :return: List of dicts containing face info: { encoding, bbox, confidence }
        """
        if is_base64:
            img = cls._decode_base64_image(image_data)
        else:
            img = cv2.imread(image_data)
            if img is None:
                raise ValueError(f"Could not load image from {image_data}")

        height, width, _ = img.shape
        cls._initialize_models(image_shape=(width, height))
        
        # Detect all faces
        success, faces = cls._detector.detect(img)
        
        if not success or faces is None or len(faces) == 0:
            return []

        # Extract encoding for each detected face
        detected_faces = []
        for idx, face in enumerate(faces):
            try:
                # Align the face
                aligned_face = cls._recognizer.alignCrop(img, face)
                
                # Extract features
                feature = cls._recognizer.feature(aligned_face)
                encoding = feature[0].tolist()
                
                # Extract bounding box and confidence
                bbox = face[:4].tolist()  # [x, y, w, h]
                confidence = float(face[4])
                
                detected_faces.append({
                    'id': idx,
                    'encoding': encoding,
                    'bbox': {
                        'x': int(bbox[0]),
                        'y': int(bbox[1]),
                        'width': int(bbox[2]),
                        'height': int(bbox[3])
                    },
                    'confidence': round(confidence, 4)
                })
            except Exception as e:
                logger.warning(f"Failed to process face {idx}: {e}")
                continue

        return detected_faces

    @classmethod
    def match_multiple_faces(cls, face_encodings: list, known_encodings_dict: dict, tolerance: float = 0.363) -> list:
        """
        Matches multiple face encodings against known encodings.
        
        :param face_encodings: List of 128-d encoding lists
        :param known_encodings_dict: Dictionary mapping IDs to 128-d encoding lists
        :param tolerance: Cosine similarity threshold
        :return: List of match results for each face
        """
        cls._initialize_models()
        results = []

        for face_idx, face_encoding in enumerate(face_encodings):
            best_match_id = None
            best_match_score = -1.0

            face_feature = np.array([face_encoding], dtype=np.float32)

            for person_id, known_encoding in known_encodings_dict.items():
                known_feature = np.array([known_encoding], dtype=np.float32)
                
                score = cls._recognizer.match(
                    known_feature,
                    face_feature,
                    cv2.FaceRecognizerSF_FR_COSINE
                )

                if score >= tolerance and score > best_match_score:
                    best_match_score = score
                    best_match_id = person_id

            results.append({
                'person_id': best_match_id,
                'confidence': round(best_match_score, 4) if best_match_id else None
            })

        return results

    @classmethod
    def detect_liveness(cls, image_sequence: list) -> bool:
        """
        Placeholder for future liveness detection (e.g., detecting a blink across frames).
        """
        return True
