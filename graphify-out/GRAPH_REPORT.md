# Graph Report - .  (2026-07-20)

## Corpus Check
- 166 files · ~102,034 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 700 nodes · 1111 edges · 68 communities (49 shown, 19 thin omitted)
- Extraction: 88% EXTRACTED · 12% INFERRED · 0% AMBIGUOUS · INFERRED: 137 edges (avg confidence: 0.56)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- Clinic Patient Data Module
- Flutter Bluetooth BLE Service
- Face Recognition Service
- Django Core Services & Tasks
- Django Accounts Module
- Flutter Background Services
- Flutter UI Screens
- Django Core Services & Tasks
- Frontend Common Utilities
- Flutter OTP Screen
- Flutter Signup Screen
- Flutter iOS Native Runner
- Flutter Login Screen
- Django Middlewares
- Flutter UI Screens
- Community 15 (Web Manifest, Web Manifest Background)
- Django Settings & Routing
- Flutter UI Screens
- Django Accounts Module
- Frontend JavaScript Logic
- Django Accounts Module
- Django Settings & Routing
- Django Settings & Routing
- Django Accounts Module
- Clinic Patient Data Module
- Clinic Patient Data Module
- Clinic & Visit Models
- Django Core Services & Tasks
- Face Recognition Service
- Flutter Android Native Config
- Community 30 (Manage, Manage Main)
- Django Accounts Module
- Django Accounts Module
- Django Accounts Module
- Clinic Patient Data Module
- Clinic Patient Data Module
- Clinic Patient Data Module
- Clinic Patient Data Module
- Django Settings & Routing
- Django Settings & Routing
- Community 67 (None Exception)

## God Nodes (most connected - your core abstractions)
1. `FaceRecognitionService` - 32 edges
2. `NoFaceFoundError` - 27 edges
3. `MultipleFacesFoundError` - 26 edges
4. `Profile` - 24 edges
5. `ClinicalVisit` - 19 edges
6. `Student` - 16 edges
7. `IsAdmin` - 15 edges
8. `UserSerializer` - 12 edges
9. `AdvancedClinicalVisitFilter` - 12 edges
10. `update_student_with_clinical_data()` - 12 edges

## Surprising Connections (you probably didn't know these)
- `user_student_visits()` --indirect_call--> `Student`  [INFERRED]
  backend/clinic/views.py → backend/clinic/models.py
- `Meta` --uses--> `Profile`  [INFERRED]
  backend/accounts/serializers.py → backend/accounts/models.py
- `AdminUserCreateSerializer` --uses--> `Profile`  [INFERRED]
  backend/core/serializers.py → backend/accounts/models.py
- `AwarenessSafetySerializer` --uses--> `Profile`  [INFERRED]
  backend/core/serializers.py → backend/accounts/models.py
- `BaselineVisitSerializer` --uses--> `Profile`  [INFERRED]
  backend/core/serializers.py → backend/accounts/models.py

## Import Cycles
- 1-file cycle: `backend/config/celery.py -> backend/config/celery.py`

## Communities (68 total, 19 thin omitted)

### Community 0 - "Clinic Patient Data Module"
Cohesion: 0.05
Nodes (67): _extract_student_defaults(), flatten_clinical_visit(), generate_csv_response(), generate_excel_response(), _get_val(), _parse_file_to_dataframe(), _process_clinical_sections(), process_student_import() (+59 more)

### Community 1 - "Flutter Bluetooth BLE Service"
Cohesion: 0.03
Nodes (74): BluetoothDevice, bool get, dart:io, DeviceSort get, BleConnectionStatus, BleDeviceRecord, BluetoothService, _cancelNotifications (+66 more)

### Community 2 - "Face Recognition Service"
Cohesion: 0.07
Nodes (44): AdminUserCreateSerializer, BaselineVisitSerializer, FormQuestionSerializer, Meta, SignupSerializer, UserSerializer, admin_form_questions(), FaceRecognitionService (+36 more)

### Community 3 - "Django Core Services & Tasks"
Cohesion: 0.06
Nodes (22): APIView, Profile, Meta, MyTokenObtainPairSerializer, TokenObtainPairSerializer, SignupSerializer, UserSerializer, IsAdmin (+14 more)

### Community 4 - "Django Accounts Module"
Cohesion: 0.07
Nodes (32): can_resend(), EmailOTP, _generate_code(), generate_otp(), Meta, Email OTP model and service for signup verification., Validate an OTP code for the given user.      Returns (success, error_message), Check if enough time has passed since the last OTP was sent.      Returns (all (+24 more)

### Community 5 - "Flutter Background Services"
Cohesion: 0.05
Nodes (39): auth_service.dart, dart:convert, ApiService, delete, patch, post, put, _request (+31 more)

### Community 6 - "Flutter UI Screens"
Cohesion: 0.06
Nodes (35): Animation, AnimationController, Duration, _bluetoothPanelOpen, build, _buildBluetoothEndDrawer, _buildDashboard, _buildDeviceCard (+27 more)

### Community 7 - "Django Core Services & Tasks"
Cohesion: 0.09
Nodes (30): _build_submission_response(), form_questions(), Returns summary statistics for the user dashboard., Handles the submission of a new Student and their Baseline Clinical Visit., Handles the submission of a Follow-up Clinical Visit for an existing student., Returns a list of dynamic form questions., submit_followup_form(), submit_student_form() (+22 more)

### Community 8 - "Frontend Common Utilities"
Cohesion: 0.11
Nodes (20): AUTH_STORAGE_KEYS, clearClientAuthState(), CONSTANTS, downloadFile(), failedQueue, getCookie(), getDashboardPathForRole(), getStoredUserRole() (+12 more)

### Community 9 - "Flutter OTP Screen"
Cohesion: 0.08
Nodes (23): dart:async, build, _controllers, _cooldown, createState, dispose, email, _errorMessage (+15 more)

### Community 10 - "Flutter Signup Screen"
Cohesion: 0.10
Nodes (20): build, _buildField, _buildPasswordField, _confirmPasswordController, createState, _decor, dispose, _emailController (+12 more)

### Community 11 - "Flutter iOS Native Runner"
Cohesion: 0.11
Nodes (14): Any, Bool, Flutter, AppDelegate, SceneDelegate, RunnerTests, FlutterAppDelegate, FlutterImplicitEngineBridge (+6 more)

### Community 12 - "Flutter Login Screen"
Cohesion: 0.11
Nodes (18): build, _controllerPassword, _controllerUsername, createState, dispose, _errorMessage, _focusNodePassword, _formKey (+10 more)

### Community 13 - "Django Middlewares"
Cohesion: 0.16
Nodes (6): AuditLoggingMiddleware, BrokenPipeLoggingMiddleware, NoCacheMiddleware, Middleware to catch and log BrokenPipeError with request path., Prevent dashboard and auth pages from being cached by the browser., Phase 4.2: Audit Logging and Compliance     Logs access to sensitive endpoints.

### Community 14 - "Flutter UI Screens"
Cohesion: 0.16
Nodes (12): _AuthGate, build, main, MyApp, build, ErrorBanner, message, home.dart (+4 more)

### Community 15 - "Community 15 (Web Manifest, Web Manifest Background)"
Cohesion: 0.18
Nodes (10): background_color, description, display, icons, name, orientation, prefer_related_applications, short_name (+2 more)

### Community 17 - "Flutter UI Screens"
Cohesion: 0.32
Nodes (8): Login, _LoginState, OtpScreen, _OtpScreenState, Signup, _SignupState, State, StatefulWidget

### Community 18 - "Django Accounts Module"
Cohesion: 0.29
Nodes (6): invalidate_user_sessions(), Authentication service helpers., Sets access and refresh tokens as HttpOnly cookies in the response., Remove all server-side Django sessions for a specific user., set_auth_cookies(), admin_force_logout()

### Community 19 - "Frontend JavaScript Logic"
Cohesion: 0.43
Nodes (4): extractError(), hideError(), showError(), verifyOtp()

### Community 20 - "Django Accounts Module"
Cohesion: 0.40
Nodes (3): CookieJWTAuthentication, An authentication class that extracts the JWT from a cookie., JWTAuthentication

### Community 21 - "Django Settings & Routing"
Cohesion: 0.50
Nodes (3): debug_task(), Celery configuration for async task processing.  Configure with environment va, Debug task for testing Celery setup.

### Community 22 - "Django Settings & Routing"
Cohesion: 0.40
Nodes (4): env_bool(), env_list(), Return a boolean from environment with common truthy strings., Return a cleaned list from a comma-separated environment value.

## Knowledge Gaps
- **194 isolated node(s):** `Migration`, `Migration`, `Migration`, `Meta`, `Migration` (+189 more)
  These have ≤1 connection - possible missing edges or undocumented components.
- **19 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `IsAdmin` connect `Django Core Services & Tasks` to `Clinic Patient Data Module`, `Django Accounts Module`?**
  _High betweenness centrality (0.049) - this node is a cross-community bridge._
- **Why does `FaceRecognitionService` connect `Face Recognition Service` to `Clinic Patient Data Module`, `Django Core Services & Tasks`, `Django Core Services & Tasks`?**
  _High betweenness centrality (0.045) - this node is a cross-community bridge._
- **Why does `SignupSerializer` connect `Face Recognition Service` to `Clinic Patient Data Module`, `Django Core Services & Tasks`, `Django Accounts Module`?**
  _High betweenness centrality (0.040) - this node is a cross-community bridge._
- **Are the 20 inferred relationships involving `FaceRecognitionService` (e.g. with `AdminUserCreateSerializer` and `AwarenessSafetySerializer`) actually correct?**
  _`FaceRecognitionService` has 20 INFERRED edges - model-reasoned connections that need verification._
- **Are the 19 inferred relationships involving `NoFaceFoundError` (e.g. with `AdminUserCreateSerializer` and `AwarenessSafetySerializer`) actually correct?**
  _`NoFaceFoundError` has 19 INFERRED edges - model-reasoned connections that need verification._
- **Are the 19 inferred relationships involving `MultipleFacesFoundError` (e.g. with `AdminUserCreateSerializer` and `AwarenessSafetySerializer`) actually correct?**
  _`MultipleFacesFoundError` has 19 INFERRED edges - model-reasoned connections that need verification._
- **Are the 20 inferred relationships involving `Profile` (e.g. with `Meta` and `MyTokenObtainPairSerializer`) actually correct?**
  _`Profile` has 20 INFERRED edges - model-reasoned connections that need verification._