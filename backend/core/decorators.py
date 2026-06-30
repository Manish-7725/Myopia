from functools import wraps
from django.core.cache import cache
from rest_framework.response import Response
from rest_framework import status

def rate_limit(requests, per_minutes):
    def decorator(func):
        @wraps(func)
        def wrapper(request, *args, **kwargs):
            ip = request.META.get('REMOTE_ADDR')
            if ip:
                cache_key = f'rate_limit_{ip}_{func.__name__}'
                count = cache.get(cache_key, 0)
                if count >= requests:
                    return Response({'error': 'Too many requests. Please try again later.'}, status=status.HTTP_429_TOO_MANY_REQUESTS)
                cache.set(cache_key, count + 1, per_minutes * 60)
            return func(request, *args, **kwargs)
        return wrapper
    return decorator
