class FaceDetectionError(Exception):
    """Base class for face detection exceptions."""
    pass

class NoFaceFoundError(FaceDetectionError):
    pass

class MultipleFacesFoundError(FaceDetectionError):
    pass

class CorruptedImageError(FaceDetectionError):
    """Raised when image file is corrupted or invalid."""
    pass

class ModelLoadingError(FaceDetectionError):
    """Raised when face recognition models fail to load or initialize."""
    pass

class InvalidContentTypeError(FaceDetectionError):
    """Raised when request content-type is not application/json."""
    pass
