# Myopia Study Platform � Comprehensive Technical Documentation

> Version: 1.0 (February 20, 2026)  
> Audience: Developers, DevOps, Product, QA, Data, and Security teams  
> Scope: Web (current), planned mobile (iOS/Android), future desktop usage

---

## 1. Executive Summary
The Myopia Study platform is a role-based data collection and analytics system for school-age myopia research. The backend is Django + Django REST Framework (DRF) with SimpleJWT, the frontend is HTML/Bootstrap/Vanilla JS, and PostgreSQL stores research data. This document expands the existing docs with detailed architecture, workflows, data flows, requirements, and operational guidance. It is written to serve as a single source of truth for multi-platform expansion.

## 2. Primary Goals & Use Cases
- **Clinician data entry (web + future mobile):** capture baseline and follow-up visits with structured forms.
- **Admin oversight:** monitor submissions, approve users, export/import datasets, force logouts, reset passwords.
- **Research analytics prep:** provide clean CSV/Excel exports for statistical analysis; ensure single baseline per student.
- **Audit & compliance:** enforce authentication, role-based permissions, and traceability of submissions.
- **Offline tolerance (frontend):** queue mutations client-side when offline and replay when network returns.
- **Multi-platform reach:** extend the same API to React Native/Flutter clients without fragmenting auth logic.

## 3. System Architecture
- **Backend:** Django 6 + DRF; SimpleJWT for token issuance; custom middleware `JWTAuthenticationMiddleware` for cookie-based sliding sessions; PostgreSQL for persistence.
- **Auth:** Dual mode (header Bearer + HttpOnly cookies). Access tokens 30m, refresh 24h. Middleware refreshes tokens opportunistically and invalidates on `last_login` bump.
- **API Layer:** Versionless DRF endpoints (see Section 9) under `/api/`; routers for admin user management.
- **Frontend:** Static HTML served by Django; Bootstrap 5, FontAwesome, Google Fonts; custom JS modules (`utils.js`, `admin_dash.js`, `centralize.js`) with fetch helpers and offline queueing.
- **Static assets:** Managed by WhiteNoise in production; located under `frontend/static/` with hashed manifests.
- **Data storage:** PostgreSQL with relational schema for Students, Clinical Visits, one-to-one assessment tables, dynamic responses JSON, and FormQuestion bank.
- **Exports:** CSV/Excel streaming endpoints for admins; high-performance manager on ClinicalVisit selects related records to minimize queries.
- **Imports:** Admin CSV upload for bulk student ingestion.
- **Deployment:** WSGI (Gunicorn) or ASGI-ready; CORS/CSRF tuned via environment variables; static collected to `staticfiles/`.

## 4. Environments & Configuration
- **Base settings:** `Myopia_Project/settings.py`; `DEBUG` controls cookie `secure` flag and CSRF strictness.
- **Key env vars:** `DB_*`, `ALLOWED_HOSTS`, `CORS_ALLOWED_ORIGINS`, `CSRF_TRUSTED_ORIGINS`, optional `API_BASE_URL` override on frontend.
- **Static/Media:** `STATIC_ROOT` = `staticfiles/`; `MEDIA_ROOT` = `media/`.
- **Session:** `SESSION_COOKIE_AGE = 5400`; sessions not saved on every request.
- **JWT:** See Section 7 for lifecycle; configured in `SIMPLE_JWT` block.

## 5. Roles & Permissions
- **Admin (is_staff=True):** full API access to admin endpoints, user approvals, data exports/imports, force logout, reset passwords.
- **User:** can log in, submit baseline/follow-up forms, view assigned students and timelines, view recent activity.
- **Anonymous:** can access login/signup; all other endpoints require authentication (default DRF `IsAuthenticated`).

## 6. Data Model Overview (high level)
- **Student** (`student_id`, demographics, status). Unique `STU-xxxxxxxx` generator. One baseline visit constraint.
- **ClinicalVisit** (baseline/follow-up, status, created_by, dynamic_responses JSON). One-to-one relations to each assessment section.
- **LifestyleBehavior** (outdoor time, screen time, sleep, diet, posture).
- **EnvironmentalFactor** (school environment, lighting, seating, methodology).
- **ClinicalHistory** (diagnosis, power changes, compliance, refraction values).
- **AwarenessSafety** (awareness, access to care, preventive measures).
- **OcularExamination** (vision, refraction metrics; see full model for fields).
- **FormQuestion** (dynamic question bank for rendering forms).
- **User** (Django auth) with role derived from `is_staff` and used in responses.

## 7. Authentication & Session Model
- **Tokens:** Access (30m) + Refresh (24h) issued by `login_api`; access set in HttpOnly cookie + returned in body; refresh likewise.
- **Sliding session:** `JWTAuthenticationMiddleware` refreshes tokens when <=25m of lifetime remain, rotating cookies on the response.
- **Invalidation:** If `last_login` is newer than token `iat`, middleware forces logout (clears cookies). Admin has `/api/admin/user/<id>/force-logout/` for targeted invalidation.
- **Frontends:**
  - **Web:** Uses cookies (`credentials: include`) and CSRF tokens (sent via `X-CSRFToken` in `makeApiRequest`).
  - **Mobile (planned):** Use `Authorization: Bearer <access>` headers; store tokens in secure storage; call refresh endpoint on 401.
- **CSRF:** `CsrfViewMiddleware` enabled; `CSRF_TRUSTED_ORIGINS` configured via env; SameSite=Lax cookies reduce cross-site risk.

## 8. Security Posture
- Enforce HTTPS in production (set `SESSION_COOKIE_SECURE`, `CSRF_COOKIE_SECURE`).
- Limit CORS to known frontends; credentials allowed for cookie flow.
- Implement token blacklist/rotation for multi-device revocation (recommended future change, see roadmap).
- Input validation via serializers; numeric ranges in models; form uniqueness constraint for baseline.
- Sensitive cookies are HttpOnly; no tokens in localStorage for web.
- Rate-limit login with DRF throttling (`AnonRateThrottle`).

## 9. API Surface (summary)
- **Auth:** `POST /api/login/`, `POST /api/signup/`, `POST /api/auth/logout/`, `GET/PUT /api/user/profile/`, `GET /api/user-status/`.
- **User-facing:** `GET /api/user/overview/`, `GET /api/user/students/`, `GET /api/user/student/<id>/details/`, `GET /api/user/student/<id>/visits/`, `GET /api/user/forms/`, `GET /api/user/recent-activity/`, `GET /api/user/followups/`, `GET /api/forms/questions/`, `POST /api/forms/submit-student/`, `POST /api/forms/submit-followup/`.
- **Admin:** `GET /api/admin/overview/`, `GET /api/admin/recent-activity/`, `GET /api/admin/students/`, `GET /api/admin/student/<id>/`, `GET /api/admin/forms/`, `GET /api/admin/forms/<id>/`, `GET /api/admin/followups/`, `GET /api/admin/followups/<id>/`, `POST /api/admin/user/<id>/reset-password/`, `POST /api/admin/user/<id>/force-logout/`, `GET /api/admin/export/excel/`, `GET /api/admin/export/student/<id>/`, `POST /api/admin/import/students/`; plus router-based `UserViewSet` and `FormQuestionViewSet` with filtering/search/pagination.

## 10. Frontend Architecture & Workflow
- **Pages:** `login.html`, `admin_dash.html`, `user_dash.html` served by Django templates.
- **State:** Lightweight; relies on API responses and DOM updates; `localStorage` holds `userRole` only.
- **Utilities (`utils.js`):** `makeApiRequest` wrapper adds JSON headers, CSRF, offline queueing for mutations, and toast notifications. Includes DOM helpers (safe text set, createEl), debounce, and download helper.
- **Login flow (`login.js`):** POSTs to `/api/login/`; stores role; redirects to admin/user dashboards; uses SweetAlert for UX.
- **Dashboards:** `admin_dash.js` handles section toggling, data fetch, and rendering of cards/tables; CSS in `admin_dash.css` & `dashboard.css`.
- **Offline queue:** Mutations are queued in `localStorage` under `myopia_offline_queue` and replayed when `online` event fires.

## 11. Mobile/Multiplatform Strategy
- **Recommended stack:** React Native (Expo) + TypeScript with generated API client; Flutter alternative acceptable.
- **Auth for mobile:** Store tokens in Keychain/Keystore; use Bearer headers; on 401 attempt refresh then logout.
- **Shared contract:** Generate OpenAPI spec and codegen clients for both web and mobile to avoid drift.
- **Data sync:** Use pagination + �since� filters (future enhancement) to minimize payloads over mobile networks.

## 12. Data Flow (textual)
1. User logs in ? `/api/login/` issues access+refresh; cookies set (web) or tokens returned (mobile).
2. Dashboard load ? multiple GETs: overview, recent activity, students list, forms questions.
3. Form submission ? POST student baseline/follow-up ? creates `Student` (if new), `ClinicalVisit`, and related one-to-one records; dynamic answers stored in `dynamic_responses` JSON.
4. Admin review ? lists/filters data; triggers exports/imports; may reset passwords or force logout users.
5. Exports ? server streams CSV/Excel using `ClinicalVisitManager.get_full_export_data()` to reduce queries.

## 13. Key Workflows
- **User Onboarding:** Signup ? admin approval (if implemented) ? login ? role redirect (admin vs user).
- **Baseline Entry:** User selects student or creates new ? submits baseline form ? backend enforces single baseline constraint ? statuses default to `submitted`.
- **Follow-up Scheduling:** Follow-up visit created with `visit_type=FOLLOW_UP`; due/missed counts shown in admin overview.
- **Password Reset (admin):** `/api/admin/user/<id>/reset-password/` sets a random password and notifies admin to share securely.
- **Force Logout:** Admin endpoint bumps `last_login`/invalidates tokens, middleware clears cookies next request.
- **Import:** Admin uploads CSV ? parsed via `ImportStudentDataView` ? students created/updated.
- **Export:** Admin downloads Excel/CSV; streaming to avoid memory blow-up.

## 14. Validation & Error Handling
- DRF serializers validate required fields and uniqueness; baseline uniqueness enforced at DB level.
- API errors return structured JSON; `makeApiRequest` surfaces `detail`/field errors in toast/SweetAlert.
- Offline queue returns `{status:'queued', offline:true}` to allow optimistic UI.
- Login throttled; invalid creds return 401 with descriptive message.

## 15. Performance Considerations
- **DB:** Use select_related for exports; unique constraint prevents duplicate baseline; pagination on list endpoints.
- **Frontend:** Lighthouse shows Performance 89 (Chrome headless) with opportunities: reduce unused JS, minify JS/CSS, add alt text/contrast fixes.
- **Server response time:** Currently short; keep queries indexed on `student_id`, `visit_date`.
- **Static delivery:** WhiteNoise compressed manifests; cache busting via hashed filenames.

## 16. Accessibility & SEO (web)
- Add `<main>` landmark; ensure heading order; add labels/aria on icon buttons; fix color contrast; add `alt` text to images and meta description on `admin_dash.html`/`user_dash.html`.

## 17. Observability & Logging
- Enable Django logging to file/STDOUT per environment; include request IDs.
- Add audit logs for admin-sensitive actions (force logout, reset password, imports/exports).
- Instrument with Sentry or equivalent for error tracking.

## 18. Testing Strategy
- **Backend:** DRF API tests for auth, baseline uniqueness, role guards, exports/imports; model tests for constraints.
- **Frontend:** Component/DOM tests (e.g., Jest + Testing Library) for form validation and offline queue; Lighthouse CI for perf/accessibility regression.
- **Mobile:** E2E flows with Detox (RN) or integration tests in Flutter.

## 19. Deployment & DevOps
- Collect static (`python manage.py collectstatic`); run migrations; set `DEBUG=False`; configure `ALLOWED_HOSTS`.
- Use Gunicorn (or uvicorn for ASGI) behind Nginx/ALB; enable HTTPS.
- CI suggestions: lint, tests, migrate, collectstatic, build artifacts, deploy; run Lighthouse CI against staging.

## 20. Backup, DR, and Data Governance
- PostgreSQL backups (daily full + WAL archiving); tested restores.
- Exports are PHI-like; store securely and audit access.
- PII minimization: avoid storing unnecessary free text in JWT; keep exports scoped.

## 21. Non-Functional Requirements
- **Availability:** 99.5% for clinic hours; scheduled maintenance communicated.
- **Latency:** API p95 < 500ms intra-region; form submit p95 < 1.5s.
- **Scalability:** Stateless API nodes; DB read replicas if needed for analytics.
- **Security:** OWASP ASVS L1 minimum; CSRF for cookies; secure cookies; strong password policy.

## 22. Local Development Setup
- `pip install -r requirements.txt`; `python manage.py migrate`; `python manage.py runserver`.
- Create superuser for admin; load sample data via `populate_data.py` (if present).
- Frontend lives in `frontend/`; static auto-served in DEBUG.

## 23. API Consumption Patterns (examples)
- **Login (mobile header mode):** `POST /api/login/ {username, password}` ? save `access`, `refresh`; call `GET /api/user/profile/` with `Authorization: Bearer <access>`.
- **Refresh (recommended addition):** add `/api/token/refresh/` using SimpleJWT; rotate refresh and blacklist old.
- **Form submit:** `POST /api/forms/submit-student/` with JSON body; include files via multipart for future attachments.
- **Export:** `GET /api/admin/export/excel/` with admin token; stream to file.

## 24. Roadmap (3�6 months)
- Add SimpleJWT blacklist + refresh rotation and device-level revocation.
- Generate and publish OpenAPI spec; codegen clients for TS and Dart.
- Add pagination/since filters for mobile sync; add caching headers/ETags.
- Improve accessibility per Lighthouse report; add meta descriptions.
- Introduce feature flags for form questions; add versioning to `/api/v1`.
- Add background jobs (Celery) for heavy exports/imports and notifications.

## 25. Risks & Mitigations
- **Token theft:** mitigate with short access lifetime, refresh rotation, device-scoped refresh IDs, and blacklist.
- **Data quality:** enforce required fields; add server-side validation rules; add dedup heuristics for students.
- **Performance regressions:** add profiling in staging and Lighthouse CI.
- **Operational errors:** scripted backups and restore drills; immutable logs for admin actions.

## 26. Glossary
- **Baseline Visit:** first clinical capture for a student; only one allowed.
- **Follow-up Visit:** subsequent visit to track progression.
- **Dynamic Responses:** JSON blob storing answers to dynamically configured questions.
- **Offline Queue:** client-side buffer for pending mutations when network is unavailable.

---

Appendix A: File/Module Map (selected)
- `Myopia_Project/settings.py` � global config, JWT, CORS/CSRF, static.
- `Myopia_Study/api_auth.py` � signup, login, profile, status checks.
- `Myopia_Study/api_admin.py` � admin views, exports/imports, user management.
- `Myopia_Study/api_forms.py` � question retrieval, form submissions.
- `Myopia_Study/api_students.py` � user-facing student/follow-up endpoints.
- `Myopia_Study/middleware.py` � JWT sliding session for cookie auth.
- `Myopia_Study/authentication.py` � cookie JWT authentication class for DRF.
- `frontend/*` � HTML/CSS/JS for login and dashboards; `utils.js` shared helpers.

Appendix B: Testing Checklist (condensed)
- Auth: login (valid/invalid), refresh rotation, force logout behavior.
- Permissions: admin endpoints reject non-staff; user endpoints block anonymous.
- Data: baseline uniqueness, follow-up creation, export/import roundtrip.
- Accessibility: labels/aria, contrast, keyboard nav, meta description present.
- Performance: Lighthouse thresholds (Perf =90, A11y =90, SEO =90 on key pages).

Appendix C: Sample Env Files
```
DEBUG=False
SECRET_KEY=change-me
DB_NAME=myopia_database
DB_USER=myopia_user
DB_PASSWORD=strongpassword
DB_HOST=postgres
DB_PORT=5432
ALLOWED_HOSTS=myopia.example.com
CORS_ALLOWED_ORIGINS=https://app.myopia.example.com,https://admin.myopia.example.com
CSRF_TRUSTED_ORIGINS=https://app.myopia.example.com,https://admin.myopia.example.com
```
