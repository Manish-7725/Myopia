# Myopia Study Platform — Project Instructions & Guidelines

This document provides foundational architecture rules, development conventions, and operational workflows for the **Myopia Study Platform**.

---

## 1. Project Overview & Architecture

A multi-platform clinical research system for pediatric myopia screening, tracking, and longitudinal follow-up.

- **Backend API**: Django 6 + Django REST Framework (DRF), SimpleJWT, Celery, PostgreSQL (`psycopg` v3) with SQLite fallback for local development.
- **Biometrics & Computer Vision**: OpenCV DNN with ONNX models (YuNet face detection + SFace 128-d face recognition), passive liveness verification, and ocular pre-screening eye analyzer.
- **Web Client**: Django-served SPA using Vanilla JS (ES6+), Bootstrap 5, and CSS3. Authenticated via HttpOnly cookies with CSRF protection.
- **Mobile Client**: Flutter application (iOS/Android/Tablet) with Riverpod, GoRouter, Dio, SQLite/FlutterSecureStorage, hardware camera capture, local biometric auth, and offline mutation sync.

---

## 2. Directory Structure

```
Myopia/
├── manage.py
├── requirements.txt
├── backend/
│   ├── config/              # Django settings, URLs, middleware, Celery app
│   ├── accounts/            # Identity, JWT auth, OTP verification, user profiles
│   ├── clinic/              # Domain models (Student, ClinicalVisit, 5 clinical sections, forms)
│   ├── core/                # Admin APIs, query builder, tasks, serializers, permissions
│   └── face_recognition/   # YuNet detection, SFace embeddings, eye analyzer, models_data/
├── frontend/
│   ├── html/                # SPA page templates (login, signup, user_dash, admin_dash)
│   ├── css/                 # Custom component styling
│   └── js/                  # Vanilla JS modules (utils.js, login.js, signup.js, admin_dash.js)
├── mobile/                  # Flutter application root
│   ├── lib/
│   │   ├── core/            # Network (Dio), routing (GoRouter), storage, sync, theme
│   │   └── features/        # Auth, biometrics, clinical_entry, dashboard, students
│   └── test/                # Unit, widget, and integration tests
└── docs/                    # Architectural specs, API documentation, implementation plans
```

---

## 3. Core Architectural & Security Patterns

### Authentication & Sessions
- **Dual-Mode Transport**:
  - **Web SPA**: Authenticates via `HttpOnly`, `SameSite=Lax` cookies (`access_token`, `refresh_token`). Mutating HTTP methods (`POST`, `PUT`, `PATCH`, `DELETE`) enforce strict `X-CSRFToken` verification.
  - **Mobile API**: Authenticates via `Authorization: Bearer <token>` header (`skipAuth` / cookie CSRF bypassed for explicit Bearer headers).
- **Instant Token Revocation (`token_version`)**:
  - `Profile.token_version` is embedded in the JWT payload as `tv`.
  - When a user logs out, resets password, or is forced out by an admin, `bump_token_version(user)` increments the version.
  - Active access tokens with stale versions are immediately rejected (HTTP 401).
- **OTP Verification Security**:
  - Scoped by `purpose` (`signup` vs `password_reset`).
  - Row locking via `select_for_update()` in atomic transactions prevents race-condition replays.
  - Constant-time string matching (`secrets.compare_digest`) prevents timing side-channels.
  - Locked out after 5 consecutive failed attempts.

### Biometric Pipeline
- Models must reside in `backend/face_recognition/models_data/`:
  - Detection: `face_detection_yunet_2023mar.onnx`
  - Recognition: `face_recognition_sface_2021dec.onnx`
- Every face intake must pass quality gates: minimum resolution ($80\times 80$), blur threshold (Laplacian $\ge 60$), landmark geometry sanity, and passive anti-spoofing checks.

### Offline Field Resilience (Mobile)
- Field screening forms support fully disconnected operation.
- Network drops automatically route submissions to `SyncService` (persisted in secure device storage).
- Synchronization automatically replays queued submissions once connectivity is restored.

---

## 4. Operational Workflows & Commands

### Backend Environment & Migrations
```powershell
# Activate Python environment
.\venv\Scripts\Activate.ps1

# Apply database migrations
python manage.py migrate

# Create new migrations when models change
python manage.py makemigrations

# Start Django development server
python manage.py runserver 127.0.0.1:8000
```

### Running Backend Tests
```powershell
# Run entire test suite
python manage.py test

# Run specific app test suite
python manage.py test backend.accounts.tests
python manage.py test backend.clinic.tests
python manage.py test backend.face_recognition.tests
```

### Mobile App (Flutter)
```powershell
cd mobile

# Fetch dependencies
flutter pub get

# Run test suite
flutter test

# Run app on connected device / emulator
flutter run
```

---

## 5. Development Conventions

1. **Services Layer Pattern**: Keep views thin. Business logic (token minting, session invalidation, follow-up date calculation, batch import staging) must reside in dedicated `<app>/services.py` or `<app>/data_exchange.py`.
2. **Never Commit Secrets**: Do not check in `.env`, credentials, or private keys. Fallback defaults in `settings.py` must raise `ImproperlyConfigured` in production (`DEBUG=False`).
3. **Database Changes**: Every model modification must include a generated and tested migration file.
4. **Testing Requirement**: Every bug fix or new feature must include automated test coverage (`backend/<app>/tests.py` or `mobile/test/`).
