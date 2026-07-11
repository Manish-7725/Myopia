# Graph Report - .  (2026-07-03)

## Corpus Check
- 185 files · ~104,517 words
- Verdict: corpus is large enough that graph structure adds value.

## Summary
- 857 nodes · 1308 edges · 89 communities (69 shown, 20 thin omitted)
- Extraction: 90% EXTRACTED · 10% INFERRED · 0% AMBIGUOUS · INFERRED: 126 edges (avg confidence: 0.51)
- Token cost: 0 input · 0 output

## Community Hubs (Navigation)
- [[_COMMUNITY_Module 0|Module 0]]
- [[_COMMUNITY_Module 1|Module 1]]
- [[_COMMUNITY_Module 2|Module 2]]
- [[_COMMUNITY_Module 3|Module 3]]
- [[_COMMUNITY_Module 4|Module 4]]
- [[_COMMUNITY_Module 5|Module 5]]
- [[_COMMUNITY_Module 6|Module 6]]
- [[_COMMUNITY_Module 7|Module 7]]
- [[_COMMUNITY_Module 8|Module 8]]
- [[_COMMUNITY_Module 9|Module 9]]
- [[_COMMUNITY_Module 10|Module 10]]
- [[_COMMUNITY_Module 11|Module 11]]
- [[_COMMUNITY_Module 12|Module 12]]
- [[_COMMUNITY_Module 13|Module 13]]
- [[_COMMUNITY_Module 14|Module 14]]
- [[_COMMUNITY_Module 15|Module 15]]
- [[_COMMUNITY_Module 16|Module 16]]
- [[_COMMUNITY_Module 17|Module 17]]
- [[_COMMUNITY_Module 18|Module 18]]
- [[_COMMUNITY_Module 19|Module 19]]
- [[_COMMUNITY_Module 20|Module 20]]
- [[_COMMUNITY_Module 21|Module 21]]
- [[_COMMUNITY_Module 22|Module 22]]
- [[_COMMUNITY_Module 23|Module 23]]
- [[_COMMUNITY_Module 24|Module 24]]
- [[_COMMUNITY_Module 25|Module 25]]
- [[_COMMUNITY_Module 26|Module 26]]
- [[_COMMUNITY_Module 27|Module 27]]
- [[_COMMUNITY_Module 28|Module 28]]
- [[_COMMUNITY_Module 29|Module 29]]
- [[_COMMUNITY_Module 30|Module 30]]
- [[_COMMUNITY_Module 31|Module 31]]
- [[_COMMUNITY_Module 32|Module 32]]
- [[_COMMUNITY_Module 33|Module 33]]
- [[_COMMUNITY_Module 34|Module 34]]
- [[_COMMUNITY_Module 35|Module 35]]
- [[_COMMUNITY_Module 36|Module 36]]
- [[_COMMUNITY_Module 37|Module 37]]
- [[_COMMUNITY_Module 38|Module 38]]
- [[_COMMUNITY_Module 39|Module 39]]
- [[_COMMUNITY_Module 40|Module 40]]
- [[_COMMUNITY_Module 41|Module 41]]
- [[_COMMUNITY_Module 42|Module 42]]
- [[_COMMUNITY_Module 43|Module 43]]
- [[_COMMUNITY_Module 44|Module 44]]
- [[_COMMUNITY_Module 45|Module 45]]
- [[_COMMUNITY_Module 46|Module 46]]
- [[_COMMUNITY_Module 47|Module 47]]
- [[_COMMUNITY_Module 48|Module 48]]
- [[_COMMUNITY_Module 49|Module 49]]
- [[_COMMUNITY_Module 50|Module 50]]
- [[_COMMUNITY_Module 51|Module 51]]
- [[_COMMUNITY_Module 52|Module 52]]
- [[_COMMUNITY_Module 53|Module 53]]
- [[_COMMUNITY_Module 54|Module 54]]
- [[_COMMUNITY_Module 55|Module 55]]
- [[_COMMUNITY_Module 56|Module 56]]
- [[_COMMUNITY_Module 57|Module 57]]
- [[_COMMUNITY_Module 59|Module 59]]
- [[_COMMUNITY_Module 60|Module 60]]
- [[_COMMUNITY_Module 86|Module 86]]
- [[_COMMUNITY_Module 87|Module 87]]

## God Nodes (most connected - your core abstractions)
1. `NoFaceFoundError` - 33 edges
2. `FaceRecognitionService` - 32 edges
3. `MultipleFacesFoundError` - 31 edges
4. `Profile` - 24 edges
5. `ClinicalVisit` - 19 edges
6. `validate_student_id()` - 18 edges
7. `CorruptedImageError` - 16 edges
8. `ModelLoadingError` - 16 edges
9. `validate_image_data()` - 16 edges
10. `TestStudentModel` - 16 edges

## Surprising Connections (you probably didn't know these)
- `TestDetectMultipleFacesEndpoint` --uses--> `NoFaceFoundError`  [INFERRED]
  tests/face_recognition/test_views.py → backend/face_recognition/exceptions.py
- `TestEndpointEdgeCases` --uses--> `NoFaceFoundError`  [INFERRED]
  tests/face_recognition/test_views.py → backend/face_recognition/exceptions.py
- `TestIdentifyFaceEndpoint` --uses--> `NoFaceFoundError`  [INFERRED]
  tests/face_recognition/test_views.py → backend/face_recognition/exceptions.py
- `TestRegisterFaceEndpoint` --uses--> `NoFaceFoundError`  [INFERRED]
  tests/face_recognition/test_views.py → backend/face_recognition/exceptions.py
- `TestDetectMultipleFacesEndpoint` --uses--> `MultipleFacesFoundError`  [INFERRED]
  tests/face_recognition/test_views.py → backend/face_recognition/exceptions.py

## Import Cycles
- 1-file cycle: `backend/config/celery.py -> backend/config/celery.py`

## Communities (89 total, 20 thin omitted)

### Community 0 - "Module 0"
Cohesion: 0.05
Nodes (40): auth_service.dart, dart:convert, Exception, ApiService, delete, patch, post, put (+32 more)

### Community 1 - "Module 1"
Cohesion: 0.05
Nodes (36): Animation, AnimationController, dart:io, build, _buildBluetoothEndDrawer, _buildDashboard, _buildDeviceCard, _buildSidebar (+28 more)

### Community 2 - "Module 2"
Cohesion: 0.08
Nodes (25): init(), extractError(), hideError(), showError(), verifyOtp(), AUTH_STORAGE_KEYS, clearClientAuthState(), CONSTANTS (+17 more)

### Community 3 - "Module 3"
Cohesion: 0.09
Nodes (28): can_resend(), EmailOTP, _generate_code(), generate_otp(), Meta, Email OTP model and service for signup verification., Validate an OTP code for the given user.      Returns (success, error_message)., Check if enough time has passed since the last OTP was sent.      Returns (allow (+20 more)

### Community 4 - "Module 4"
Cohesion: 0.10
Nodes (22): detect_multiple_faces(), _get_cached_face_encodings(), _get_face_recognition_service(), identify_face(), Detects all faces in an image and returns their encodings and bounding box data., Validate request content-type is application/json., Get cached or fresh face encodings dictionary.          Caches all registered, register_face() (+14 more)

### Community 5 - "Module 5"
Cohesion: 0.06
Nodes (31): admin_user(), api_client(), authenticated_api_client(), clinician_user(), corrupted_image(), django_db_setup(), large_image(), multiple_students_with_faces() (+23 more)

### Community 6 - "Module 6"
Cohesion: 0.07
Nodes (16): Test valid gender choices., Test valid parental_myopia choices., Test student __str__ method., Test student with face encoding., Test that cache is invalidated when student is saved., Test filtering students by status., Test filtering students with face encodings., Test suite for Student model. (+8 more)

### Community 7 - "Module 7"
Cohesion: 0.11
Nodes (15): validate_student_id(), Test that mixed case student ID passes., Test that 50-character student ID passes., Test that student ID > 50 chars is rejected., Test that empty student ID is rejected., Test that student ID with special characters is rejected., Test that student ID with spaces is rejected., Test that None student ID raises error. (+7 more)

### Community 8 - "Module 8"
Cohesion: 0.09
Nodes (17): Any, Bool, Flutter, AppDelegate, GeneratedPluginRegistrant, +registerWithRegistry, SceneDelegate, RunnerTests (+9 more)

### Community 9 - "Module 9"
Cohesion: 0.08
Nodes (25): dart:async, build, _controllers, _cooldown, createState, dispose, email, _errorMessage (+17 more)

### Community 10 - "Module 10"
Cohesion: 0.12
Nodes (16): Echo, _extract_student_defaults(), generate_csv_response(), _get_val(), _parse_file_to_dataframe(), _process_clinical_sections(), process_student_import(), Data exchange services (Import/Export). (+8 more)

### Community 11 - "Module 11"
Cohesion: 0.12
Nodes (21): _build_submission_response(), form_questions(), Returns summary statistics for the user dashboard., Handles the submission of a new Student and their Baseline Clinical Visit., Handles the submission of a Follow-up Clinical Visit for an existing student., Returns a list of dynamic form questions., submit_followup_form(), submit_student_form() (+13 more)

### Community 12 - "Module 12"
Cohesion: 0.12
Nodes (17): CorruptedImageError, FaceDetectionError, InvalidContentTypeError, ModelLoadingError, Raised when image file is corrupted or invalid., Raised when face recognition models fail to load or initialize., Base class for face detection exceptions., Raised when request content-type is not application/json. (+9 more)

### Community 13 - "Module 13"
Cohesion: 0.11
Nodes (14): AwarenessSafety, ClinicalHistory, ClinicalVisitManager, EnvironmentalFactor, FormQuestion, invalidate_face_encoding_cache(), LifestyleBehavior, Meta (+6 more)

### Community 14 - "Module 14"
Cohesion: 0.14
Nodes (18): apply_followup_status_filters(), Apply follow-up specific status filters using visit dates when appropriate., admin_followup_detail(), admin_followups_list(), admin_form_detail(), admin_form_question_detail(), admin_form_questions(), admin_forms_list() (+10 more)

### Community 15 - "Module 15"
Cohesion: 0.20
Nodes (19): build_visit_detail_payload(), get_student_timeline_data(), Clinical data service helpers., Constructs the timeline of clinical visits for a given student., Serialize a clinical visit with its related section data for detail views., Updates student details and their baseline clinical visit data.     Returns (su, update_student_with_clinical_data(), user_student_detail() (+11 more)

### Community 16 - "Module 16"
Cohesion: 0.10
Nodes (20): build, _buildField, _buildPasswordField, _confirmPasswordController, createState, _decor, dispose, _emailController (+12 more)

### Community 17 - "Module 17"
Cohesion: 0.10
Nodes (11): Test error for corrupted image., Test error when model fails to load., Test that missing student_id is rejected., Test that missing image_data is rejected., Test that non-JSON content type is rejected., Test suite for face registration endpoint., Test successful face registration., Test that invalid student ID is rejected. (+3 more)

### Community 18 - "Module 18"
Cohesion: 0.19
Nodes (13): APIView, UserSerializer, AdvancedClinicalVisitFilter, Meta, IsAdmin, Allows access only to authenticated admin users (is_staff=True), AdvancedQueryBuilderView, AdvancedQueryVisitSerializer (+5 more)

### Community 19 - "Module 19"
Cohesion: 0.15
Nodes (12): FaceRecognitionService, Converts a base64 encoded image string to a numpy array (BGR format for OpenCV)., Extracts a 128-dimensional face encoding from an image using OpenCV SFace., Compares an unknown face image against a dictionary of known encodings., Detects all faces in an image and returns their encodings and bounding box data., Core service for handling face recognition tasks using OpenCV and ONNX models., Matches multiple face encodings against known encodings.                  :par, Placeholder for future liveness detection (e.g., detecting a blink across frames (+4 more)

### Community 20 - "Module 20"
Cohesion: 0.11
Nodes (18): build, _controllerPassword, _controllerUsername, createState, dispose, _errorMessage, _focusNodePassword, _formKey (+10 more)

### Community 21 - "Module 21"
Cohesion: 0.12
Nodes (9): Test suite for face identification endpoint., Test successful face identification., Test when no face matches., Test error when no face is detected., Test error when multiple faces detected., Test error for corrupted image., Test that missing image_data is rejected., Test that invalid base64 is rejected. (+1 more)

### Community 22 - "Module 22"
Cohesion: 0.12
Nodes (9): Test suite for Content-Type header validation., Test that application/json content type passes., Test that application/x-www-form-urlencoded is rejected., Test that multipart/form-data is rejected., Test that text/html is rejected., Test that missing Content-Type header raises error., Test that application/json; charset=utf-8 passes., Test that Content-Type is case-insensitive. (+1 more)

### Community 23 - "Module 23"
Cohesion: 0.20
Nodes (6): Profile, Meta, MyTokenObtainPairSerializer, SignupSerializer, MyTokenObtainPairSerializer, TokenObtainPairSerializer

### Community 24 - "Module 24"
Cohesion: 0.18
Nodes (11): flatten_clinical_visit(), generate_excel_response(), Generates an Excel response from a queryset of ClinicalVisit objects., Flattens a ClinicalVisit object into a dictionary for Excel export., generate_anonymized_export_task(), generate_export_task(), Phase 4.3: Machine Learning Preparation     Exports clinical data stripped of P, Phase 4.1: Automated Notifications     Identify students whose last visit was 6 (+3 more)

### Community 25 - "Module 25"
Cohesion: 0.16
Nodes (6): AuditLoggingMiddleware, BrokenPipeLoggingMiddleware, NoCacheMiddleware, Middleware to catch and log BrokenPipeError with request path., Prevent dashboard and auth pages from being cached by the browser., Phase 4.2: Audit Logging and Compliance     Logs access to sensitive endpoints.

### Community 26 - "Module 26"
Cohesion: 0.16
Nodes (12): _AuthGate, build, main, MyApp, build, ErrorBanner, message, home.dart (+4 more)

### Community 27 - "Module 27"
Cohesion: 0.14
Nodes (8): Test suite for multiple face detection endpoint., Test successful detection of multiple faces., Test when no faces are detected., Test that detection is limited to 10 faces maximum., Test error for corrupted image., Test error when model fails to load., Test that missing image_data is rejected., TestDetectMultipleFacesEndpoint

### Community 28 - "Module 28"
Cohesion: 0.20
Nodes (6): AdminUserCreateSerializer, BaselineVisitSerializer, _create_visit_sections(), FollowupVisitSerializer, Create related clinical sections for a visit from keyed payload., SignupSerializer

### Community 29 - "Module 29"
Cohesion: 0.18
Nodes (11): Home, _HomeState, Login, _LoginState, Signup, _SignupState, Login, Signup (+3 more)

### Community 30 - "Module 30"
Cohesion: 0.18
Nodes (10): background_color, description, display, icons, name, orientation, prefer_related_applications, short_name (+2 more)

### Community 31 - "Module 31"
Cohesion: 0.22
Nodes (5): AppConfig, AccountsConfig, ClinicConfig, CoreConfig, FaceRecognitionConfig

### Community 33 - "Module 33"
Cohesion: 0.29
Nodes (4): generate_student_id(), Clear the face encoding cache when student data changes., Student, Tests for Student model and clinic app functionality.  Tests cover: - Student

### Community 35 - "Module 35"
Cohesion: 0.25
Nodes (5): Integration tests for multiple validators., Test complete validation chain for register endpoint., Test validators with boundary values., Test that validation collects multiple errors properly., TestValidationIntegration

### Community 36 - "Module 36"
Cohesion: 0.29
Nodes (6): invalidate_user_sessions(), Authentication service helpers., Sets access and refresh tokens as HttpOnly cookies in the response., Remove all server-side Django sessions for a specific user., set_auth_cookies(), admin_force_logout()

### Community 37 - "Module 37"
Cohesion: 0.29
Nodes (6): registerPlugins, registrar, package:flutter_blue_plus_web/flutter_blue_plus_web.dart, package:flutter_secure_storage_web/flutter_secure_storage_web.dart, package:flutter_web_plugins/flutter_web_plugins.dart, package:permission_handler_html/permission_handler_html.dart

### Community 38 - "Module 38"
Cohesion: 0.47
Nodes (4): GeneratedPluginRegistrant, String, FlutterEngine, Keep

### Community 39 - "Module 39"
Cohesion: 0.33
Nodes (5): handle_new_rx_page(), __lldb_init_module(), Intercept NOTIFY_DEBUGGER_ABOUT_RX_PAGES and touch the pages., SBDebugger, SBFrame

### Community 40 - "Module 40"
Cohesion: 0.40
Nodes (3): CookieJWTAuthentication, An authentication class that extracts the JWT from a cookie., JWTAuthentication

### Community 41 - "Module 41"
Cohesion: 0.50
Nodes (3): debug_task(), Celery configuration for async task processing.  Configure with environment va, Debug task for testing Celery setup.

### Community 42 - "Module 42"
Cohesion: 0.40
Nodes (4): env_bool(), env_list(), Return a boolean from environment with common truthy strings., Return a cleaned list from a comma-separated environment value.

### Community 43 - "Module 43"
Cohesion: 0.40
Nodes (3): IsRegularUser, Allows access only to authenticated, non-staff users., BasePermission

## Knowledge Gaps
- **140 isolated node(s):** `Migration`, `Migration`, `Migration`, `Meta`, `Migration` (+135 more)
  These have ≤1 connection - possible missing edges or undocumented components.
- **20 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `Student` connect `Module 33` to `Module 4`, `Module 5`, `Module 10`, `Module 11`, `Module 12`, `Module 13`, `Module 14`, `Module 15`, `Module 24`?**
  _High betweenness centrality (0.061) - this node is a cross-community bridge._
- **Why does `FaceDetectionError` connect `Module 12` to `Module 0`, `Module 15`?**
  _High betweenness centrality (0.059) - this node is a cross-community bridge._
- **Why does `NoFaceFoundError` connect `Module 15` to `Module 4`, `Module 12`, `Module 13`, `Module 44`, `Module 17`, `Module 19`, `Module 21`, `Module 23`, `Module 27`, `Module 28`?**
  _High betweenness centrality (0.051) - this node is a cross-community bridge._
- **Are the 21 inferred relationships involving `NoFaceFoundError` (e.g. with `AdminUserCreateSerializer` and `AwarenessSafetySerializer`) actually correct?**
  _`NoFaceFoundError` has 21 INFERRED edges - model-reasoned connections that need verification._
- **Are the 20 inferred relationships involving `FaceRecognitionService` (e.g. with `AdminUserCreateSerializer` and `AwarenessSafetySerializer`) actually correct?**
  _`FaceRecognitionService` has 20 INFERRED edges - model-reasoned connections that need verification._
- **Are the 21 inferred relationships involving `MultipleFacesFoundError` (e.g. with `AdminUserCreateSerializer` and `AwarenessSafetySerializer`) actually correct?**
  _`MultipleFacesFoundError` has 21 INFERRED edges - model-reasoned connections that need verification._
- **Are the 20 inferred relationships involving `Profile` (e.g. with `Meta` and `MyTokenObtainPairSerializer`) actually correct?**
  _`Profile` has 20 INFERRED edges - model-reasoned connections that need verification._