import base64
import io
import logging
import os
import threading
import numpy as np
from PIL import Image, ImageOps
import cv2

from .exceptions import (
    NoFaceFoundError,
    MultipleFacesFoundError,
    CorruptedImageError,
    ModelLoadingError,
    LowQualityFaceError,
    FaceSpoofDetectedError,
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
    _model_lock = threading.Lock()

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
            
            # Open, validate dimensions before pixel decode, and apply EXIF orientation
            try:
                img_bytes = io.BytesIO(img_data)
                with Image.open(img_bytes) as opened_img:
                    width, height = opened_img.size
                    if width <= 0 or height <= 0 or (width * height) > 16_000_000:
                        raise CorruptedImageError("Image resolution exceeds the 16MP safety limit.")
                    transposed = ImageOps.exif_transpose(opened_img)
                    img_pil = transposed.convert('RGB')
            except CorruptedImageError:
                raise
            except (IOError, OSError, Image.UnidentifiedImageError) as exc:
                raise CorruptedImageError(
                    f"Image file is corrupted or invalid: {str(exc)}"
                )
            except Exception as exc:
                raise CorruptedImageError(
                    f"Unexpected error decoding image: {str(exc)}"
                )
            
            # Convert PIL image to numpy array (RGB) and cap max side at 1280px

            try:
                img_np = np.array(img_pil)
                if img_np.size == 0:
                    raise CorruptedImageError("Image has no pixel data")
                
                # OpenCV expects BGR
                img_bgr = cv2.cvtColor(img_np, cv2.COLOR_RGB2BGR)
                img_h, img_w = img_bgr.shape[:2]
                max_side = max(img_h, img_w)
                if max_side > 1280:
                    scale = 1280.0 / max_side
                    img_bgr =cv2.resize(
                        img_bgr, 
                        (max(1, int(img_w * scale)), max(1, 
                        int(img_h * scale))),
                        interpolation =cv2.INTER_AREA,
                    )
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
    def validate_face_quality(
        cls,
        img: np.ndarray,
        face_data: np.ndarray,
        min_size: int = 80,
        blur_threshold: float = 60.0) -> None:
        """
        Validates the quality of a detected face before embedding or enrollment.
        Checks:
        1. Minimum bounding box resolution (prevents tiny pixelated faces).
        2. Blur / sharpness via Laplacian variance (prevents motion/focus blur).
        3. Landmark symmetry (ensures the face is reasonably frontal).

        Raises LowQualityFaceError if any quality check fails.
        """
        img_h, img_w = img.shape[:2]

        # 1. Bounding box dimension check
        x, y, w, h = (
            int(face_data[0]),
            int(face_data[1]),
            int(face_data[2]),
            int(face_data[3]),
        )
        if w < min_size or h < min_size:
            raise LowQualityFaceError(
                f"Face resolution is too low ({w}x{h}px). Please move closer to the camera."
            )

        # Ensure ROI stays within image bounds
        x1, y1 = max(0, x), max(0, y)
        x2, y2 = min(img_w, x + w), min(img_h, y + h)
        face_roi = img[y1:y2, x1:x2]

        if face_roi.size == 0:
            raise LowQualityFaceError("Face crop is out of image boundaries.")

        # 2. Blur detection using Laplacian variance
        gray_roi = cv2.cvtColor(face_roi, cv2.COLOR_BGR2GRAY)
        laplacian_var = cv2.Laplacian(gray_roi, cv2.CV_64F).var()

        if laplacian_var < blur_threshold:
            logger.warning(
                "Face image failed blur check: variance=%.2f (threshold=%.2f)",
                laplacian_var,
                blur_threshold,
            )
            raise LowQualityFaceError(
                "Face image is too blurry. Please hold steady and ensure good lighting."
            )

        # 3. Head pose & landmark geometry check (YuNet 5-landmarks)
        # Landmarks: Right Eye (4,5), Left Eye (6,7), Nose (8,9)
        re_x = face_data[4]
        le_x = face_data[6]
        nose_x = face_data[8]

        dist_re_to_nose = abs(nose_x - re_x)
        dist_le_to_nose = abs(le_x - nose_x)

        # Check for extreme profile angle (one eye much closer to nose than the other)
        min_dist = min(dist_re_to_nose, dist_le_to_nose)
        max_dist = max(dist_re_to_nose, dist_le_to_nose)

        if max_dist > 0 and (min_dist == 0 or (max_dist / min_dist) > 3.5):
            raise LowQualityFaceError(
                "Face is turned at an angle. Please look straight into the camera."
            )
    @classmethod
    def check_liveness(
        cls,
        img: np.ndarray,
        face_data: np.ndarray,
        max_glare_ratio: float = 0.12,
        min_chroma_var: float = 3.0,
    ) -> tuple[bool, str]:
        """
        Passive anti-spoofing detection for single frames.
        Analyzes optical characteristics of the face region to distinguish live tissue
        from 2D presentation attacks (printed photos, smartphone screens).

        Returns:
            (is_live: bool, message: str)
        """
        img_h, img_w = img.shape[:2]
        x, y, w, h = (
            int(face_data[0]),
            int(face_data[1]),
            int(face_data[2]),
            int(face_data[3]),
        )
        x1, y1 = max(0, x), max(0, y)
        x2, y2 = min(img_w, x + w), min(img_h, y + h)
        face_roi = img[y1:y2, x1:x2]

        if face_roi.size == 0:
            return False, "Face region outside frame boundaries."

        # 1. Specular Glare Check (Screen Replay Detection)
        # Screens produce harsh reflective glare: high value (V > 240) and low saturation (S < 30)
        hsv_roi = cv2.cvtColor(face_roi, cv2.COLOR_BGR2HSV)
        sat = hsv_roi[:, :, 1]
        val = hsv_roi[:, :, 2]
        glare_mask = (val > 240) & (sat < 30)
        glare_ratio = np.sum(glare_mask) / float(face_roi.shape[0] * face_roi.shape[1])

        if glare_ratio > max_glare_ratio:
            logger.warning("Liveness failed: excessive specular glare (%.2f%%)", glare_ratio * 100)
            return False, "Excessive glare detected. If using a screen or photo, presentation attacks are prohibited."

        # 2. Chrominance Variance Check (Print / Grayscale Attack Detection)
        # Human skin has rich biological variation across Cr and Cb channels.
        # Monochromatic prints or low-quality digital screens have flattened chrominance.
        ycrcb_roi = cv2.cvtColor(face_roi, cv2.COLOR_BGR2YCrCb)
        cr_channel = ycrcb_roi[:, :, 1]
        cb_channel = ycrcb_roi[:, :, 2]
        cr_var = float(np.var(cr_channel))
        cb_var = float(np.var(cb_channel))

        if cr_var < min_chroma_var or cb_var < min_chroma_var:
            logger.warning("Liveness failed: chrominance variance too low (Cr=%.2f, Cb=%.2f)", cr_var, cb_var)
            return False, "Unnatural skin chrominance detected. Please present a live face in natural lighting."

        # 3. High-Frequency Edge Distribution (Moiré / Halftone Print Detection)
        gray_roi = cv2.cvtColor(face_roi, cv2.COLOR_BGR2GRAY)
        edges = cv2.Canny(gray_roi, 100, 200)
        edge_density = np.sum(edges > 0) / float(face_roi.shape[0] * face_roi.shape[1])

        # Abnormal edge density (> 25% of ROI consists of sharp hard edges) indicates pixel grid or halftone dots
        if edge_density > 0.25:
            logger.warning("Liveness failed: abnormal high-frequency edge density (%.2f%%)", edge_density * 100)
            return False, "Abnormal surface texture detected. Presentation attack suspected."

        return True, "Liveness check passed."

    @classmethod
    def _detect_faces(cls, img: np.ndarray):
        """Serialize YuNet input-size configuration and inference across concurrent requests."""
        height, width, _ = img.shape
        with cls._model_lock:
            cls._initialize_models(image_shape=(width, height))
            return cls._detector.detect(img)

    @classmethod
    def _extract_face_feature(cls, img: np.ndarray, face_row: np.ndarray) -> list[float]:
        """Align a face and extract its 128-d embedding under _model_lock."""
        with cls._model_lock:
            if cls._recognizer is None:
                cls._initialize_models()
            aligned_face = cls._recognizer.alignCrop(img, face_row)
            feature = cls._recognizer.feature(aligned_face)
        return feature[0].tolist()

    @classmethod
    def get_face_encoding(cls, image_data: str, is_base64: bool = True, check_anti_spoof: bool = True) -> list:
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

        # Detect faces
        # faces is an array containing bounding box and landmarks
        success, faces = cls._detect_faces(img)
        
        if not success or faces is None or len(faces) == 0:
            raise NoFaceFoundError("No face detected in the image.")
        if len(faces) > 1:
            raise MultipleFacesFoundError("Multiple faces detected. Please ensure only one face is in the frame.")
        
        # Enforce quality gate (blur, resolution, pose)
        cls.validate_face_quality(img, faces[0])        

         # Enforce passive anti-spoofing check
        if check_anti_spoof:
            is_live, message = cls.check_liveness(img, faces[0])
            if not is_live:
                raise FaceSpoofDetectedError(message)

        # # Align the face (Crop and align based on landmarks)
        # aligned_face = cls._recognizer.alignCrop(img, faces[0])
        
        # # Extract features (128-d vector)
        # feature = cls._recognizer.feature(aligned_face)
        
        # Normalize the feature to a 1D list of floats for JSON serialization
        return cls._extract_face_feature(img, faces[0])

    @staticmethod
    def _build_candidate_matrix(
        known_encodings_dict: dict,
        expected_dim: int,
    ) -> tuple[list, np.ndarray]:
        """Build (valid_ids, unit_normalized_matrix) of shape (N, expected_dim) lock-free."""
        valid_ids: list = []
        valid_rows: list[np.ndarray] = []

        for person_id, known_encoding in known_encodings_dict.items():
            if not isinstance(known_encoding, (list, tuple, np.ndarray)):
                continue
            try:
                row = np.asarray(known_encoding, dtype=np.float32)
            except (TypeError, ValueError) as exc:
                logger.warning("Skipping invalid face encoding for %s: %s", person_id, exc)
                continue

            if row.ndim != 1 or row.shape[0] != expected_dim:
                continue
            if not np.all(np.isfinite(row)):
                logger.warning("Skipping non-finite face encoding for %s", person_id)
                continue
            valid_ids.append(person_id)
            valid_rows.append(row)

        if not valid_rows:
            return [], np.empty((0, expected_dim), dtype=np.float32)

        matrix = np.vstack(valid_rows)
        norms = np.linalg.norm(matrix, axis=1)
        nonzero_mask = np.isfinite(norms) & (norms > 0.0)
        if not np.all(nonzero_mask):
            valid_ids = [pid for pid, keep in zip(valid_ids, nonzero_mask) if keep]
            matrix = matrix[nonzero_mask]
            norms = norms[nonzero_mask]
            if matrix.shape[0] == 0:
                return [], np.empty((0, expected_dim), dtype=np.float32)

        unit_matrix = matrix / norms[:, np.newaxis]
        return valid_ids, unit_matrix

    @classmethod
    def _find_best_match(cls, target_feature: np.ndarray, known_encodings_dict: dict, tolerance: float):
        """Return (best_match_id, best_match_score) via vectorized NumPy cosine similarity outside _model_lock."""
        if not known_encodings_dict:
            return None, -1.0

        try:
            target_vec = np.asarray(target_feature, dtype=np.float32).reshape(-1)
        except (TypeError, ValueError):
            return None, -1.0

        if target_vec.size == 0 or not np.all(np.isfinite(target_vec)):
            return None, -1.0

        target_norm = float(np.linalg.norm(target_vec))
        if target_norm == 0.0 or not np.isfinite(target_norm):
            return None, -1.0

        target_unit = target_vec / target_norm
        valid_ids, unit_matrix = cls._build_candidate_matrix(known_encodings_dict, target_unit.shape[0])
        if not valid_ids:
            return None, -1.0

        scores = unit_matrix @ target_unit
        best_idx = int(np.argmax(scores))
        best_score = float(scores[best_idx])

        if best_score >= tolerance:
            return valid_ids[best_idx], best_score
        return None, -1.0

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
        if not known_encodings_dict:
            return None

        unknown_encoding = cls.get_face_encoding(unknown_image_data, is_base64=True)
        unknown_feature = np.array([unknown_encoding], dtype=np.float32)

        best_match_id, _ = cls._find_best_match(unknown_feature, known_encodings_dict, tolerance)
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

        # Detect all faces
        success, faces = cls._detect_faces(img)
        
        if not success or faces is None or len(faces) == 0:
            return []

        # Extract encoding for each detected face
        detected_faces = []
        for idx, face in enumerate(faces):
            try:
            
                encoding = cls._extract_face_feature(img, face)
                
                # Extract bounding box and confidence
                bbox = face[:4].tolist()  # [x, y, w, h]
                confidence = float(face[14])  
                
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
        Matches multiple face encodings against known encodings using vectorized NumPy
        cosine similarity outside _model_lock.

        :param face_encodings: List of 128-d encoding lists
        :param known_encodings_dict: Dictionary mapping IDs to 128-d encoding lists
        :param tolerance: Cosine similarity threshold
        :return: List of match results for each face
        """
        if not face_encodings:
            return []

        results = [{'person_id': None, 'confidence': None} for _ in face_encodings]
        if not known_encodings_dict:
            return results

        valid_queries: list[tuple[int, np.ndarray]] = []
        expected_dim: int | None = None

        for idx, face_encoding in enumerate(face_encodings):
            if not isinstance(face_encoding, (list, tuple, np.ndarray)) or len(face_encoding) == 0:
                continue
            try:
                vec = np.asarray(face_encoding, dtype=np.float32).reshape(-1)
            except (TypeError, ValueError):
                continue
            if vec.size == 0 or not np.all(np.isfinite(vec)):
                continue
            norm = float(np.linalg.norm(vec))
            if norm == 0.0 or not np.isfinite(norm):
                continue
            if expected_dim is None:
                expected_dim = vec.shape[0]
            if vec.shape[0] != expected_dim:
                continue
            valid_queries.append((idx, vec / norm))

        if not valid_queries or expected_dim is None:
            return results

        valid_ids, unit_matrix = cls._build_candidate_matrix(known_encodings_dict, expected_dim)
        if not valid_ids:
            return results

        query_matrix = np.vstack([unit_vec for _, unit_vec in valid_queries])
        score_matrix = query_matrix @ unit_matrix.T
        best_indices = np.argmax(score_matrix, axis=1)

        for row_idx, (orig_idx, _) in enumerate(valid_queries):
            best_col = int(best_indices[row_idx])
            best_score = float(score_matrix[row_idx, best_col])
            if best_score >= tolerance:
                results[orig_idx] = {
                    'person_id': valid_ids[best_col],
                    'confidence': round(best_score, 4),
                }

        return results

    @classmethod
    def detect_liveness(cls, image_sequence: list) -> bool:
        """
        Placeholder for future liveness detection (e.g., detecting a blink across frames).
        """
        return True
