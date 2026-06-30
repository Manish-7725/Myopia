import logging

logger = logging.getLogger('audit')

class AuditLoggingMiddleware:
    """
    Phase 4.2: Audit Logging and Compliance
    Logs access to sensitive endpoints.
    """
    def __init__(self, get_response):
        self.get_response = self._get_response_wrapper(get_response)

    def _get_response_wrapper(self, get_response):
        def wrapper(request):
            response = get_response(request)
            if request.path.startswith('/api/'):
                user_obj = getattr(request, 'user', None)
                if user_obj and user_obj.is_authenticated:
                    user = user_obj.username
                else:
                    user = 'Anonymous'
                ip = request.META.get('REMOTE_ADDR')
                logger.info(f"AUDIT: User '{user}' (IP: {ip}) accessed '{request.path}' via {request.method} - Status {response.status_code}")
            return response
        return wrapper

    def __call__(self, request):
        return self._get_response_wrapper(self.get_response)(request)

class BrokenPipeLoggingMiddleware:
    """
    Middleware to catch and log BrokenPipeError with request path.
    """
    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        try:
            response = self.get_response(request)
            return response
        except BrokenPipeError:
            logger.warning(f"Broken pipe detected for request: {request.method} {request.path} from {request.META.get('REMOTE_ADDR')}")
            # Re-raise to let Django handle it
            raise

class NoCacheMiddleware:
    """
    Prevent dashboard and auth pages from being cached by the browser.
    """

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)
        response["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
        response["Pragma"] = "no-cache"
        response["Expires"] = "0"
        response["Vary"] = "Cookie, Authorization"
        return response
