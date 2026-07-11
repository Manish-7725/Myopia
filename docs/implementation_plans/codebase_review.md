# Myopia Study – Codebase Review

## Overview

This is a **clinical research data-management platform** for a myopia study. It consists of:

| Layer | Technology |
|---|---|
| Backend API | Django 6.0.2 + Django REST Framework 3.16 |
| Auth | JWT via `djangorestframework-simplejwt` (HttpOnly cookie transport) |
| Database | PostgreSQL (`psycopg` v3) |
| Task Queue | Celery (configured, but workers not wired in export views) |
| Face Recognition | OpenCV YuNet (detection) + SFace (recognition), ONNX models |
| Frontend | Vanilla HTML/CSS/JS (Django template-served static files) |
| Mobile | Flutter app (`flutter_application_1/`) – scaffolded, not yet integrated |
| Export | openpyxl (Excel), csv (CSV), anonymized ML-ready export |
| API Docs | drf-spectacular (Swagger + Redoc) |

---

## Architecture Map

```
manage.py
└── backend/
    ├── config/        ← settings, urls, middleware, celery, asgi/wsgi
    ├── accounts/      ← User auth, JWT cookie auth, Profile approval flow
    ├── core/          ← Admin views, serializers, filters, tasks, permissions
    ├── clinic/        ← Domain models, student/visit forms, data export
    └── face_recognition/ ← Engine (YuNet + SFace), views, exceptions
frontend/
    ├── html/          ← Django template pages
    ├── css/
    └── js/            ← admin_dash.js (~100 KB), centralize.js (~50 KB)
flutter_application_1/ ← Mobile stub (pubspec only, no screens)
```

---

## ✅ Strengths

### Security
- **HttpOnly JWT cookies** — Access & refresh tokens are not accessible to JavaScript, mitigating XSS token theft.
- **Token rotation + blacklisting** — Refresh tokens are rotated on every use and blacklisted on logout/force-logout.
- **HTTPS-only production settings** — HSTS, secure cookies, SSL redirect all gated on `not DEBUG`.
- **Approval workflow** — New users start `is_active=False` and need admin approval before they can log in.
- **Scoped throttling** — Face registration, identification, and detection have dedicated per-hour rate limits.
- **Audit logging middleware** — All `/api/` requests are logged with user, IP, path, method, and HTTP status.
- **Admin force-logout** — Full token blacklisting and session invalidation available for any user.

### Data Integrity
- `UniqueConstraint` enforces one baseline visit per student at the DB level.
- `HistoricalRecords` on `Student`, `ClinicalVisit`, and all sub-section models — full audit trail.
- `transaction.atomic()` wrapping all multi-model writes.
- `update_fields` used throughout to avoid full-object saves.

### Design Patterns
- Custom manager (`ClinicalVisitManager`) centralizes export query with `select_related`.
- `apply_common_filters` / `apply_followup_status_filters` helpers avoid repeated filter logic.
- Face encoding cache with signal-based invalidation on `Student.save()`.
- Lazy service import (`_get_face_recognition_service()`) prevents startup failure if `cv2`/PIL are missing.

---

## ⚠️ Issues & Recommendations

### 1. `AuditLoggingMiddleware` – Double-Wrapping Bug (High)

**File:** [`middleware.py`](file:///c:/Projects/Myopia/backend/config/middleware.py#L5-L24)

The `__init__` wraps `get_response` in `_get_response_wrapper`, and then `__call__` wraps it *again*. Every request is wrapped twice:

```python
# __init__ stores already-wrapped response
self.get_response = self._get_response_wrapper(get_response)

# __call__ wraps the already-wrapped self.get_response again
def __call__(self, request):
    return self._get_response_wrapper(self.get_response)(request)  # BUG
```

**Fix:** `__call__` should call `self.get_response(request)` directly.

```python
def __call__(self, request):
    return self.get_response(request)
```

---

### 2. Export Views Ignore Celery — Tasks Run Synchronously (High)

**File:** [`views.py` (core)](file:///c:/Projects/Myopia/backend/core/views.py#L430-L484)

`ExportClinicalDataView`, `ExportMLDataView`, and `ExportStudentDataView` call `generate_export_task(...)` and `generate_anonymized_export_task(...)` **directly** (not via `.delay()` or `.apply_async()`). The tasks block the HTTP worker thread for large datasets, and the `_task_results` dict is **in-memory and process-local** — it disappears on restart and doesn't survive multi-worker deployments.

```python
# Current (synchronous, blocks request)
file_url = generate_export_task(...)
_task_results[task_id] = file_url

# Should be
result = generate_export_task.delay(...)  # actual Celery async dispatch
```

Also, `generate_anonymized_export_task` in `tasks.py` is not decorated with `@shared_task`.

---

### 3. `identify_face` — Redundant DB Query (Medium)

**File:** [`face_recognition/views.py`](file:///c:/Projects/Myopia/backend/face_recognition/views.py#L200-L208)

```python
students_with_faces = Student.objects.filter(face_encoding__isnull=False)
if not students_with_faces.exists():          # DB hit #1
    ...
known_encodings_dict = _get_cached_face_encodings()  # DB hit #2 (cache miss path)
```

The `.exists()` check is an unnecessary DB query—the cache helper already handles the empty case gracefully. Remove the redundant check.

---

### 4. Hardcoded Fallback Credentials in Settings (Medium)

**File:** [`settings.py`](file:///c:/Projects/Myopia/backend/config/settings.py#L32-L207)

```python
SECRET_KEY = os.getenv("SECRET_KEY", "django-insecure-nuclear-option-key-12345")
'PASSWORD': os.getenv('DB_PASSWORD', 'New_Password'),
```

Fallback values in source code are a security risk if the `.env` file is missing in staging/prod. Use `None` as the default and raise a `ImproperlyConfigured` exception at startup.

---

### 5. `ALLOWED_HOSTS = ["*"]` Default (Medium)

**File:** [`settings.py`](file:///c:/Projects/Myopia/backend/config/settings.py#L172)

```python
ALLOWED_HOSTS = env_list("ALLOWED_HOSTS", "*")
```

Wildcard is acceptable for development but should raise a warning (or refuse to start) if `DEBUG=False` and `ALLOWED_HOSTS` is still `*`.

---

### 6. Cache Invalidation Duplication (Low)

**File:** [`clinic/models.py`](file:///c:/Projects/Myopia/backend/clinic/models.py#L56-L72) and [`L287-L299`](file:///c:/Projects/Myopia/backend/clinic/models.py#L287-L299)

Cache invalidation happens **twice** for the same event:
- Inside `Student.save()` via `_invalidate_face_encoding_cache()`
- Via the `post_save` signal `invalidate_face_encoding_cache`

The signal only fires when `face_encoding` is truthy; the `save()` override always fires. Consolidate to one location (the signal is the more idiomatic Django pattern).

---

### 7. `_task_results` In-Memory Dict (Medium)

**File:** [`core/views.py`](file:///c:/Projects/Myopia/backend/core/views.py#L410)

```python
_task_results = {}
```

This is a module-level dict that won't survive server restarts and won't be shared across Gunicorn workers. Once Celery is properly wired, task results should come from Celery's result backend (Redis). For now, at minimum, this is misleading to frontend consumers.

---

### 8. `signup.js` is Empty (Low)

**File:** [`frontend/js/signup.js`](file:///c:/Projects/Myopia/frontend/js/signup.js) is 2 bytes (likely a newline). The signup page likely works via the inline `<script>` block in `signup.html` or relies on `centralize.js`. If it's intentional, delete the file; otherwise, it's a placeholder that was never filled in.

---

### 9. Several JS Files are Empty (Low)

`clinical_form.js`, `followup_form.js`, `student_detail_modal.js`, `ui_primitives.js` are all 0 bytes. These appear to be work-in-progress stubs. The functionality is likely embedded in the large `admin_dash.js` (104 KB) and `centralize.js` (51 KB) files, which should eventually be split.

---

### 10. `liveness` Detection is a Stub (Low)

**File:** [`engine.py`](file:///c:/Projects/Myopia/backend/face_recognition/engine.py#L329-L333)

```python
def detect_liveness(cls, image_sequence: list) -> bool:
    """Placeholder for future liveness detection ..."""
    return True  # always returns True
```

This is not wired to any endpoint but should be clearly documented as unimplemented and guarded against accidental use.

---

### 11. `follow_up_reminders` Task uses `.distinct('student')` (PostgreSQL-Only)

**File:** [`core/tasks.py`](file:///c:/Projects/Myopia/backend/core/tasks.py#L23)

```python
.distinct('student')
```

Field-level `distinct()` is PostgreSQL-specific. This will silently break if the project is ever run on SQLite (e.g., in CI tests). Use a subquery or `annotate` + filter instead for portability.

---

### 12. No Test Suite

The `tests/` directory exists but appears empty. Given the clinical nature of the data, missing tests are a significant risk—particularly for:
- Baseline-visit uniqueness constraint
- Face encoding cache invalidation
- Token refresh/blacklist flow
- Export flattening logic

---

## Summary Table

| # | Issue | Severity | File |
|---|---|---|---|
| 1 | Audit middleware double-wraps request | 🔴 High | `config/middleware.py` |
| 2 | Export tasks run synchronously (not via Celery `.delay()`) | 🔴 High | `core/views.py`, `core/tasks.py` |
| 3 | Redundant DB query in `identify_face` | 🟡 Medium | `face_recognition/views.py` |
| 4 | Hardcoded fallback secrets/passwords | 🟡 Medium | `config/settings.py` |
| 5 | `ALLOWED_HOSTS = "*"` default | 🟡 Medium | `config/settings.py` |
| 6 | Duplicate cache invalidation on Student save | 🟢 Low | `clinic/models.py` |
| 7 | In-memory `_task_results` dict | 🟡 Medium | `core/views.py` |
| 8 | Empty `signup.js` | 🟢 Low | `frontend/js/signup.js` |
| 9 | Multiple empty JS stub files | 🟢 Low | `frontend/js/` |
| 10 | `detect_liveness` always returns `True` | 🟢 Low | `face_recognition/engine.py` |
| 11 | `distinct('student')` — PostgreSQL-only | 🟢 Low | `core/tasks.py` |
| 12 | No automated tests | 🟡 Medium | `tests/` |
