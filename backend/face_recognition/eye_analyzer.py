"""Ocular image pre-screening, eye-ROI crop extraction, and pluggable model analysis."""

import base64
import logging
import math
import os
from typing import Any

import cv2
import numpy as np

from backend.face_recognition.engine import FaceRecognitionService, MODELS_DIR

logger = logging.getLogger(__name__)

# Optional ONNX eye/myopia classifier slot: drop trained weights here later
# to enrich or override the YuNet/OpenCV ocular quality verdict automatically.
CUSTOM_EYE_MODEL_PATH = os.path.join(MODELS_DIR, "eye_myopia_classifier.onnx")

EYE_ANALYSIS_DISCLAIMER = (
    "This automated eye-image analysis assists screening quality and research workflows. "
    "It is not a clinical diagnosis — consult a licensed optometrist or ophthalmologist."
)

EYE_CROP_THUMB_SIZE = (128, 128)
MIN_EYE_SHARPNESS = 35.0
MAX_EYE_GLARE_RATIO = 0.15
MIN_EYE_BRIGHTNESS = 45.0
MAX_EYE_BRIGHTNESS = 225.0
MAX_BRIGHTNESS_ASYMMETRY = 45.0
MAX_HEAD_TILT_DEGREES = 10.0
MAX_SYMMETRY_RATIO = 2.0
MIN_IPD_PX = 40.0


def _compute_roi_sharpness(roi: np.ndarray) -> float:
    """Measure edge sharpness via Laplacian variance on a BGR region of interest."""
    if roi.size == 0:
        return 0.0
    gray = cv2.cvtColor(roi, cv2.COLOR_BGR2GRAY)
    return round(float(cv2.Laplacian(gray, cv2.CV_64F).var()), 2)


def _compute_roi_glare_and_brightness(roi: np.ndarray) -> tuple[float, float]:
    """Return (specular_glare_ratio, mean_brightness) for a BGR region of interest."""
    if roi.size == 0:
        return 0.0, 0.0
    hsv = cv2.cvtColor(roi, cv2.COLOR_BGR2HSV)
    sat = hsv[:, :, 1]
    val = hsv[:, :, 2]
    glare_mask = (val > 240) & (sat < 30)
    pixel_count = float(roi.shape[0] * roi.shape[1])
    glare_ratio = round(float(np.sum(glare_mask)) / pixel_count, 4)
    mean_brightness = round(float(np.mean(val)), 2)
    return glare_ratio, mean_brightness


def _extract_eye_crop(
    img: np.ndarray,
    center_x: float,
    center_y: float,
    half_size: int,
) -> tuple[np.ndarray, dict[str, int]]:
    """Slice a bounded square eye ROI around a detected ocular landmark."""
    img_h, img_w = img.shape[:2]
    cx = int(round(center_x))
    cy = int(round(center_y))
    x1 = max(0, cx - half_size)
    y1 = max(0, cy - half_size)
    x2 = min(img_w, cx + half_size)
    y2 = min(img_h, cy + half_size)
    roi = img[y1:y2, x1:x2]
    bbox = {"x": x1, "y": y1, "width": max(0, x2 - x1), "height": max(0, y2 - y1)}
    return roi, bbox


def _encode_crop_data_uri(
    roi: np.ndarray,
    thumb_size: tuple[int, int] = EYE_CROP_THUMB_SIZE,
) -> str | None:
    """Resize an eye ROI and encode it as a base64 JPEG data URI for mobile preview."""
    if roi.size == 0 or roi.shape[0] == 0 or roi.shape[1] == 0:
        return None
    interpolation = (
        cv2.INTER_AREA
        if roi.shape[0] > thumb_size[1] or roi.shape[1] > thumb_size[0]
        else cv2.INTER_LINEAR
    )
    resized = cv2.resize(roi, thumb_size, interpolation=interpolation)
    ok, buf = cv2.imencode(".jpg", resized, [int(cv2.IMWRITE_JPEG_QUALITY), 88])
    if not ok:
        return None
    encoded = base64.b64encode(buf.tobytes()).decode("ascii")
    return f"data:image/jpeg;base64,{encoded}"


def _serialize_face_summary(face_data: np.ndarray) -> dict[str, Any]:
    """Serialize YuNet bounding box, confidence, and 5 facial landmarks to JSON dicts."""
    return {
        "confidence": round(float(face_data[14]), 3),
        "bounding_box": {
            "x": int(face_data[0]),
            "y": int(face_data[1]),
            "width": int(face_data[2]),
            "height": int(face_data[3]),
        },
        "landmarks": {
            "right_eye": {"x": int(face_data[4]), "y": int(face_data[5])},
            "left_eye": {"x": int(face_data[6]), "y": int(face_data[7])},
            "nose": {"x": int(face_data[8]), "y": int(face_data[9])},
            "mouth_right": {"x": int(face_data[10]), "y": int(face_data[11])},
            "mouth_left": {"x": int(face_data[12]), "y": int(face_data[13])},
        },
    }


def _compute_alignment_metrics(face_data: np.ndarray) -> dict[str, float]:
    """Calculate inter-pupillary distance, roll angle, and nose-to-eye symmetry."""
    re_x, re_y = float(face_data[4]), float(face_data[5])
    le_x, le_y = float(face_data[6]), float(face_data[7])
    nose_x = float(face_data[8])

    dx = le_x - re_x
    dy = le_y - re_y
    ipd = math.hypot(dx, dy)
    tilt_deg = math.degrees(math.atan2(dy, dx if abs(dx) > 1e-6 else 1e-6))

    dist_re = abs(nose_x - re_x)
    dist_le = abs(le_x - nose_x)
    min_dist = min(dist_re, dist_le)
    max_dist = max(dist_re, dist_le)
    symmetry_ratio = round(max_dist / max(min_dist, 1.0), 2) if max_dist > 0 else 1.0

    return {
        "inter_pupillary_distance_px": round(ipd, 1),
        "head_tilt_degrees": round(tilt_deg, 2),
        "eye_nose_symmetry_ratio": symmetry_ratio,
    }


def _evaluate_ocular_readiness(
    metrics: dict[str, Any],
    detector_confidence: float,
) -> tuple[str, str, float, list[str]]:
    """Derive screening readiness verdict, guidance message, score, and warnings."""
    warnings: list[str] = []

    if metrics["inter_pupillary_distance_px"] < MIN_IPD_PX:
        warnings.append("Subject is too far from the camera; move closer for clearer eye detail.")
    if min(metrics["right_eye_sharpness"], metrics["left_eye_sharpness"]) < MIN_EYE_SHARPNESS:
        warnings.append("Eye regions appear slightly blurry; hold steady and refocus.")
    if max(metrics["right_eye_glare_ratio"], metrics["left_eye_glare_ratio"]) > MAX_EYE_GLARE_RATIO:
        warnings.append("Noticeable corneal or lens glare detected; avoid harsh reflections.")

    min_brightness = min(metrics["right_eye_brightness"], metrics["left_eye_brightness"])
    max_brightness = max(metrics["right_eye_brightness"], metrics["left_eye_brightness"])
    if min_brightness < MIN_EYE_BRIGHTNESS:
        warnings.append("Eye regions are underexposed; move to brighter even lighting.")
    elif max_brightness > MAX_EYE_BRIGHTNESS:
        warnings.append("Eye regions are overexposed; soften direct light.")

    if abs(metrics["head_tilt_degrees"]) > MAX_HEAD_TILT_DEGREES:
        warnings.append("Head is tilted; ask the subject to keep their head level.")
    if metrics["eye_nose_symmetry_ratio"] > MAX_SYMMETRY_RATIO:
        warnings.append("Face is turned sideways; ask the subject to look straight ahead.")
    if metrics["brightness_asymmetry"] > MAX_BRIGHTNESS_ASYMMETRY:
        warnings.append("Uneven lighting across left and right eyes; ensure frontal lighting.")

    if not warnings:
        prediction = "Optimal Eye Capture (Ready for Screening)"
        message = (
            "Both eyes are sharp, evenly illuminated, and level. "
            "Pre-screening ocular quality checks passed."
        )
        score = round(min(0.99, max(detector_confidence, 0.85)), 3)
        return prediction, message, score, warnings

    if len(warnings) == 1:
        prediction = "Acceptable Quality (Minor Caution)"
        score = round(max(0.55, detector_confidence * 0.85), 3)
    else:
        prediction = "Retake Recommended (Quality Issues)"
        score = round(max(0.25, detector_confidence * 0.6), 3)

    message = " ".join(warnings)
    return prediction, message, score, warnings


class EyeAnalysisService:
    """Ephemeral eye-image analysis pipeline built on YuNet landmarks + OpenCV metrics."""

    @classmethod
    def has_custom_model(cls) -> bool:
        """Return whether an optional custom myopia/eye ONNX model is installed."""
        return os.path.exists(CUSTOM_EYE_MODEL_PATH)

    @classmethod
    def _run_custom_eye_model(
        cls,
        *,
        right_eye_roi: np.ndarray,
        left_eye_roi: np.ndarray,
        face_roi: np.ndarray,
        metrics: dict[str, Any],
    ) -> dict[str, Any] | None:
        """
        Pluggable hook for a future trained eye/myopia classifier model.

        Return a dict with {'prediction': str, 'confidence': float, 'message': str}
        once custom weights are integrated, or None to fall back to ocular quality checks.
        """
        if not cls.has_custom_model():
            return None
        logger.info("Custom eye model detected at %s; awaiting inference adapter.", CUSTOM_EYE_MODEL_PATH)
        return None

    @classmethod
    def analyze_eye_image(cls, base64_image: str) -> dict[str, Any]:
        """
        Run YuNet face/eye detection and compute ocular ROI crops & quality metrics.
        Raises CorruptedImageError on invalid image input or ModelLoadingError if YuNet fails.
        """
        img = FaceRecognitionService._decode_base64_image(base64_image)
        img_h, img_w = img.shape[:2]
        _, faces = FaceRecognitionService._detect_faces(img)

        face_rows = list(faces) if faces is not None else []
        face_count = len(face_rows)
        custom_loaded = cls.has_custom_model()

        if face_count == 0:
            return {
                "status": "success",
                "face_count": 0,
                "prediction": "No Face or Eyes Detected",
                "confidence": 0.0,
                "message": "No clear face or eyes detected. Ensure bright, even lighting and frame the subject directly.",
                "disclaimer": EYE_ANALYSIS_DISCLAIMER,
                "custom_model_loaded": custom_loaded,
                "image_dimensions": {"width": img_w, "height": img_h},
                "metrics": None,
                "eye_crops": None,
                "warnings": ["No face landmarks detected."],
                "faces": [],
            }

        serialized_faces = [_serialize_face_summary(row) for row in face_rows[:10]]

        if face_count > 1:
            max_conf = round(max(float(row[14]) for row in face_rows), 3)
            return {
                "status": "success",
                "face_count": face_count,
                "prediction": "Multiple Faces Detected",
                "confidence": max_conf,
                "message": f"Detected {face_count} faces. Please capture or select an image with only one subject.",
                "disclaimer": EYE_ANALYSIS_DISCLAIMER,
                "custom_model_loaded": custom_loaded,
                "image_dimensions": {"width": img_w, "height": img_h},
                "metrics": None,
                "eye_crops": None,
                "warnings": [f"Multiple subjects ({face_count}) present in frame."],
                "faces": serialized_faces,
            }

        face = face_rows[0]
        detector_conf = round(float(face[14]), 3)
        alignment = _compute_alignment_metrics(face)

        # Pad each eye ROI proportionally to inter-pupillary distance so crops stay framed
        half_crop = max(24, int(round(alignment["inter_pupillary_distance_px"] * 0.38)))
        right_roi, right_bbox = _extract_eye_crop(img, float(face[4]), float(face[5]), half_crop)
        left_roi, left_bbox = _extract_eye_crop(img, float(face[6]), float(face[7]), half_crop)

        fx, fy, fw, fh = (max(0, int(face[0])), max(0, int(face[1])), max(1, int(face[2])), max(1, int(face[3])))
        face_roi = img[fy : min(img_h, fy + fh), fx : min(img_w, fx + fw)]

        right_sharpness = _compute_roi_sharpness(right_roi)
        left_sharpness = _compute_roi_sharpness(left_roi)
        right_glare, right_brightness = _compute_roi_glare_and_brightness(right_roi)
        left_glare, left_brightness = _compute_roi_glare_and_brightness(left_roi)

        metrics = {
            **alignment,
            "detector_confidence": detector_conf,
            "right_eye_sharpness": right_sharpness,
            "left_eye_sharpness": left_sharpness,
            "right_eye_glare_ratio": right_glare,
            "left_eye_glare_ratio": left_glare,
            "right_eye_brightness": right_brightness,
            "left_eye_brightness": left_brightness,
            "brightness_asymmetry": round(abs(right_brightness - left_brightness), 2),
        }

        prediction, message, confidence, warnings = _evaluate_ocular_readiness(metrics, detector_conf)

        custom_result = cls._run_custom_eye_model(
            right_eye_roi=right_roi,
            left_eye_roi=left_roi,
            face_roi=face_roi,
            metrics=metrics,
        )
        custom_active = False
        if isinstance(custom_result, dict):
            custom_active = True
            prediction = str(custom_result.get("prediction") or prediction)
            message = str(custom_result.get("message") or message)
            confidence = round(float(custom_result.get("confidence", confidence)), 3)

        eye_crops = {
            "right_eye": _encode_crop_data_uri(right_roi),
            "left_eye": _encode_crop_data_uri(left_roi),
            "right_eye_bbox": right_bbox,
            "left_eye_bbox": left_bbox,
        }

        return {
            "status": "success",
            "face_count": 1,
            "prediction": prediction,
            "confidence": confidence,
            "message": message,
            "disclaimer": EYE_ANALYSIS_DISCLAIMER,
            "custom_model_loaded": custom_active,
            "image_dimensions": {"width": img_w, "height": img_h},
            "metrics": metrics,
            "eye_crops": eye_crops,
            "warnings": warnings,
            "faces": serialized_faces,
        }
