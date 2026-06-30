# Phase 1 Implementation Plan (5 Days, 40 Hours)

## Overview
Transform the MVP from 35% → 65% production ready by tackling critical P0 items:
- ✅ Input validation (IN PROGRESS)
- Testing infrastructure & unit tests
- Error handling improvements
- Deployment configuration & .env template
- Audit trail & data privacy

**Status**: Phase 1 Day 1 task (input validation) COMPLETED

---

## Phase 1 Breakdown (5 Days)

### DAY 1: Input Validation & Error Handling ✅ (DONE)
**Completed**: 8 hours
- ✅ Image size validation (max 5MB)
- ✅ Base64 format validation
- ✅ Image content-type validation
- ✅ Student ID validation
- ✅ Face count limiting (max 10 faces)
- ✅ Scoped throttling setup (20/50/100 per hour)
- ✅ Safe error messages (no technical details to users)
- ✅ Improved logging (exception context)

**Files Modified**:
- `backend/apps/face_recognition/views.py` - validation functions, throttle decorators
- `backend/config/settings.py` - throttle rates

**Status**: ✅ Complete

---

### DAY 2: Testing Infrastructure & Unit Tests (8 hours)
**Goal**: Establish test suite, get 60%+ coverage of face_recognition app

#### 2a. Testing Setup (2 hours)
- [ ] Create `tests/` directory structure
- [ ] Install pytest + pytest-django
- [ ] Create `pytest.ini` with settings
- [ ] Setup test database (SQLite for speed)
- [ ] Create fixtures for Student, test images

**Files to Create**:
```
tests/
├── __init__.py
├── conftest.py           # pytest fixtures
├── test_validators.py    # validation function tests
├── face_recognition/
│   ├── __init__.py
│   ├── test_views.py     # endpoint tests
│   ├── test_engine.py    # face recognition engine
│   └── fixtures/
│       ├── test_image.jpg
│       └── test_image_corrupted.jpg
└── clinic/
    └── test_models.py
```

#### 2b. Unit Tests (4 hours)
**Test validation functions**:
```python
# test_validators.py
- test_validate_image_data_valid_base64
- test_validate_image_data_oversized
- test_validate_image_data_invalid_format
- test_validate_student_id_valid
- test_validate_student_id_invalid_chars
- test_validate_student_id_max_length
```

**Test endpoints**:
```python
# test_face_recognition/test_views.py
- test_register_face_valid
- test_register_face_missing_student
- test_register_face_invalid_image
- test_register_face_multiple_faces
- test_identify_face_no_matches
- test_identify_face_match_found
- test_detect_multiple_faces_limit_10
- test_throttling_on_register_face
```

**Test edge cases**:
```python
# test_edge_cases.py
- Empty image
- Corrupted JPEG
- PNG with transparency
- WebP format
- Oversized (6MB+)
- Multiple Students with same face encoding
- Concurrent requests (threading)
```

#### 2c. Integration Tests (2 hours)
```python
# test_integration.py
- Full flow: Register → Identify → Detect
- Database state verification
- Transaction rollback on error
- Audit trail creation
```

**What to Test**:
- Input validation prevents bad data entry
- Throttling returns 429 after limit
- Face detection limits to 10 faces
- Error messages are user-friendly (no stack traces)
- Database remains clean on errors

**Dependencies to Add** to `requirements.txt`:
```
pytest==7.4.0
pytest-django==4.5.2
pytest-cov==4.1.0
pytest-xdist==3.3.1  # parallel tests
factory-boy==3.3.0   # test data factories
pillow==10.0.0       # image generation for tests
```

**Target**: 60%+ code coverage

---

### DAY 3: Audit Trail & Data Privacy (8 hours)
**Goal**: Ensure compliance and track all operations

#### 3a. Leverage Existing Audit System (2 hours)
**Current State**: `django-simple-history` already installed

- [x] Student model already has history tracking
- [ ] Verify migrations are applied
- [ ] Create query to fetch audit history
- [ ] Add API endpoint to view audit logs (admin only)

```python
# backend/apps/core/views.py - ADD
@api_view(['GET'])
@permission_classes([IsAdminUser])
def student_audit_history(request, student_id):
    """Return change history for a student"""
    try:
        student = Student.objects.get(student_id=student_id)
        history = student.history.all().order_by('-history_date')
        return Response({
            'student_id': student_id,
            'changes': [{
                'date': change.history_date,
                'action': change.get_history_type_display(),
                'user': change.history_user.username if change.history_user else 'system',
                'changed_fields': get_changed_fields(change)
            } for change in history]
        })
    except Student.DoesNotExist:
        return Response({'error': 'Student not found'}, status=404)
```

#### 3b. Add Face Registration Audit Events (3 hours)
**Current Gap**: Face registrations aren't explicitly logged

Create `FaceRegistrationAudit` model:
```python
# backend/apps/face_recognition/models.py - ADD
class FaceRegistrationAudit(models.Model):
    ACTION_CHOICES = [
        ('register', 'Registered'),
        ('replace', 'Replaced'),
        ('remove', 'Removed'),
        ('identify', 'Identified'),
    ]
    
    student = models.ForeignKey(Student, on_delete=models.CASCADE, related_name='face_audits')
    action = models.CharField(max_length=20, choices=ACTION_CHOICES)
    timestamp = models.DateTimeField(auto_now_add=True)
    user = models.ForeignKey(User, on_delete=models.SET_NULL, null=True)
    ip_address = models.GenericIPAddressField(null=True)
    user_agent = models.TextField(blank=True)
    status = models.CharField(max_length=20, choices=[('success', 'Success'), ('failed', 'Failed')])
    error_message = models.TextField(blank=True)
    
    class Meta:
        ordering = ['-timestamp']
        indexes = [
            models.Index(fields=['student', '-timestamp']),
            models.Index(fields=['action', '-timestamp']),
        ]
```

Update `register_face` and `identify_face` to log:
```python
# In register_face() after successful save
FaceRegistrationAudit.objects.create(
    student=student,
    action='register',
    user=request.user,
    ip_address=get_client_ip(request),
    user_agent=request.META.get('HTTP_USER_AGENT', '')[:500],
    status='success'
)
```

#### 3c. Add Request/Response Logging Middleware (2 hours)
**Enhance existing middleware** in `backend/config/middleware.py`:

```python
# ADD to middleware.py
class RequestResponseLoggingMiddleware(MiddlewareMixin):
    """Log all API requests and responses for audit trail"""
    
    def process_view(self, request, view_func, view_args, view_kwargs):
        request._start_time = time.time()
        return None
    
    def process_response(self, request, response):
        if request.path.startswith('/api/'):
            duration = time.time() - getattr(request, '_start_time', 0)
            logger.info(
                "API_REQUEST",
                extra={
                    'method': request.method,
                    'path': request.path,
                    'status_code': response.status_code,
                    'user_id': request.user.id if request.user.is_authenticated else None,
                    'ip_address': get_client_ip(request),
                    'duration_ms': duration * 1000,
                }
            )
        return response
```

Add to `MIDDLEWARE` in settings.py:
```python
'backend.config.middleware.RequestResponseLoggingMiddleware',
```

**Privacy Considerations**:
- [ ] Do NOT log image data
- [ ] Do NOT log face encodings
- [ ] Log only: method, path, status, user_id, IP, duration
- [ ] Set log retention to 30 days (see Day 4)

**Files to Create/Modify**:
- `backend/apps/face_recognition/models.py` - Add FaceRegistrationAudit
- `backend/apps/face_recognition/migrations/XXXX_add_face_audit.py` (auto-generated)
- `backend/config/middleware.py` - Enhanced logging
- `backend/apps/core/views.py` - Audit history endpoints

---

### DAY 4: Deployment Configuration & .env Template (8 hours)
**Goal**: Enable production deployment with proper config

#### 4a. Create .env.production Template (2 hours)
Create `.env.production.example`:
```ini
# ============================================================================
# PRODUCTION ENVIRONMENT CONFIGURATION
# ============================================================================

# SECURITY (CRITICAL)
# Generate with: python manage.py shell -c "from django.core.management.utils import get_random_secret_key; print(get_random_secret_key())"
SECRET_KEY=your-random-secret-key-here-min-50-chars

# Set to False in production (should be: False)
DEBUG=False

# HTTPS Configuration (required for production)
SECURE_SSL_REDIRECT=True
SESSION_COOKIE_SECURE=True
CSRF_COOKIE_SECURE=True

# ============================================================================
# DATABASE
# ============================================================================
DB_ENGINE=django.db.backends.postgresql
DB_NAME=myopia_database_prod
DB_USER=myopia_user_prod
DB_PASSWORD=secure-password-here
DB_HOST=your-prod-db-host.com  # e.g., rds.amazonaws.com
DB_PORT=5432

# ============================================================================
# DOMAIN & HOSTS
# ============================================================================
ALLOWED_HOSTS=yourdomain.com,www.yourdomain.com,api.yourdomain.com
CSRF_TRUSTED_ORIGINS=https://yourdomain.com,https://www.yourdomain.com
CORS_ALLOWED_ORIGINS=https://yourdomain.com,https://www.yourdomain.com

# ============================================================================
# FACE RECOGNITION
# ============================================================================
FACE_RECOGNITION_CONFIDENCE_THRESHOLD=0.6
FACE_DETECTION_MODEL_PATH=/var/models/yunet.onnx  # Absolute path in production
FACE_ENCODING_MODEL_PATH=/var/models/sface.onnx

# ============================================================================
# LOGGING
# ============================================================================
LOG_LEVEL=INFO
LOG_FILE=/var/log/myopia/django.log
LOG_MAX_BYTES=10485760  # 10MB
LOG_BACKUP_COUNT=10

# ============================================================================
# FEATURES & LIMITS
# ============================================================================
MAX_IMAGE_SIZE_MB=5
MAX_FACES_PER_IMAGE=10
FACE_REGISTRATION_RATE_LIMIT=20/hour
FACE_IDENTIFY_RATE_LIMIT=50/hour
FACE_DETECT_RATE_LIMIT=100/hour

# ============================================================================
# OPTIONAL: THIRD-PARTY INTEGRATIONS
# ============================================================================
# SENTRY_DSN=https://your-sentry-key@sentry.io/project-id  # Error tracking
# SLACK_WEBHOOK_URL=https://hooks.slack.com/...             # Alerts
# SENDGRID_API_KEY=SG.your-sendgrid-key                     # Email
```

#### 4b. Update Django Settings for Production (2 hours)
Create `backend/config/settings_production.py`:
```python
# backend/config/settings_production.py
from .settings import *  # Import all defaults

# Override for production
DEBUG = False
ALLOWED_HOSTS = env_list("ALLOWED_HOSTS", "localhost")
SECRET_KEY = os.getenv("SECRET_KEY")

# Database - use SSL in production
DATABASES['default']['OPTIONS'] = {
    'sslmode': 'require',
}

# Logging - rotate to file
LOGGING = {
    'version': 1,
    'disable_existing_loggers': False,
    'formatters': {
        'json': {
            '()': 'pythonjsonlogger.jsonlogger.JsonFormatter',
            'format': '%(asctime)s %(name)s %(levelname)s %(message)s'
        }
    },
    'handlers': {
        'file': {
            'level': os.getenv('LOG_LEVEL', 'INFO'),
            'class': 'logging.handlers.RotatingFileHandler',
            'filename': os.getenv('LOG_FILE', '/var/log/myopia/django.log'),
            'maxBytes': int(os.getenv('LOG_MAX_BYTES', 10485760)),
            'backupCount': int(os.getenv('LOG_BACKUP_COUNT', 10)),
            'formatter': 'json',
        },
    },
    'root': {
        'handlers': ['file'],
        'level': 'INFO',
    },
}

# Caching for face encodings (see Phase 2)
CACHES = {
    'default': {
        'BACKEND': 'django.core.cache.backends.redis.RedisCache',
        'LOCATION': os.getenv('REDIS_URL', 'redis://127.0.0.1:6379/1'),
    }
}
```

Update `manage.py` to use production settings:
```python
# manage.py - UPDATE
if __name__ == "__main__":
    os.environ.setdefault(
        "DJANGO_SETTINGS_MODULE",
        "backend.config.settings_production" if os.getenv("USE_PRODUCTION_SETTINGS") else "backend.config.settings"
    )
```

#### 4c. Create Deployment Guide (2 hours)
Create `docs/DEPLOYMENT.md`:
```markdown
# Deployment Guide

## Pre-Deployment Checklist

### 1. Environment Setup
- [ ] Copy `.env.production.example` → `.env.production`
- [ ] Fill all values (SECRET_KEY, DB credentials, domain, etc.)
- [ ] Test locally: `USE_PRODUCTION_SETTINGS=1 python manage.py check --deploy`

### 2. Database Setup
\`\`\`bash
# Run migrations
python manage.py migrate --settings backend.config.settings_production

# Create superuser
python manage.py createsuperuser --settings backend.config.settings_production

# Verify
python manage.py dbshell --settings backend.config.settings_production
\`\`\`

### 3. Static Files
\`\`\`bash
python manage.py collectstatic --noinput --settings backend.config.settings_production
\`\`\`

### 4. Face Recognition Models
Download models to `/var/models/`:
\`\`\`bash
mkdir -p /var/models
python scripts/download_models.py
\`\`\`

### 5. Test Deployment
\`\`\`bash
# Run in development server
USE_PRODUCTION_SETTINGS=1 python manage.py runserver 0.0.0.0:8000

# Health check
curl http://localhost:8000/health/
\`\`\`

### 6. Production Server (Gunicorn + Nginx)
[See docs/DEPLOYMENT.md for full setup]
```

#### 4d. Add Health Check Endpoint (1 hour)
Create `backend/apps/core/health.py`:
```python
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from django.db import connection

@api_view(['GET'])
@permission_classes([AllowAny])
def health_check(request):
    """Health check endpoint for monitoring"""
    try:
        # Test database connection
        with connection.cursor() as cursor:
            cursor.execute("SELECT 1")
        
        return Response({
            'status': 'healthy',
            'database': 'connected',
            'timestamp': timezone.now().isoformat()
        })
    except Exception as exc:
        return Response({
            'status': 'unhealthy',
            'database': 'disconnected',
            'error': str(exc)
        }, status=503)
```

Add to `backend/config/urls.py`:
```python
from backend.apps.core.health import health_check

urlpatterns = [
    path('health/', health_check, name='health_check'),
    ...
]
```

#### 4e. Create Database Backup Script (1 hour)
Create `scripts/backup_database.sh`:
```bash
#!/bin/bash
# Database backup script

DB_NAME=${DB_NAME:-myopia_database}
DB_USER=${DB_USER:-myopia_user}
DB_HOST=${DB_HOST:-localhost}
BACKUP_DIR=${BACKUP_DIR:-/var/backups/myopia}

mkdir -p $BACKUP_DIR

# Create timestamped backup
BACKUP_FILE="$BACKUP_DIR/myopia_db_$(date +%Y%m%d_%H%M%S).sql.gz"

pg_dump -h $DB_HOST -U $DB_USER -d $DB_NAME | gzip > $BACKUP_FILE

# Keep only last 30 days
find $BACKUP_DIR -name "*.sql.gz" -mtime +30 -delete

echo "Backup created: $BACKUP_FILE"
```

**Files to Create**:
- `.env.production.example` - Template for deployment
- `backend/config/settings_production.py` - Production Django settings
- `docs/DEPLOYMENT.md` - Deployment guide
- `backend/apps/core/health.py` - Health check endpoint
- `scripts/backup_database.sh` - Backup script

**Modifications**:
- `manage.py` - Support production settings
- `backend/config/urls.py` - Add health check endpoint
- `requirements.txt` - Add pythonjsonlogger, gunicorn, psycopg2

---

### DAY 5: Integration Testing & Bug Fixes (8 hours)
**Goal**: Validate all components work together, prepare for deployment

#### 5a. End-to-End Tests (3 hours)
Create `tests/test_e2e.py`:
```python
# Full workflow test
def test_complete_face_workflow(client, authenticated_user, test_image):
    # 1. Register a student with face
    response = client.post('/api/face/register/', {
        'student_id': 'STU001',
        'image': test_image
    })
    assert response.status_code == 200
    
    # 2. Identify that face
    response = client.post('/api/face/identify/', {
        'image': test_image
    })
    assert response.status_code == 200
    assert response.data['student']['student_id'] == 'STU001'
    
    # 3. Detect multiple faces
    response = client.post('/api/face/detect/', {
        'image': test_image
    })
    assert response.status_code == 200
    assert len(response.data['faces']) <= 10
    
    # 4. Check audit trail
    response = client.get(f'/api/audit/student/STU001/')
    assert response.status_code == 200
    assert any(a['action'] == 'register' for a in response.data['changes'])
```

#### 5b. Load Testing (2 hours)
Use `locust` for load testing:
```python
# tests/load_test.py
from locust import HttpUser, task, between

class FaceRecognitionUser(HttpUser):
    wait_time = between(1, 3)
    
    @task
    def identify_face(self):
        with open('tests/fixtures/test_image.jpg', 'rb') as f:
            image_data = base64.b64encode(f.read()).decode()
        self.client.post('/api/face/identify/', json={'image': image_data})
    
    @task
    def detect_faces(self):
        with open('tests/fixtures/test_image.jpg', 'rb') as f:
            image_data = base64.b64encode(f.read()).decode()
        self.client.post('/api/face/detect/', json={'image': image_data})
```

Run: `locust -f tests/load_test.py --host=http://localhost:8000 -u 100 -r 10`

#### 5c. Security Testing (2 hours)
Manual security checklist:
- [ ] No hardcoded secrets in code
- [ ] No debug mode in production
- [ ] CSRF protection enabled
- [ ] Rate limiting works
- [ ] SQL injection not possible (using ORM)
- [ ] XSS not possible (API returns JSON)
- [ ] CORS allows only whitelisted origins
- [ ] Authenticated endpoints require auth

Create `tests/test_security.py`:
```python
def test_no_debug_in_production():
    assert not DEBUG

def test_cors_restricted():
    assert CORS_ALLOW_ALL_ORIGINS == False
    assert len(CORS_ALLOWED_ORIGINS) > 0

def test_rate_limiting_active():
    assert 'ScopedRateThrottle' in REST_FRAMEWORK['DEFAULT_THROTTLE_CLASSES']
    assert 'face_register' in REST_FRAMEWORK['DEFAULT_THROTTLE_RATES']

def test_face_endpoint_requires_auth(client):
    response = client.post('/api/face/register/', {'student_id': 'X', 'image': 'Y'})
    assert response.status_code == 401
```

#### 5d. Fix Remaining Issues (1 hour)
- [ ] Review test coverage report
- [ ] Fix any failing tests
- [ ] Review logging output
- [ ] Test audit trail creation
- [ ] Verify error messages are user-friendly
- [ ] Check database constraints

**Files to Create**:
- `tests/test_e2e.py` - End-to-end tests
- `tests/test_security.py` - Security tests
- `tests/load_test.py` - Load testing

---

## Phase 1 Summary

### Completed Items (Day 1)
- ✅ Input validation (image size, format, student ID)
- ✅ Face count limiting (max 10)
- ✅ Throttling (scoped rates)
- ✅ Safe error messages

### In-Progress Items
- Testing infrastructure (Day 2)
- Audit trail & logging (Day 3)
- Deployment config (Day 4)
- Integration testing (Day 5)

### Success Metrics
At the end of Phase 1:
- [x] 0 hardcoded secrets
- [ ] 60%+ test coverage
- [ ] All error messages user-friendly
- [ ] Audit trail logs all face operations
- [ ] .env.production template ready
- [ ] Health check endpoint working
- [ ] Can deploy to production with guide

### Dashboard Update After Phase 1
```
Current: 35% (9/26)
After Phase 1: ~65% (17/26)

New Items Done:
✅ Input validation
✅ Rate limiting
✅ Audit trail
✅ Deployment config
✅ Basic testing
✅ Better error handling
```

---

## Day-by-Day Estimate

| Day | Focus | Hours | Key Files |
|-----|-------|-------|-----------|
| 1   | ✅ Validation | 8h | views.py, settings.py |
| 2   | Testing | 8h | tests/*, conftest.py |
| 3   | Audit Trail | 8h | models.py, middleware.py |
| 4   | Deployment | 8h | .env.example, settings_prod.py, deploy guide |
| 5   | Testing & Fixes | 8h | test_e2e.py, test_security.py |
| **Total** | | **40h** | **Ready for Production Deploy** |

---

## Risk Mitigation

| Risk | Mitigation | Owner |
|------|-----------|-------|
| Tests fail | Run daily, fix immediately | Dev |
| DB migrations fail | Test migrations locally first | Dev |
| Secrets leak | Use .env.production template | DevOps |
| Performance issues | Load test on Day 5 | Dev |
| Audit trail incomplete | Review on Day 5 | QA |

---

## Next Steps

1. **Immediately** (Now):
   - [ ] Review this plan
   - [ ] Assign owner to each day
   - [ ] Schedule team discussions

2. **Day 2 start** (Tomorrow):
   - [ ] Set up pytest + fixtures
   - [ ] Create test files structure
   - [ ] Write first validation tests

3. **Day 3-5**:
   - [ ] Follow timeline
   - [ ] Daily standup on progress
   - [ ] Track blockers

---

## Questions to Resolve

1. Do we have Redis for caching? (Phase 2)
2. What's the production database host?
3. Do we need Sentry for error tracking? (Phase 2)
4. Email service for alerts? (Phase 2)
5. Who is DevOps? Who deploys?

