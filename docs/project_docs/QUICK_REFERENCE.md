# Quick Reference Guide - Django Myopia Study Portal

## 🗂️ Project Structure at a Glance

```
backend/
├── config/
│   ├── settings.py          ← Django configuration, LOGGING setup
│   ├── urls.py              ← Main URL routing
│   ├── middleware.py        ← Audit logging, no-cache, error handling
│   ├── wsgi.py / asgi.py
│   └── views.py             ← Home, dashboard views
├── apps/
│   ├── accounts/            ← AUTH: Login, signup, JWT, profiles
│   ├── clinic/              ← CLINICAL: Students, visits, forms
│   ├── core/                ← SHARED: Admin views, exports, utils
│   └── face_recognition/    ← FACE: Detection, encoding, matching
├── media/                   ← Uploaded files
└── audit.log                ← Audit trail

frontend/
├── html/                    ← 9 templates (login, signup, dashboards)
├── css/                     ← 8 stylesheets
└── js/                      ← 11 modules (auth, forms, face capture)

scripts/
├── test_face_service.py     ← Face recognition test
├── test_django_face_api.py  ← API endpoint test
└── test_req.py

docs/
└── full_project_documentation.md
```

---

## 🔐 Authentication Flow

1. **Login**: `POST /api/login/` → Email/Username + Password
2. **JWT Creation**: `MyTokenObtainPairSerializer` validates, creates tokens
3. **Cookie Storage**: `access_token` + `refresh_token` as HttpOnly cookies
4. **Subsequent Requests**: `CookieJWTAuthentication` extracts JWT from cookie
5. **Token Refresh**: `POST /api/token/refresh/` → New access token

**Key Files**:
- [backend/apps/accounts/authentication.py](backend/apps/accounts/authentication.py) - Cookie JWT extraction
- [backend/apps/accounts/serializers.py](backend/apps/accounts/serializers.py) - MyTokenObtainPairSerializer
- [backend/config/settings.py](backend/config/settings.py) - JWT config (lines 101-118)

---

## 📊 Database Schema

### Core Tables

**Student**
```python
├── student_id (unique, auto-generated: STU-{UUID})
├── name, school_name, age, gender
├── height, weight, parental_myopia, num_siblings
├── face_encoding (JSONField: [f1, f2, ..., f128])
├── face_image (ImageField: media/student_faces/)
├── status (active|locked|flagged|inactive)
├── next_follow_up_date (calculated every 6 months)
└── history (audit trail via simple-history)
```

**ClinicalVisit** (1 to many from Student)
```python
├── student (FK)
├── visit_date, visit_type (BASELINE|FOLLOW_UP)
├── status (draft|submitted|validated|flagged|locked|invalid)
├── created_by (FK to User)
├── dynamic_responses (JSONField: form answers)
└── history (audit trail)
```

**Visit Sections** (1-to-1 relationships to ClinicalVisit)
- `LifestyleBehavior` - Outdoor time, screen time, etc.
- `EnvironmentalFactor` - Classroom strength, location
- `ClinicalHistory` - Medical history
- `AwarenessSafety` - Awareness and safety measures
- `OcularExamination` - VA, SE, IOD, etc.

**Supporting Models**
- `Profile` - User approval status (pending|approved|rejected)
- `FormQuestion` - Dynamic form definitions

---

## 🎯 API Endpoints by Category

### Authentication
| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/api/login/` | POST | JWT login, returns tokens in cookies |
| `/api/signup/` | POST | Register new user (pending approval) |
| `/api/signup/status/` | GET/POST | Check approval status |
| `/api/logout/` | POST | Logout, blacklist tokens |
| `/api/token/refresh/` | POST | Refresh access token |
| `/api/user/profile/` | GET | Current user info |
| `/api/admin/profile/` | GET | Admin info |

### User Dashboard
| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/api/user/overview/` | GET | Dashboard stats |
| `/api/user/students/` | GET | List students (paginated, searchable) |
| `/api/user/student/<id>/details/` | GET | Student + timeline |
| `/api/user/student/<id>/visits/` | GET | Student visit history |
| `/api/user/forms/` | GET | Baseline forms list |
| `/api/user/recent-activity/` | GET | Recent submissions |
| `/api/user/followups/` | GET | Follow-ups due/overdue |

### Form Submission
| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/api/forms/questions/` | GET | Dynamic form structure |
| `/api/forms/submit-student/` | POST | Submit baseline form |
| `/api/forms/submit-followup/` | POST | Submit follow-up form |

### Admin Dashboard
| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/api/admin/overview/` | GET | System stats |
| `/api/admin/students/` | GET | All students (filters, search) |
| `/api/admin/student/<id>/` | GET | Student detail |
| `/api/admin/forms/` | GET | All forms |
| `/api/admin/followups/` | GET | All follow-ups |
| `/api/admin/user/<id>/reset-password/` | PATCH | Reset user password |
| `/api/admin/user/<id>/force-logout/` | POST | Force logout user |
| `/api/admin/users/` | GET/POST | User management |

### Export/Import
| Endpoint | Method | Purpose |
|----------|--------|---------|
| `/api/admin/export/excel/` | GET | Export to .xlsx |
| `/api/admin/export/ml-ready/` | GET | Export for ML training |
| `/api/admin/export/student/<id>/` | GET | Single student export |
| `/api/admin/import/students/` | POST | Batch student import |
| `/api/admin/task/<id>/` | GET | Check async task status |

### Face Recognition
| Endpoint | Method | Purpose | Throttle |
|----------|--------|---------|----------|
| `/api/face/register/` | POST | Register face for student | 20/hour |
| `/api/face/identify/` | POST | Identify student from face | 50/hour |
| `/api/face/detect-multiple/` | POST | Detect multiple faces | 100/hour |

---

## 🧠 Face Recognition Pipeline

### Encoding Pipeline
```
Image (Base64)
    ↓
[YuNet] Detect face, get bounding box
    ↓
[SFace] Align face using landmarks
    ↓
[SFace] Extract 128-d feature vector
    ↓
Normalize to JSON: [f1, f2, ..., f128]
    ↓
Store in Student.face_encoding
```

### Matching Pipeline
```
Unknown Image (Base64)
    ↓
Extract encoding (same as above)
    ↓
Load all known encodings from DB
    ↓
For each known encoding:
  Calculate cosine similarity
  Track best match
    ↓
If best_score > 0.363:
  Return matching student_id
Else:
  Return None (no match)
```

### Key Classes & Methods
- **Service**: `FaceRecognitionService` ([backend/apps/face_recognition/engine.py](backend/apps/face_recognition/engine.py))
- **Method 1**: `get_face_encoding(image_data, is_base64=True)` → `list[float]`
- **Method 2**: `compare_faces(known_dict, unknown_image)` → `str|None`
- **Method 3**: `_initialize_models(image_shape)` - Lazy initialization with caching

### Models Required
- `face_detection_yunet_2023mar.onnx` (10MB) → `backend/apps/face_recognition/models_data/`
- `face_recognition_sface_2021dec.onnx` (5MB) → `backend/apps/face_recognition/models_data/`

---

## 🔍 How to Find Things

### Want to understand...

**Authentication?**
- Start: [backend/apps/accounts/authentication.py](backend/apps/accounts/authentication.py) (CookieJWT)
- Config: [backend/config/settings.py](backend/config/settings.py#L101-L118) (SIMPLE_JWT)
- Views: [backend/apps/accounts/views.py](backend/apps/accounts/views.py) (login_api, signup_api)

**Student Model & Audit?**
- Model: [backend/apps/clinic/models.py](backend/apps/clinic/models.py) (Student class)
- Audit: Uses `simple_history.HistoricalRecords()`
- Access history: `student.history.all()`

**Face Recognition?**
- Engine: [backend/apps/face_recognition/engine.py](backend/apps/face_recognition/engine.py) (FaceRecognitionService)
- API: [backend/apps/face_recognition/views.py](backend/apps/face_recognition/views.py) (register_face, identify_face)
- Exceptions: [backend/apps/face_recognition/exceptions.py](backend/apps/face_recognition/exceptions.py)

**API Routing?**
- Main: [backend/config/urls.py](backend/config/urls.py)
- Core endpoints: [backend/apps/core/urls.py](backend/apps/core/urls.py) (includes all app URLs)

**Clinical Data?**
- Models: [backend/apps/clinic/models.py](backend/apps/clinic/models.py) (8 models)
- Services: [backend/apps/clinic/services.py](backend/apps/clinic/services.py) (build_visit_detail_payload, update_student_with_clinical_data)
- Serializers: [backend/apps/core/serializers.py](backend/apps/core/serializers.py) (BaselineVisitSerializer, etc.)

**Admin Functions?**
- Views: [backend/apps/core/views.py](backend/apps/core/views.py) (admin_students_list, ExportClinicalDataView, etc.)
- User management: ViewSet in [backend/apps/core/urls.py](backend/apps/core/urls.py#L11)

**Logging?**
- Config: [backend/config/settings.py](backend/config/settings.py#L271-L313) (LOGGING dict)
- Audit middleware: [backend/config/middleware.py](backend/config/middleware.py) (AuditLoggingMiddleware)
- Output: `backend/audit.log`

**Permissions?**
- Classes: [backend/apps/core/permissions.py](backend/apps/core/permissions.py) (IsAdmin, IsRegularUser)
- Usage: `@permission_classes([IsAdmin])` on views

---

## 📈 Performance Characteristics

| Operation | Time | Notes |
|-----------|------|-------|
| Model initialization | 1-2s | One-time, cached in memory |
| Face detection (YuNet) | 100-300ms | Depends on image resolution |
| Face encoding (SFace) | 50-100ms | Per-image |
| Cosine similarity | ~1ms | Per comparison |
| Register endpoint | 150-400ms | Detection + encoding |
| Identify endpoint (N students) | 150-400ms + (N × 1ms) | Scales with student count |
| Student list query | 50-200ms | Paginated (50 per page) |
| Export to Excel | 1-5s | Depends on dataset size |

**Optimization Opportunities**:
- ⚠️ Sequential face matching against all students (N = 1000 → +1s overhead)
- ⚠️ No caching of known encodings (loaded from DB on each identify)
- ⚠️ No async queue (blocking API calls during exports)

---

## 🚨 Error Responses

### Face Recognition Errors
```json
{
  "error": "No face detected in the image."
}

{
  "error": "Multiple faces detected. Please ensure only one face is in the frame."
}

{
  "error": "Image is too large. Maximum 5MB allowed."
}

{
  "error": "Unsupported image format: image/gif"
}
```

### API Errors (General)
```json
{
  "detail": "Authentication credentials were not provided."
}

{
  "detail": "You do not have permission to perform this action."
}

{
  "error": "Invalid data format"
}
```

---

## 🔧 Configuration Reference

### Key Settings
- **DEBUG**: `os.getenv("DEBUG", False)` - Development mode
- **SECRET_KEY**: `os.getenv("SECRET_KEY", "...")` - Must be set in production
- **ALLOWED_HOSTS**: Comma-separated list from `.env`
- **DATABASE_URL**: PostgreSQL connection string from `.env`

### JWT Configuration
- **ACCESS_TOKEN_LIFETIME**: 60 minutes
- **REFRESH_TOKEN_LIFETIME**: 1 day
- **ROTATE_REFRESH_TOKENS**: True (security feature)
- **SAMESITE**: Lax (CSRF protection)
- **HTTP_ONLY**: True (XSS protection)
- **SECURE**: True in production (HTTPS only)

### Throttle Rates (per user)
- **auth** (login/signup): 20/minute
- **face_register**: 20/hour
- **face_identify**: 50/hour
- **face_detect**: 100/hour
- **anon**: 100/day
- **user**: 1000/day

### CORS Configuration
```python
CORS_ALLOWED_ORIGINS = [
    'http://localhost:3000',
    'http://127.0.0.1:3000',
    'http://127.0.0.1:5500',
    'http://localhost:8000',
]
CORS_ALLOW_CREDENTIALS = True  # Allow cookies
```

---

## 📝 Common Development Tasks

### Add a New API Endpoint
1. Define view in `backend/apps/{app}/views.py`
2. Add serializer in `backend/apps/core/serializers.py` or app-specific
3. Register route in [backend/apps/core/urls.py](backend/apps/core/urls.py)
4. Add permission class if needed
5. Add throttle scope if rate limiting needed
6. Test with curl or Postman

### Register a New Student Face
1. Call `POST /api/face/register/` with `student_id` + base64 `image`
2. Service extracts 128-d encoding via YuNet + SFace
3. Stores in `Student.face_encoding` JSONField
4. Response: `{"message": "Face registered successfully."}`

### Query Student Audit Trail
```python
from backend.apps.clinic.models import Student

student = Student.objects.get(student_id='STU-12345678')
for record in student.history.all():
    print(f"Changed: {record.history_date}, User: {record.history_user}")
    print(f"Changes: {record.history_change_reason}")
```

### Export Clinical Data
1. Admin calls `GET /api/admin/export/excel/`
2. System queries all students + visits + sections
3. Generates .xlsx via `pandas` (likely)
4. Returns file download

### Check Logs
```bash
# Audit logs
tail -f backend/audit.log

# Django logs (console)
# Check DJANGO_LOG_LEVEL environment variable
```

---

## ⚠️ Known Issues & Limitations

### Critical
1. ❌ **No test suite** - Only manual scripts
2. ❌ **Face models must be manually downloaded** - No automatic setup
3. ❌ **Unbounded audit.log** - Needs rotation configuration

### High
1. ⚠️ **Sequential face matching** - Slow with many students
2. ⚠️ **Hardcoded parameters** - Tolerance, thresholds not configurable
3. ⚠️ **No async queue** - Exports block the API

### Medium
1. ⚠️ **Vanilla JS frontend** - Hard to maintain and scale
2. ⚠️ **Basic error handling** - Not all errors have custom handlers
3. ⚠️ **No soft deletes** - Deletions are permanent

---

## 📚 Related Documentation

- **Full Exploration Report**: See [CODEBASE_EXPLORATION_REPORT.md](CODEBASE_EXPLORATION_REPORT.md) (400+ lines)
- **Project README**: [README.md](README.md)
- **Django Docs**: https://docs.djangoproject.com/en/6.0/
- **DRF Docs**: https://www.django-rest-framework.org/
- **OpenCV Face Recognition**: https://docs.opencv.org/4.x/d5/d54/group__face__recognition.html

---

**Last Updated**: June 4, 2026
**Report Version**: 1.0
