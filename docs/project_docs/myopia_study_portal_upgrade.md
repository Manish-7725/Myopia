# Myopia Study Portal Upgrade Plan


# Implementation Plan: Myopia Study Portal Upgrades

This document outlines a phased implementation strategy for the top architectural improvements and new features identified in the codebase review.

## Phase 1: Core Data Integrity & Developer Experience (High Priority, Low Complexity)

### 1.1 Audit Trails for Clinical Data (`django-simple-history`)
**Objective:** Track every change to clinical records to maintain data provenance.

**Steps:**
1. **Install Library:** `pip install django-simple-history`
2. **Update Settings:**
    * Add `simple_history` to `INSTALLED_APPS` in `Myopia_Project/settings.py`.
    * Add `simple_history.middleware.HistoryRequestMiddleware` to `MIDDLEWARE`.
3. **Update Models:** In `Myopia_Study/models.py`, add `history = HistoricalRecords()` to:
    * `Student`
    * `ClinicalVisit`
    * `LifestyleBehavior`
    * `EnvironmentalFactor`
    * `ClinicalHistory`
    * `AwarenessSafety`
    * `OcularExamination`
4. **Migration:** Run `python manage.py makemigrations` and `python manage.py migrate` to generate the history tables.
5. **Admin Registration:** Update `Myopia_Study/admin.py` to use `SimpleHistoryAdmin` for these models to view changes in the Django admin interface.

**Verification:** Create, modify, and delete a `Student` and a `ClinicalVisit`. Verify that historical records are created in the database and visible in the admin panel.

### 1.2 Automated API Documentation (`drf-spectacular`)
**Objective:** Generate a live Swagger UI for the DRF API to aid frontend development and external integrations.

**Steps:**
1. **Install Library:** `pip install drf-spectacular`
2. **Update Settings:**
    * Add `drf_spectacular` to `INSTALLED_APPS`.
    * Update `REST_FRAMEWORK` settings to set `DEFAULT_SCHEMA_CLASS` to `drf_spectacular.openapi.AutoSchema`.
    * Configure `SPECTACULAR_SETTINGS` for project title, description, and version.
3. **URL Routing:** Update `Myopia_Project/urls.py` to include:
    * `SpectacularAPIView` (for the raw schema)
    * `SpectacularSwaggerView` (for the Swagger UI)
    * `SpectacularRedocView` (optional, for ReDoc UI)

**Verification:** Navigate to the configured Swagger UI URL (e.g., `/api/schema/swagger-ui/`) and verify that all API endpoints are documented correctly.

---

## Phase 2: Performance & Background Processing (Medium Priority, Medium Complexity)

### 2.1 Asynchronous Tasks (`Celery` + `Redis`)
**Objective:** Offload heavy tasks like data exports and automated reminders from the main HTTP request/response cycle.

**Steps:**
1. **Install Dependencies:** `pip install celery redis`
2. **Setup Redis Server:** Install and start a Redis server locally or provision one in the cloud.
3. **Configure Celery:**
    * Create `Myopia_Project/celery.py` to initialize the Celery application.
    * Update `Myopia_Project/__init__.py` to ensure Celery is loaded on startup.
    * Add `CELERY_BROKER_URL` and `CELERY_RESULT_BACKEND` to `settings.py` (and `.env`).
4. **Implement Task:**
    * Create a `tasks.py` file in the `Myopia_Study` app.
    * Move the logic for generating full export data (currently in `ClinicalVisitManager`) or sending reminders into `@shared_task` decorated functions.
5. **Update Views:** Modify the relevant API view to trigger the Celery task (e.g., `task.delay()`) instead of processing it synchronously, returning a 202 Accepted status.

**Verification:** Trigger a data export. Verify that the HTTP response is immediate and that the Celery worker process logs the successful completion of the background task.

---

## Phase 3: User-Facing Analytics & Features (Medium Priority, High Complexity)

### 3.1 Longitudinal Progression Dashboard
**Objective:** Visualize a student's myopia progression (e.g., spherical power, axial length) over time on the frontend.

**Steps:**
1. **Backend Endpoint:** Create a new DRF view (e.g., `/api/students/<id>/progression/`) that returns aggregated and chronological data points for a specific student's baseline and follow-up visits.
2. **Frontend Charting Library:** Integrate a charting library like Chart.js or Recharts into the frontend stack.
3. **UI Implementation:**
    * Update the student details page/modal (`frontend/partials/modal_student_detail.html` and related JS) to fetch the progression data.
    * Render a line chart showing changes in key metrics (e.g., Left Eye vs. Right Eye Spherical Power) across different visit dates.

**Verification:** View a student with multiple clinical visits and confirm the charts render accurately and reflect the data from the API endpoint.

---

## Phase 4: Offline Capabilities (Low Priority, High Complexity)

### 4.1 Progressive Web App (PWA) Offline Mode
**Objective:** Allow clinicians to fill out forms in areas with poor connectivity and sync later.

**Steps:**
1. **Service Worker Registration:** Create and register a service worker (`sw.js`) in the main frontend entry point.
2. **Caching Strategy:** Configure the service worker to cache essential static assets (HTML, CSS, JS, fonts) using a Cache-First strategy.
3. **IndexedDB Integration:** Implement a local database (e.g., using a wrapper like `idb`) to store form drafts when the device is offline.
4. **Background Sync:** Use the Background Sync API (or a manual sync button) to intercept form submissions when offline, save them to IndexedDB, and automatically push them to the Django API when the network connection is restored.

**Verification:** Disconnect the network, fill out a clinical form, submit it, reconnect the network, and verify the data syncs successfully to the backend without errors.

## 1. Project Overview & Current State
The project is a Myopia Study Portal featuring a Django backend (REST APIs) and a vanilla HTML/JS/CSS frontend. The architecture separates the backend (`Myopia_Project`, `Myopia_Study` apps) from the frontend (`frontend/` directory). 

## 2. Identified Areas for Improvement
### Frontend
- **Modularity:** JavaScript files (like `admin_dash.js`) tend to be monolithic. Transitioning to ES6 modules or stricter separation of concerns is needed.
- **Error Handling:** Need centralized error handling and UI notifications (e.g., toast messages). We've already addressed issues like the `renderTable` reference error.
- **State Management:** Need structured state management for complex UI interactions and data flow.

### Backend (Django)
- **API Optimization:** Address potential N+1 query issues in student and clinical data retrieval endpoints.
- **Security:** Ensure robust role-based permission checks on every endpoint (Admin vs. Standard User).
- **Task Management:** Leverage Celery (already present in the project) for background tasks like bulk data processing or email notifications.

## 3. Implementation Plan

### Phase 1: Code Quality, Refactoring & Bug Fixes
- **Phase 1.1: Frontend Bug Fixes & Stabilization**
  - Fix missing function references (e.g., `renderTable` in `admin_dash.js`).
  - Standardize error catching in `fetch` API calls.
- **Phase 1.2: JavaScript Modularization & UI Consistency**
  - Refactor frontend scripts (`admin_dash.js`, `user_dash.js`) to separate API logic from UI rendering.
  - Ensure consistent styling across shared components using `dashboard_shared.css`.

### Phase 2: Feature Enhancements
- **Phase 2.1: Advanced Data Management**
  - Implement server-side pagination, sorting, and advanced filtering for the Student list in the Admin Dashboard.
- **Phase 2.2: Data Export & Reporting**
  - Add backend functionality to export student and clinical progression data to CSV/Excel formats.
- **Phase 2.3: Analytics Dashboard**
  - Integrate visual analytics (e.g., using Chart.js) to display aggregate data like Myopia progression trends and demographic distributions.

### Phase 3: Security, Performance, and Deployment
- **Phase 3.1: Backend Optimization**
  - Optimize Django ORM queries using `select_related` and `prefetch_related`.
  - Implement Redis caching for frequently accessed, read-heavy API endpoints.
- **Phase 3.2: Security Hardening**
  - Review and strictly enforce Django REST Framework permissions and authentication classes.
  - Implement API rate limiting to prevent abuse.
- **Phase 3.3: Finalizing Deployment**
  - Review `deployment_guide.md` and ensure environment variables (`.env.example`) are fully documented.
  - Setup background task workers (Celery/Redis) in the production configuration.

### Phase 4: Advanced Features & Automation (Current Phase)
- **Phase 4.1: Automated Notifications**
  - Implement a periodic Celery task to send reminders for upcoming follow-up visits.
  - Create a model field or logic to track when a student is due for a follow-up.
- **Phase 4.2: Audit Logging and Compliance**
  - Ensure all sensitive data access and modifications are logged to comply with data privacy standards (e.g., expanding `simple_history` features).
- **Phase 4.3: Machine Learning Preparation**
  - Design data pipelines to export anonymized clinical records for training predictive models on myopia progression.