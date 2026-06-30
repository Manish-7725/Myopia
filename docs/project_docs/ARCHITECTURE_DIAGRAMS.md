# System Architecture Diagram

## 1. High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                        FRONTEND (Vanilla JS)                     │
├─────────────────────────────────────────────────────────────────┤
│                                                                   │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐            │
│  │   Login UI   │  │ User Dashboard│  │ Admin Panel  │            │
│  │ (login.html) │  │(user_dash.html)  │(admin_dash.html)         │
│  └──────────────┘  └──────────────┘  └──────────────┘            │
│                                                                   │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐            │
│  │ Signup UI    │  │Clinical Form │  │ Face Capture │            │
│  │(signup.html) │  │(form.html)   │  │(webcam.html) │            │
│  └──────────────┘  └──────────────┘  └──────────────┘            │
│                                                                   │
│  ┌─────────────────────────────────────────────────────────────┐│
│  │              JS Modules (utils, api calls, state)            ││
│  │  - login.js, signup.js, user_dash.js, clinical_form.js      ││
│  │  - face_capture.js, utils.js, centralize.js                 ││
│  └─────────────────────────────────────────────────────────────┘│
│                                                                   │
│         Communicates via HTTP(S) with REST API                   │
│                                                                   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              │ REST API (JSON)
                              │
┌─────────────────────────────────────────────────────────────────┐
│                     DJANGO BACKEND (DRF)                         │
├─────────────────────────────────────────────────────────────────┤
│                                                                   │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │                  API Routes & Views                         │  │
│  │                                                              │  │
│  │  /api/login/          → accounts.views.login_api            │  │
│  │  /api/signup/         → accounts.views.signup_api           │  │
│  │  /api/user/*          → clinic.views.user_*                 │  │
│  │  /api/admin/*         → core.views.admin_*                  │  │
│  │  /api/face/*          → face_recognition.views             │  │
│  │  /api/forms/*         → clinic.views.form_*                 │  │
│  │  /api/export/*        → core.views.Export*View              │  │
│  └────────────────────────────────────────────────────────────┘  │
│                              ↓                                    │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │          Middleware Stack (in order)                        │  │
│  │                                                              │  │
│  │  ┌─────────────────────────────────────────────────────┐   │  │
│  │  │ 1. NoCacheMiddleware (no-cache headers)             │   │  │
│  │  │ 2. AuditLoggingMiddleware (logs all API calls)      │   │  │
│  │  │ 3. BrokenPipeLoggingMiddleware (error logging)      │   │  │
│  │  │ 4. CorsMiddleware (CORS handling)                   │   │  │
│  │  │ 5. SecurityMiddleware (HTTPS redirect, etc.)        │   │  │
│  │  │ 6. SessionMiddleware (session management)           │   │  │
│  │  │ 7. AuthenticationMiddleware (extract user)          │   │  │
│  │  │ 8. HistoryRequestMiddleware (audit trail support)   │   │  │
│  │  └─────────────────────────────────────────────────────┘   │  │
│  └────────────────────────────────────────────────────────────┘  │
│                              ↓                                    │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │           Serializers (Input/Output Validation)             │  │
│  │                                                              │  │
│  │  - MyTokenObtainPairSerializer (login)                      │  │
│  │  - SignupSerializer (registration)                          │  │
│  │  - StudentReadSerializer / StudentWriteSerializer           │  │
│  │  - ClinicalVisitSerializer, BaselineVisitSerializer        │  │
│  │  - Various section serializers (Ocular, Lifestyle, etc.)   │  │
│  └────────────────────────────────────────────────────────────┘  │
│                              ↓                                    │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │            Django ORM Models (10 models)                    │  │
│  │                                                              │  │
│  │  ┌─ User (Django built-in)                                 │  │
│  │  ├─ Profile (1-to-1: approval_status)                      │  │
│  │  ├─ Student (face_encoding, face_image, status)            │  │
│  │  ├─ ClinicalVisit (visit_type, status, history)            │  │
│  │  ├─ LifestyleBehavior (1-to-1 to Visit)                    │  │
│  │  ├─ EnvironmentalFactor (1-to-1 to Visit)                  │  │
│  │  ├─ ClinicalHistory (1-to-1 to Visit)                      │  │
│  │  ├─ AwarenessSafety (1-to-1 to Visit)                      │  │
│  │  ├─ OcularExamination (1-to-1 to Visit)                    │  │
│  │  └─ FormQuestion (dynamic form definitions)                │  │
│  └────────────────────────────────────────────────────────────┘  │
│                              ↓                                    │
│  ┌────────────────────────────────────────────────────────────┐  │
│  │      Business Logic Services                               │  │
│  │                                                              │  │
│  │  - clinic.services: Clinical data helpers                 │  │
│  │  - accounts.services: Auth/session management              │  │
│  │  - face_recognition.engine: Face encoding/matching        │  │
│  │  - clinic.data_exchange: Export/import functions           │  │
│  └────────────────────────────────────────────────────────────┘  │
│                                                                   │
└─────────────────────────────────────────────────────────────────┘
                              │
                              │ SQL Queries
                              │
┌─────────────────────────────────────────────────────────────────┐
│                     PostgreSQL Database                          │
├─────────────────────────────────────────────────────────────────┤
│                                                                   │
│  ┌──────────────────────────────────────────────────────────┐   │
│  │  tables: auth_user, accounts_profile, clinic_student,    │   │
│  │  clinic_clinicalvisit, clinic_lifestyle*, etc.           │   │
│  │                                                           │   │
│  │  indexes: student(gender), student(status),              │   │
│  │  student(created_at), clinicalvisit(visit_date), etc.    │   │
│  │                                                           │   │
│  │  audit tables: django_simple_history tracks changes      │   │
│  └──────────────────────────────────────────────────────────┘   │
│                                                                   │
└─────────────────────────────────────────────────────────────────┘
```

---

## 2. Authentication Flow

```
USER BROWSER                          DJANGO BACKEND                 DB
    │                                      │                          │
    │  1. POST /api/login/                 │                          │
    │    (username, password)────────────→ │                          │
    │                                      │                          │
    │                                      │ 2. Query user            │
    │                                      ├─────────────────────────→│
    │                                      │← User record             │
    │                                      │                          │
    │                                      │ 3. Verify password       │
    │                                      │    + Check is_active     │
    │                                      │                          │
    │                                      │ 4. Create JWT tokens     │
    │                                      │    - access (60 min)     │
    │                                      │    - refresh (1 day)     │
    │                                      │                          │
    │  5. Response + Set-Cookie            │                          │
    │    access_token=<JWT>  ←────────────│                          │
    │    refresh_token=<JWT>  (HttpOnly)   │                          │
    │                                      │                          │
    │  6. Store tokens in cookies          │                          │
    │    (automatic by browser)            │                          │
    │                                      │                          │
    │  7. GET /api/user/students/          │                          │
    │    Cookie: access_token=<JWT>────→  │                          │
    │                                      │                          │
    │                                      │ 8. Extract JWT from      │
    │                                      │    cookie (CookieJWT     │
    │                                      │    Authentication class)  │
    │                                      │                          │
    │                                      │ 9. Validate JWT          │
    │                                      │    Get user from token   │
    │                                      │                          │
    │                                      │ 10. Check permissions    │
    │                                      │     (IsRegularUser)      │
    │                                      │                          │
    │                                      │ 11. Execute view         │
    │                                      │     (query students)     │
    │                                      │                          │
    │  12. Response ← [student data]       │                          │
    │                                      │                          │
```

---

## 3. Clinical Visit Data Flow

```
┌─────────────────┐
│  Clinician UI   │
│  Form with 5    │
│  sections       │
└────────┬────────┘
         │
         │ JSON Payload:
         │ {
         │   "student_id": "STU-...",
         │   "visit_date": "2026-06-04",
         │   "visit_type": "BASELINE",
         │   "ocular": {...},
         │   "lifestyle": {...},
         │   "environment": {...},
         │   "history": {...},
         │   "awareness": {...}
         │ }
         │
         ↓
    POST /api/forms/submit-student/
         │
         ↓
    ┌─────────────────────────────────┐
    │ BaselineVisitSerializer          │
    │ (validates all sections)         │
    └────────────┬────────────────────┘
         │ is_valid()?
         ├→ No: Return 400 errors
         │
         └→ Yes:
            ├─ Create ClinicalVisit
            ├─ Create OcularExamination (1-to-1)
            ├─ Create LifestyleBehavior (1-to-1)
            ├─ Create EnvironmentalFactor (1-to-1)
            ├─ Create ClinicalHistory (1-to-1)
            ├─ Create AwarenessSafety (1-to-1)
            └─ Update Student.next_follow_up_date
                 (current visit_date + 180 days)
                 │
                 ↓
    ┌─────────────────────────────────┐
    │ Audit Trail (simple-history)    │
    │ Records change to:              │
    │ - ClinicalVisit                 │
    │ - Student (next_follow_up_date) │
    └────────────┬────────────────────┘
         │
         ↓ 201 Created
    Response: {
      "message": "Visit submitted",
      "student_id": "STU-...",
      "status": "success"
    }
```

---

## 4. Face Recognition Pipeline

```
┌─────────────────────────────────────────────────────────────┐
│  REGISTER FACE ENDPOINT: POST /api/face/register/           │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  Request: {                                                 │
│    "student_id": "STU-12345678",                           │
│    "image": "data:image/jpeg;base64,/9j/4AAQSkZJR..."      │
│  }                                                           │
│                                                              │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ 1. Validate Input                                    │  │
│  │    - student_id format                              │  │
│  │    - image size (≤5MB)                              │  │
│  │    - image format (JPEG/PNG/WebP)                   │  │
│  │    - base64 encoding valid                          │  │
│  └──────────┬───────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────↓───────────────────────────────────────────┐  │
│  │ 2. FaceRecognitionService.get_face_encoding()       │  │
│  │                                                      │  │
│  │  a) Decode base64 → PIL Image (RGB)                │  │
│  │     → NumPy array → OpenCV BGR format              │  │
│  │                                                      │  │
│  │  b) Initialize models (if not cached):             │  │
│  │     - Load YuNet detector (10MB)                   │  │
│  │     - Load SFace recognizer (5MB)                  │  │
│  │                                                      │  │
│  │  c) Detect faces with YuNet                        │  │
│  │     success, faces = detector.detect(img)          │  │
│  │                                                      │  │
│  │  d) Validate: Exactly 1 face found                 │  │
│  │     ✗ 0 faces → NoFaceFoundError                   │  │
│  │     ✗ 2+ faces → MultipleFacesFoundError           │  │
│  │                                                      │  │
│  │  e) Align face using landmarks                     │  │
│  │     aligned_face = recognizer.alignCrop(img)       │  │
│  │                                                      │  │
│  │  f) Extract 128-d feature                          │  │
│  │     feature = recognizer.feature(aligned_face)     │  │
│  │     → feature[0].tolist()  [128 floats]            │  │
│  │                                                      │  │
│  │  Return: [f1, f2, ..., f128]                        │  │
│  └──────────┬───────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────↓───────────────────────────────────────────┐  │
│  │ 3. Store Encoding in Database                        │  │
│  │                                                      │  │
│  │  student.face_encoding = encoding  # JSONField     │  │
│  │  student.save(update_fields=['face_encoding'])      │  │
│  │                                                      │  │
│  │  Audit trail logged (simple-history)               │  │
│  └──────────┬───────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────↓───────────────────────────────────────────┐  │
│  │ 4. Return Response                                   │  │
│  │                                                      │  │
│  │  HTTP 200:                                          │  │
│  │  {                                                   │  │
│  │    "message": "Face registered successfully."       │  │
│  │  }                                                   │  │
│  └──────────────────────────────────────────────────────┘  │
│                                                              │
└─────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────┐
│  IDENTIFY FACE ENDPOINT: POST /api/face/identify/           │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  Request: {                                                 │
│    "image": "data:image/jpeg;base64,..."                   │
│  }                                                           │
│                                                              │
│  ┌──────────────────────────────────────────────────────┐  │
│  │ 1. Validate Image                                    │  │
│  │    (same as register)                               │  │
│  └──────────┬───────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────↓───────────────────────────────────────────┐  │
│  │ 2. Load Known Encodings from Database                │  │
│  │                                                      │  │
│  │  students_with_faces =                              │  │
│  │    Student.objects.filter(                          │  │
│  │      face_encoding__isnull=False                    │  │
│  │    )                                                 │  │
│  │                                                      │  │
│  │  known_encodings_dict = {                           │  │
│  │    student.student_id: student.face_encoding        │  │
│  │    for student in students_with_faces               │  │
│  │  }                                                   │  │
│  │                                                      │  │
│  │  ⚠️ This queries all students! (N+1 issue potential)│  │
│  └──────────┬───────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────↓───────────────────────────────────────────┐  │
│  │ 3. FaceRecognitionService.compare_faces()           │  │
│  │                                                      │  │
│  │  a) Extract unknown encoding                        │  │
│  │     (same as register step 2)                       │  │
│  │                                                      │  │
│  │  b) For each known_encoding:                        │  │
│  │     ┌────────────────────────────────────────────┐  │  │
│  │     │ known_feature = np.array([...], float32)   │  │  │
│  │     │ unknown_feature = np.array([...], float32) │  │  │
│  │     │                                             │  │  │
│  │     │ score = recognizer.match(                  │  │  │
│  │     │   known_feature, unknown_feature,         │  │  │
│  │     │   cv2.FaceRecognizerSF_FR_COSINE          │  │  │
│  │     │ )  # Returns cosine similarity             │  │  │
│  │     │                                             │  │  │
│  │     │ if score > 0.363 and score > best_score:  │  │  │
│  │     │   best_match_id = student_id              │  │  │
│  │     │   best_match_score = score                │  │  │
│  │     └────────────────────────────────────────────┘  │  │
│  │                                                      │  │
│  │  c) Return best_match_id or None                    │  │
│  │     (if no match found)                             │  │
│  └──────────┬───────────────────────────────────────────┘  │
│             │                                               │
│  ┌──────────↓───────────────────────────────────────────┐  │
│  │ 4. Return Response                                   │  │
│  │                                                      │  │
│  │  If match found:                                    │  │
│  │  HTTP 200: {                                        │  │
│  │    "message": "Match found.",                       │  │
│  │    "student": {                                     │  │
│  │      "student_id": "STU-...",                      │  │
│  │      "name": "John Doe",                            │  │
│  │      "status": "active"                             │  │
│  │    }                                                 │  │
│  │  }                                                   │  │
│  │                                                      │  │
│  │  If no match:                                       │  │
│  │  HTTP 404: {                                        │  │
│  │    "error": "No match found."                       │  │
│  │  }                                                   │  │
│  └──────────────────────────────────────────────────────┘  │
│                                                              │
└─────────────────────────────────────────────────────────────┘

PERFORMANCE PROFILE:
  Register:  150-400ms (detect + encode)
  Identify:  150-400ms (encode) + (N × 1ms) where N = # registered faces
  ⚠️ With 1000 students: +1000ms additional overhead
```

---

## 5. Logging Architecture

```
┌──────────────────────────────┐
│  API Request Middleware      │
├──────────────────────────────┤
│ AuditLoggingMiddleware       │
│  ↓                           │
│  Extracts:                   │
│  - User (username)           │
│  - IP (REMOTE_ADDR)          │
│  - Path (request.path)       │
│  - Method (request.method)   │
│  - Status Code (response)    │
│  ↓                           │
│  Format:                     │
│  "AUDIT: User 'john_doe'     │
│   (IP: 192.168.1.100)        │
│   accessed '/api/user/...'   │
│   via GET - Status 200"      │
│  ↓                           │
└────────┬─────────────────────┘
         │
         ↓ logger.info() to 'audit' logger
         │
     ┌───────────────────────────────────────┐
     │  LOGGING Configuration                │
     │  (backend/config/settings.py)         │
     ├───────────────────────────────────────┤
     │  Root Logger:                         │
     │    Level: WARNING                     │
     │    Handler: console                   │
     │                                       │
     │  Django Logger:                       │
     │    Level: INFO (from env)             │
     │    Handler: console                   │
     │                                       │
     │  Audit Logger ('audit'):              │
     │    Level: INFO                        │
     │    Handlers:                          │
     │    ├─ audit_file (FileHandler)        │
     │    └─ console (StreamHandler)         │
     └───────────┬───────────────────────────┘
                 │
        ┌────────┴────────┐
        ↓                 ↓
    ┌─────────┐       ┌────────────┐
    │ console │       │ audit.log  │
    │ output  │       │ file       │
    └─────────┘       └────────────┘
                          │
                          ↓
                  backend/audit.log
                  (Unbounded growth!)
                  
                  ⚠️ ISSUE: No log rotation
                  📝 Each entry: ~200 bytes
                  📈 100 req/min = 2MB/day
                  📅 1 year ≈ 730GB!
```

---

## 6. Database Model Relationships

```
┌─────────────────────────────────────────────────────────────────┐
│  Django User (auth)                                             │
│  ├─ id (PK)                                                     │
│  ├─ username (unique)                                           │
│  ├─ email (unique)                                              │
│  ├─ is_staff (bool)                                             │
│  └─ is_active (bool)                                            │
└────────┬────────────────────────────────────────────────────────┘
         │ (1-to-1 via OneToOneField)
         │
         ↓
┌─────────────────────────────────────────────────────────────────┐
│  Profile                                                        │
│  ├─ user (OneToOneField → User)                                │
│  └─ approval_status (pending|approved|rejected)                │
└─────────────────────────────────────────────────────────────────┘


┌─────────────────────────────────────────────────────────────────┐
│  Student                                                        │
│  ├─ student_id (unique, auto-generated: STU-{UUID})            │
│  ├─ name, school_name, age, gender                             │
│  ├─ height, weight                                             │
│  ├─ parental_myopia, siblings_myopia, num_siblings             │
│  ├─ status (active|locked|flagged|inactive)                    │
│  ├─ face_encoding (JSONField: [f1...f128])  ← 128-d vector     │
│  ├─ face_image (ImageField: media/student_faces/)              │
│  ├─ next_follow_up_date (calculated)                           │
│  ├─ created_at (timestamp)                                     │
│  └─ history (HistoricalRecords audit trail)                    │
│                                                                 │
│  Indexes:                                                       │
│  ├─ student_id (UNIQUE)                                        │
│  ├─ gender                                                      │
│  ├─ status                                                      │
│  └─ created_at                                                 │
└────────┬────────────────────────────────────────────────────────┘
         │ (1-to-many: Student → ClinicalVisit)
         │
         ↓
┌─────────────────────────────────────────────────────────────────┐
│  ClinicalVisit                                                  │
│  ├─ student (ForeignKey)                                        │
│  ├─ visit_date (date)                                           │
│  ├─ visit_type (BASELINE | FOLLOW_UP)                           │
│  ├─ status (draft|submitted|validated|flagged|locked|invalid)  │
│  ├─ created_by (ForeignKey → User)                             │
│  ├─ dynamic_responses (JSONField: form answers)                │
│  ├─ created_at (timestamp)                                     │
│  ├─ history (HistoricalRecords)                                │
│  └─ Constraint: Only 1 BASELINE per Student (DB-level)         │
│                                                                 │
│  Indexes:                                                       │
│  ├─ visit_date                                                 │
│  ├─ visit_type                                                 │
│  ├─ status                                                      │
│  └─ created_at                                                 │
└────────┬────────────────────────────────────────────────────────┘
         │ (1-to-1: ClinicalVisit → LifestyleBehavior)
         │ (1-to-1: ClinicalVisit → EnvironmentalFactor)
         │ (1-to-1: ClinicalVisit → ClinicalHistory)
         │ (1-to-1: ClinicalVisit → AwarenessSafety)
         │ (1-to-1: ClinicalVisit → OcularExamination)
         │
         ├─→ ┌──────────────────────────────────────────────────┐
         │   │  LifestyleBehavior (1-to-1)                      │
         │   │  ├─ visit (OneToOneField)                        │
         │   │  ├─ outdoor_time, outdoor_duration              │
         │   │  ├─ sun_exposure, near_work_hours               │
         │   │  ├─ screen_time, primary_device                 │
         │   │  └─ reading_distance                             │
         │   └──────────────────────────────────────────────────┘
         │
         ├─→ ┌──────────────────────────────────────────────────┐
         │   │  EnvironmentalFactor (1-to-1)                    │
         │   │  ├─ visit (OneToOneField)                        │
         │   │  ├─ classroom_strength (e.g. '>50')             │
         │   │  └─ [other environmental data]                   │
         │   └──────────────────────────────────────────────────┘
         │
         ├─→ ┌──────────────────────────────────────────────────┐
         │   │  ClinicalHistory (1-to-1)                        │
         │   │  ├─ visit (OneToOneField)                        │
         │   │  └─ [medical history]                            │
         │   └──────────────────────────────────────────────────┘
         │
         ├─→ ┌──────────────────────────────────────────────────┐
         │   │  AwarenessSafety (1-to-1)                        │
         │   │  ├─ visit (OneToOneField)                        │
         │   │  └─ [awareness/safety data]                      │
         │   └──────────────────────────────────────────────────┘
         │
         └─→ ┌──────────────────────────────────────────────────┐
             │  OcularExamination (1-to-1)                       │
             │  ├─ visit (OneToOneField)                        │
             │  ├─ VA_OD, VA_OS (Visual Acuity)                 │
             │  ├─ SE_OD, SE_OS (Spherical Equivalent)          │
             │  ├─ [15+ eye exam fields]                        │
             │  └─ IOD (Intraocular Distance)                   │
             └──────────────────────────────────────────────────┘


┌─────────────────────────────────────────────────────────────────┐
│  FormQuestion (Independent)                                    │
│  ├─ question_text (string)                                     │
│  ├─ question_type (text|choice|radio|etc)                      │
│  ├─ choices (JSONField or TextField)                           │
│  ├─ required (bool)                                            │
│  └─ order (int: display order)                                 │
│                                                                 │
│  Purpose: Dynamic form definitions (used with                  │
│  ClinicalVisit.dynamic_responses)                              │
└─────────────────────────────────────────────────────────────────┘
```

---

## 7. Request/Response Lifecycle

```
1. CLIENT SENDS REQUEST
   POST /api/face/register/
   Cookie: access_token=eyJ0eXAiOiJKV1QiLCJhbGc...
   Content-Type: application/json
   {
     "student_id": "STU-12345678",
     "image": "data:image/jpeg;base64,..."
   }

2. MIDDLEWARE PROCESSING (top to bottom)
   ├─ NoCacheMiddleware
   │  └─ Adds Cache-Control headers
   │
   ├─ AuditLoggingMiddleware
   │  └─ Logs: "User 'john_doe' accessed /api/face/register/ via POST"
   │
   ├─ BrokenPipeLoggingMiddleware
   │  └─ Watches for connection errors
   │
   ├─ CorsMiddleware
   │  └─ Validates origin, allows cookies
   │
   ├─ SecurityMiddleware
   │  └─ Sets security headers
   │
   ├─ SessionMiddleware
   │  └─ Sets up session object
   │
   ├─ AuthenticationMiddleware
   │  └─ Initializes request.user (not used for JWT)
   │
   └─ HistoryRequestMiddleware
      └─ Tracks who made changes (for audit trail)

3. ROUTING
   URL dispatcher matches /api/face/register/
   → backend.apps.face_recognition.views.register_face

4. AUTHENTICATION & PERMISSION CHECK
   CookieJWTAuthentication.authenticate()
   └─ Extracts JWT from access_token cookie
   └─ Validates signature & expiration
   └─ Gets user from token
   
   @permission_classes([IsAuthenticated])
   └─ Checks: request.user is not None and is_authenticated

5. THROTTLING CHECK
   @throttle_classes([ScopedRateThrottle])
   request.throttle_scope = 'face_register'
   └─ Checks: User hasn't exceeded 20/hour limit

6. INPUT SERIALIZATION & VALIDATION
   Request data → Deserialized (not explicitly via serializer)
   validate_image_data(image_data)
   ├─ Size check (≤5MB)
   ├─ Format check (JPEG/PNG/WebP)
   └─ Base64 validation
   
   validate_student_id(student_id)
   ├─ Length check (< 50)
   └─ Alphanumeric check

7. BUSINESS LOGIC
   FaceRecognitionService.get_face_encoding(image_data)
   ├─ Decode base64
   ├─ Load/initialize models (YuNet, SFace)
   ├─ Detect faces (YuNet)
   ├─ Validate single face
   ├─ Align and extract feature (SFace)
   └─ Return [128 floats]
   
   student = Student.objects.get(student_id=student_id)
   student.face_encoding = encoding
   student.save(update_fields=['face_encoding'])
   
   HistoricalRecords captures change:
   └─ django_simple_history records snapshot

8. OUTPUT SERIALIZATION
   Response data (dict) → JSON
   {
     "message": "Face registered successfully."
   }

9. RESPONSE CREATION
   Response(data, status=200)
   ├─ Content-Type: application/json
   ├─ CORS headers (Origin check)
   ├─ Cache-Control headers (from middleware)
   └─ Set-Cookie: [if tokens refreshed]

10. MIDDLEWARE RESPONSE PROCESSING (bottom to top)
    [Same middleware processes response]
    └─ Can modify headers, body

11. BROWSER RECEIVES RESPONSE
    HTTP 200 OK
    Content-Type: application/json
    Cache-Control: no-store, no-cache...
    Vary: Cookie, Authorization
    Access-Control-Allow-Credentials: true
    
    {
      "message": "Face registered successfully."
    }

12. AUDIT LOGGING (asynchronous)
    audit.log entry written:
    "2026-06-04 14:30:45,123 INFO AUDIT: User 
     'john_doe' (IP: 192.168.1.1) accessed 
     '/api/face/register/' via POST - Status 200"
```

---

This architecture provides:
- ✅ Clean separation of concerns
- ✅ Reusable middleware components
- ✅ Flexible serializer validation
- ✅ Comprehensive audit trail
- ⚠️ Synchronous face processing (performance concern at scale)
- ⚠️ No async task queue (blocking operations)

