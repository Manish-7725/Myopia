"""
Unit and Integration Tests for Two-Phase Batch Student Import Pipeline.
Tests schema validation, duplicate detection, staging preview, and atomic commits.
"""
import io
from datetime import date
from django.test import TestCase
from django.contrib.auth.models import User
from django.urls import reverse
from rest_framework import status
from rest_framework.test import APITestCase
from backend.accounts.models import Profile
from backend.clinic.models import Student
from backend.clinic.data_exchange import process_student_import


class StudentBatchImportTests(TestCase):
    """Tests for the Two-Phase Student Import Engine."""

    def setUp(self):
        self.user = User.objects.create_user(
            username='admin_tester',
            email='admin@clinic.org',
            password='Password123!',
            is_staff=True
        )

    def _create_mock_file(self, content: str, filename: str = "students.csv"):
        """Helper to create an in-memory file object simulating an upload."""
        file_obj = io.BytesIO(content.strip().encode('utf-8'))
        file_obj.name = filename
        return file_obj

    # -------------------------------------------------------------------------
    # Phase 1: Validation & Staging Tests (preview=True)
    # -------------------------------------------------------------------------

    def test_preview_valid_csv_passes_staging(self):
        """Valid spreadsheet returns clean preview stats with can_commit=True."""
        csv_content = """
        name,age,gender,school
        Alice Smith,10,Female,Lincoln School
        Bob Jones,12,Male,Lincoln School
        """
        file_obj = self._create_mock_file(csv_content)
        result = process_student_import(file_obj, self.user, preview=True)

        self.assertTrue(result["preview"])
        summary = result["summary"]
        self.assertEqual(summary["total_rows"], 2)
        self.assertEqual(summary["new_count"], 2)
        self.assertEqual(summary["update_count"], 0)
        self.assertEqual(summary["error_count"], 0)
        self.assertTrue(summary["can_commit"])

    def test_preview_flags_invalid_age_and_missing_name(self):
        """Catches age outside pediatric boundaries (3-25) and missing names."""
        csv_content = """
        name,age,gender
        ,10,Female
        Charlie Brown,45,Male
        Daisy Miller,not_an_age,Female
        """
        file_obj = self._create_mock_file(csv_content)
        result = process_student_import(file_obj, self.user, preview=True)

        summary = result["summary"]
        self.assertEqual(summary["total_rows"], 3)
        self.assertEqual(summary["error_count"], 3)
        self.assertFalse(summary["can_commit"])

        # Verify error reasons attached to rows
        rows = result["data"]
        self.assertIn("Student name is required.", rows[0]["__errors"])
        self.assertTrue(any("outside the pediatric study range" in err for err in rows[1]["__errors"]))
        self.assertIn("Valid age (integer) is required.", rows[2]["__errors"])

    def test_preview_detects_existing_database_duplicates(self):
        """Matches existing student_id in the database and tags row as 'update'."""
        Student.objects.create(
            student_id="STU-EXISTING",
            name="Existing Student",
            age=9,
            gender="Female"
        )

        csv_content = """
        student_id,name,age,gender
        STU-EXISTING,Existing Student Updated,10,Female
        STU-NEW001,Brand New Student,11,Male
        """
        file_obj = self._create_mock_file(csv_content)
        result = process_student_import(file_obj, self.user, preview=True)

        summary = result["summary"]
        self.assertEqual(summary["new_count"], 1)
        self.assertEqual(summary["update_count"], 1)
        self.assertEqual(summary["error_count"], 0)
        self.assertTrue(summary["can_commit"])

        # Check status tags
        self.assertEqual(result["data"][0]["__status"], "update")
        self.assertEqual(result["data"][1]["__status"], "create")

    def test_preview_detects_in_file_duplicate_ids(self):
        """Catches identical student_ids repeated within the uploaded file."""
        csv_content = """
        student_id,name,age,gender
        STU-DUP999,First Entry,10,Male
        STU-DUP999,Second Entry,11,Male
        """
        file_obj = self._create_mock_file(csv_content)
        result = process_student_import(file_obj, self.user, preview=True)

        summary = result["summary"]
        self.assertEqual(summary["error_count"], 1)
        self.assertIn("Duplicate Student ID 'STU-DUP999'", result["data"][1]["__errors"][0])

    # -------------------------------------------------------------------------
    # Phase 2: Confirmation / Atomic Commit Tests (preview=False)
    # -------------------------------------------------------------------------

    def test_commit_valid_csv_writes_to_database(self):
        """Commit writes all valid rows to the database and returns counts."""
        csv_content = """
        name,age,gender,school
        Emma Watson,11,Female,Hogwarts
        Harry Potter,11,Male,Hogwarts
        """
        file_obj = self._create_mock_file(csv_content)
        result = process_student_import(file_obj, self.user, preview=False)

        self.assertEqual(result["created"], 2)
        self.assertEqual(Student.objects.filter(school_name="Hogwarts").count(), 2)

    def test_commit_rejects_dirty_batch_without_partial_writes(self):
        """If any row has errors, the entire batch is rejected with an atomic rollback."""
        initial_student_count = Student.objects.count()

        csv_content = """
        name,age,gender
        Valid Child,10,Male
        Invalid Child,99,Male
        """
        file_obj = self._create_mock_file(csv_content)

        with self.assertRaises(ValueError) as ctx:
            process_student_import(file_obj, self.user, preview=False)

        self.assertIn("Cannot import: File contains 1 validation error", str(ctx.exception))
        # Verify complete atomic rollback (no partial creation of 'Valid Child')
        self.assertEqual(Student.objects.count(), initial_student_count)

    def test_import_recognizes_synonymous_ocular_headers(self):
        """Verifies alternative headers like 'axial_re' and 'sphere_re' are mapped correctly."""
        from backend.clinic.models import ClinicalVisit
        csv_content = """
        name,age,gender,axial_re,axial_le,sphere_re,sphere_le
        Lucas Silva,11,Male,23.45,23.50,-2.25,-2.50
        """
        file_obj = self._create_mock_file(csv_content)
        result = process_student_import(file_obj, self.user, preview=False)
        self.assertEqual(result["created"], 1)
        student = Student.objects.get(name="Lucas Silva")
        baseline_visit = ClinicalVisit.objects.filter(student=student, visit_type="BASELINE").first()
        self.assertIsNotNone(baseline_visit)
        # Access property without parentheses
        exam = baseline_visit.get_ocular_exam
        self.assertIsNotNone(exam)
        self.assertEqual(exam.axial_length_right_eye, "23.45")
        self.assertEqual(exam.axial_length_left_eye, "23.5")
        self.assertEqual(exam.spherical_power_right_eye, "-2.25")
        self.assertEqual(exam.spherical_power_left_eye, "-2.5")


class StudentDetailApiContractTests(APITestCase):
    """Regression tests for mobile/shared student cohort and detail API endpoints."""

    def setUp(self):
        self.regular_user = User.objects.create_user(
            username="clinician_user",
            email="clinician@clinic.org",
            password="Password123!",
            is_staff=False,
        )
        self.admin_user = User.objects.create_user(
            username="clinician_admin",
            email="admin@clinic.org",
            password="Password123!",
            is_staff=True,
        )
        self.student = Student.objects.create(
            student_id="STU-2026-0101",
            name="Meera Nair",
            age=10,
            gender="Female",
            school_name="Lotus Public School",
            height=138.5,
            weight=32.0,
            parental_myopia="Both",
            next_follow_up_date=date(2027, 5, 1),
        )

    def test_student_detail_exposes_demographics_to_clinicians_and_admins(self):
        """user-student-detail exposes full demographics expected by mobile StudentDetail."""
        detail_url = reverse("user-student-detail", kwargs={"student_id": self.student.student_id})
        list_url = reverse("user-students")

        for user in (self.regular_user, self.admin_user):
            self.client.force_authenticate(user=user)
            list_resp = self.client.get(list_url)
            self.assertEqual(list_resp.status_code, status.HTTP_200_OK)

            detail_resp = self.client.get(detail_url)
            self.assertEqual(detail_resp.status_code, status.HTTP_200_OK)
            self.assertEqual(detail_resp.data["height"], 138.5)
            self.assertEqual(detail_resp.data["weight"], 32.0)
            self.assertEqual(detail_resp.data["parental_myopia"], "Both")
            self.assertEqual(detail_resp.data["next_follow_up_date"], "2027-05-01")
            self.assertIn("timeline", detail_resp.data)


class EndToEndFieldScreeningWorkflowTests(APITestCase):
    """Tier 6 E2E backend workflow: login -> baseline -> search -> detail -> followup -> refresh -> logout."""

    def setUp(self):
        self.password = "FieldPass123!"
        self.user = User.objects.create_user(
            username="field_clinician",
            email="field@clinic.org",
            password=self.password,
            is_active=True,
        )
        Profile.objects.create(user=self.user, email_verified=True)

    def test_complete_field_screening_lifecycle(self):
        # 1. Authenticate and capture JWT access & refresh tokens
        login_resp = self.client.post(
            reverse("api-login"),
            {"username": "field_clinician", "password": self.password},
            format="json",
        )
        self.assertEqual(login_resp.status_code, status.HTTP_200_OK)
        access = login_resp.data["access"]
        refresh = login_resp.data["refresh"]
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {access}")

        # 2. Verify initial empty overview
        overview_before = self.client.get(reverse("user-overview"))
        self.assertEqual(overview_before.status_code, status.HTTP_200_OK)
        self.assertEqual(overview_before.data["total_students"], 0)
        self.assertEqual(overview_before.data["total_visits"], 0)

        # 3. Enroll student via 5-stage Baseline intake
        baseline_resp = self.client.post(
            reverse("submit-student"),
            {
                "name": "Aarav Sharma",
                "age": 10,
                "gender": "Male",
                "school_name": "City High",
                "height": 140.0,
                "weight": 34.0,
                "parental_myopia": "Father",
                "ocular": {
                    "uncorrectedvisual_acuity_right_eye": "6/12",
                    "uncorrectedvisual_acuity_left_eye": "6/9",
                    "spherical_power_right_eye": "-1.25",
                    "spherical_power_left_eye": "-1.00",
                    "axial_length_right_eye": "23.40",
                    "axial_length_left_eye": "23.25",
                },
                "lifestyle": {"outdoor_duration": "1-2 hrs", "screen_time": "1-3 hrs"},
                "environment": {"lighting": "Adequate", "school_type": "Urban"},
                "history": {"diagnosed_earlier": False, "compliance": "Always"},
                "awareness": {"aware_eye_strain": True, "access_to_vision_care": True},
            },
            format="json",
        )
        self.assertEqual(baseline_resp.status_code, status.HTTP_201_CREATED)
        student_id = baseline_resp.data["student_id"]
        self.assertTrue(student_id)

        # 4. Search student directory and verify student shows up
        cohort_resp = self.client.get(reverse("user-students"), {"search": "Aarav"})
        self.assertEqual(cohort_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(cohort_resp.data["count"], 1)
        self.assertEqual(cohort_resp.data["results"][0]["student_id"], student_id)

        # 5. Fetch detailed clinical timeline (1 BASELINE visit)
        detail_url = reverse("user-student-detail", kwargs={"student_id": student_id})
        detail_after_baseline = self.client.get(detail_url)
        self.assertEqual(detail_after_baseline.status_code, status.HTTP_200_OK)
        self.assertEqual(detail_after_baseline.data["height"], 140.0)
        self.assertEqual(detail_after_baseline.data["parental_myopia"], "Father")
        self.assertEqual(len(detail_after_baseline.data["timeline"]), 1)
        self.assertEqual(detail_after_baseline.data["timeline"][0]["visit_type"], "BASELINE")

        # 6. Record longitudinal follow-up visit
        followup_resp = self.client.post(
            reverse("submit-followup"),
            {
                "student_id": student_id,
                "ocular": {
                    "uncorrectedvisual_acuity_right_eye": "6/18",
                    "uncorrectedvisual_acuity_left_eye": "6/12",
                    "spherical_power_right_eye": "-1.75",
                    "spherical_power_left_eye": "-1.50",
                    "axial_length_right_eye": "23.65",
                    "axial_length_left_eye": "23.50",
                },
                "lifestyle": {"outdoor_duration": "<1 hr", "screen_time": ">3 hrs"},
                "history": {"power_changed_last_3yrs": True, "compliance": "Always"},
                "awareness": {"aware_eye_strain": True, "access_to_vision_care": True},
                "environment": {"lighting": "Adequate"},
            },
            format="json",
        )
        self.assertEqual(followup_resp.status_code, status.HTTP_201_CREATED)

        # 7. Verify timeline & overview reflect longitudinal follow-up
        detail_after_followup = self.client.get(detail_url)
        self.assertEqual(detail_after_followup.status_code, status.HTTP_200_OK)
        self.assertEqual(len(detail_after_followup.data["timeline"]), 2)
        visit_types = {v["visit_type"] for v in detail_after_followup.data["timeline"]}
        self.assertEqual(visit_types, {"BASELINE", "FOLLOW_UP"})

        overview_after = self.client.get(reverse("user-overview"))
        self.assertEqual(overview_after.status_code, status.HTTP_200_OK)
        self.assertEqual(overview_after.data["total_students"], 1)
        self.assertEqual(overview_after.data["total_visits"], 2)
        self.assertEqual(overview_after.data["followup_count"], 1)

        # 8. Rotate refresh token, confirm old refresh is blacklisted, and logout cleanly
        self.client.credentials()
        refresh_resp = self.client.post(
            reverse("api-token-refresh"),
            {"refresh": refresh},
            format="json",
        )
        self.assertEqual(refresh_resp.status_code, status.HTTP_200_OK)
        rotated_refresh = refresh_resp.data["refresh"]

        reused_old_refresh = self.client.post(
            reverse("api-token-refresh"),
            {"refresh": refresh},
            format="json",
        )
        self.assertEqual(reused_old_refresh.status_code, status.HTTP_401_UNAUTHORIZED)

        logout_resp = self.client.post(
            reverse("api-logout"),
            {"refresh": rotated_refresh},
            format="json",
        )
        self.assertEqual(logout_resp.status_code, status.HTTP_200_OK)


class UserDashboardRegressionTests(APITestCase):
    """Regression tests for User Dashboard template, profile hydration, and search endpoints."""

    def setUp(self):
        self.user = User.objects.create_user(
            username="field_nurse",
            email="nurse@clinic.org",
            password="StrongPass123!",
            is_active=True,
        )
        Profile.objects.create(user=self.user, email_verified=True)
        self.student_a = Student.objects.create(
            student_id="STU-2026-0201",
            name="Rohan Verma",
            age=9,
            gender="Male",
            school_name="Central School",
        )
        self.student_b = Student.objects.create(
            student_id="STU-2026-0202",
            name="Ananya Patel",
            age=11,
            gender="Female",
            school_name="Green Valley",
        )

    def test_user_dashboard_template_exposes_notifications_and_current_password(self):
        response = self.client.get(reverse("user_dashboard"))
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertContains(response, 'id="userNotificationsDropdown"')
        self.assertContains(response, 'id="userNotificationBadge"')
        self.assertContains(response, 'id="profileCurrentPassword"')
        self.assertContains(response, 'user_dash.js?v=20261127-1')
        self.assertNotContains(response, '/static/images/default-avatar.png')

    def test_user_profile_and_search_endpoints_return_filtered_results(self):
        self.client.force_authenticate(user=self.user)

        profile_resp = self.client.get(reverse("user-profile"))
        self.assertEqual(profile_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(profile_resp.data["username"], "field_nurse")
        self.assertEqual(profile_resp.data["role"], "user")

        search_resp = self.client.get(reverse("user-students"), {"search": "Ananya"})
        self.assertEqual(search_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(search_resp.data["count"], 1)
        self.assertEqual(search_resp.data["results"][0]["student_id"], "STU-2026-0202")


class AdminDashboardRegressionTests(APITestCase):
    """Regression tests for live admin overview KPI metrics and non-hardcoded admin template."""

    def setUp(self):
        from django.utils.timezone import now, timedelta
        from backend.clinic.models import ClinicalVisit, OcularExamination, LifestyleBehavior

        self.admin = User.objects.create_user(
            username="admin_kpi",
            email="admin_kpi@clinic.org",
            password="StrongPass123!",
            is_staff=True,
            is_active=True,
        )
        Profile.objects.create(user=self.admin, email_verified=True)

        pending = User.objects.create_user(
            username="pending_doc",
            email="pending@clinic.org",
            password="StrongPass123!",
            is_active=False,
        )
        Profile.objects.create(user=pending, email_verified=False)

        self.flagged_student = Student.objects.create(
            student_id="STU-2026-0301",
            name="Kabir Sen",
            age=10,
            gender="Male",
            status="flagged",
        )
        today = now().date()
        self.visit_baseline = ClinicalVisit.objects.create(
            student=self.flagged_student,
            visit_date=today,
            visit_type="BASELINE",
            status="flagged",
            created_by=self.admin,
        )
        OcularExamination.objects.create(visit=self.visit_baseline, spherical_power_right_eye="-1.50")
        LifestyleBehavior.objects.create(visit=self.visit_baseline, outdoor_duration="1-2 hrs")

        self.visit_followup_due = ClinicalVisit.objects.create(
            student=self.flagged_student,
            visit_date=today + timedelta(days=2),
            visit_type="FOLLOW_UP",
            status="submitted",
            created_by=self.admin,
        )

    def test_admin_overview_computes_live_kpis_and_completeness(self):
        self.client.force_authenticate(user=self.admin)
        resp = self.client.get("/api/admin/overview/")
        self.assertEqual(resp.status_code, status.HTTP_200_OK)
        self.assertEqual(resp.data["total_students"], 1)
        self.assertEqual(resp.data["flagged_records"], 2)  # 1 flagged student + 1 flagged visit
        self.assertEqual(resp.data["pending_users"], 1)
        self.assertEqual(resp.data["due_this_week"], 1)
        self.assertEqual(resp.data["followups_due"], 1)
        # 2 visits * 5 sections = 10 possible; 2 populated sections -> 20%
        self.assertEqual(resp.data["data_completeness"], 20)

    def test_admin_dashboard_template_removes_hardcoded_metrics_and_wires_controls(self):
        response = self.client.get(reverse("admin_dashboard"))
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        for element_id in (
            'id="flaggedRecords"',
            'id="dataCompleteness"',
            'id="followupsDue"',
            'id="adminNotificationBadge"',
            'id="btnViewSchedule"',
            'data-action="openPreferences"',
            'id="profileCurrentPassword"',
            'id="exportDatasetType"',
            'ml-ready',
            'admin_dash.js?v=20261127-1',
        ):
            self.assertContains(response, element_id)
        self.assertNotContains(response, 'Lena Kaur')
        self.assertNotContains(response, 'Mohit Rao')

    def test_ml_ready_and_section_filtered_exports(self):
        """Export endpoints honor section filters, date filters, and PII stripping for ML-ready datasets."""
        import os
        import csv
        from django.conf import settings

        self.client.force_authenticate(user=self.admin)

        download_prefix = "/api/admin/exports/download/"

        def _disk_path(result_url):
            self.assertTrue(result_url.startswith(download_prefix))
            return os.path.join(settings.MEDIA_ROOT, "exports", result_url[len(download_prefix):])

        # Standard export restricted strictly to Section F (Ocular) -> excludes Demographics PII/Name
        std_resp = self.client.get(reverse("export-excel"), {"format": "csv", "sections": "F"})
        self.assertEqual(std_resp.status_code, status.HTTP_202_ACCEPTED)
        full_path = _disk_path(std_resp.data["result"])
        self.addCleanup(lambda p=full_path: os.path.exists(p) and os.remove(p))

        with open(full_path, newline="", encoding="utf-8") as f:
            rows = list(csv.reader(f))
        self.assertIn("Spherical_Power_RE", rows[0])
        self.assertNotIn("Name", rows[0])
        self.assertNotIn("Student_ID", rows[0])

        # Verify ?format=excel also works and sizes/formats Visit_Date cleanly (avoiding '########')
        xlsx_resp = self.client.get(reverse("export-excel"), {"format": "excel", "sections": "A,F"})
        self.assertEqual(xlsx_resp.status_code, status.HTTP_202_ACCEPTED)
        xlsx_full = _disk_path(xlsx_resp.data["result"])
        self.addCleanup(lambda p=xlsx_full: os.path.exists(p) and os.remove(p))

        from openpyxl import load_workbook
        from openpyxl.utils import get_column_letter
        wb = load_workbook(xlsx_full)
        ws = wb.active
        xlsx_headers = [cell.value for cell in ws[1]]
        visit_date_col = xlsx_headers.index("Visit_Date") + 1
        self.assertGreaterEqual(
            ws.column_dimensions[get_column_letter(visit_date_col)].width,
            16,
        )
        self.assertEqual(ws.cell(row=2, column=visit_date_col).number_format, "yyyy-mm-dd")
        self.assertIsNotNone(ws.cell(row=2, column=visit_date_col).value)
        wb.close()

        # ML-ready export with Section A + F -> includes Age/Gender & Ocular but strips Student_ID/Name/School
        ml_resp = self.client.get(reverse("export-ml-ready"), {"format": "csv", "sections": "A,F"})
        self.assertEqual(ml_resp.status_code, status.HTTP_202_ACCEPTED)
        ml_full = _disk_path(ml_resp.data["result"])
        self.addCleanup(lambda p=ml_full: os.path.exists(p) and os.remove(p))

        with open(ml_full, newline="", encoding="utf-8") as f:
            ml_rows = list(csv.reader(f))
        self.assertEqual(ml_rows[0][0], "anonymized_id")
        self.assertIn("Age", ml_rows[0])
        self.assertIn("Spherical_Power_RE", ml_rows[0])
        self.assertNotIn("Student_ID", ml_rows[0])
        self.assertNotIn("Name", ml_rows[0])
        self.assertNotIn("School", ml_rows[0])
        self.assertEqual(len(ml_rows), 3)  # header + 2 visits
        self.assertNotIn("Kabir Sen", ",".join(ml_rows[1]))

        # Authenticated admin download succeeds
        dl_resp = self.client.get(std_resp.data["result"])
        self.assertEqual(dl_resp.status_code, status.HTTP_200_OK)
        self.assertIn("attachment", dl_resp["Content-Disposition"])
        dl_bytes = b"".join(dl_resp.streaming_content)
        self.assertIn(b"Spherical_Power_RE", dl_bytes)

        # Path traversal attempts are rejected
        for bad_path in ("../../config/settings.py", "..%2F..%2Fconfig%2Fsettings.py"):
            traversal_resp = self.client.get(f"{download_prefix}{bad_path}")
            self.assertEqual(traversal_resp.status_code, status.HTTP_404_NOT_FOUND)

        # Unauthenticated download is rejected
        self.client.force_authenticate(user=None)
        unauth_resp = self.client.get(std_resp.data["result"])
        self.assertEqual(unauth_resp.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_followup_submission_persists_dynamic_responses(self):
        """FollowupVisitSerializer persists dynamic_responses onto the ClinicalVisit record."""
        from backend.clinic.models import ClinicalVisit

        self.client.force_authenticate(user=self.admin)
        resp = self.client.post(
            reverse("submit-followup"),
            {
                "student_id": self.flagged_student.student_id,
                "ocular": {"spherical_power_right_eye": "-2.00"},
                "dynamic_responses": {"Outdoors >2h Daily": "No"},
            },
            format="json",
        )
        self.assertEqual(resp.status_code, status.HTTP_201_CREATED)
        latest_followup = (
            ClinicalVisit.objects.filter(
                student=self.flagged_student, visit_type="FOLLOW_UP"
            )
            .order_by("-created_at", "-id")
            .first()
        )
        self.assertIsNotNone(latest_followup)
        self.assertEqual(latest_followup.dynamic_responses, {"Outdoors >2h Daily": "No"})

    def test_import_skips_descriptive_subheader_and_maps_clinical_columns(self):
        """Descriptive Row-2 sub-headers (e.g. 'Age at first visit') are skipped while genuine invalid ages still error."""
        from datetime import date
        from django.core.files.uploadedfile import SimpleUploadedFile

        self.client.force_authenticate(user=self.admin)

        csv_bytes = (
            'S.No.,STUDENT NAME,STUDYYEAR,AGE,GENDER,VISION(OD) -UCVA,VISION(OS) UCVA,'
            'VISION(OD) -BCVA,VISION(OS) BCVA,AL(OD),AL(OS),CT(OD),CT(OS),SPORT_HR,STUDY_HR,SCREEN_HR,'
            'MOMMY,DADMY,,Date of Examination\n'
            'Serial Number,Name of the Student,Standard,"Age at first visit\n\n",Gender,'
            'UncorrectedVisual Acuity-(Right Eye),UncorrectedVisual Acuity-(Left Eye),'
            'Best Corrected Visual Acuity-(Right Eye),Best Corrected Visual Acuity-(Left Eye),'
            'Average of Axial Length (mm)- Right Eye,Average of Axial Length (mm)- Left Eye,'
            'Corneal Thickness (mm)- Right Eye,Corneal Thickness (mm)- Left Eye,'
            'Sports,Study,Screen,Mother,Father,,Date of Eye Checkup\n'
            '1,Prince Malviya,IV,9,M,6//6,6//6,6//6,6//6,Denied,Denied,Denied,Denied,4,2,2,0,0,,2025-11-11\n'
            '3,Prince Two,IV,11,F,6//6,6//6,6//6,6//6,22.42,22.6,601.87,615.62,4,2,1,1,1,,2025-11-11\n'
        ).encode("utf-8")

        preview_resp = self.client.post(
            reverse("import-students"),
            {
                "file": SimpleUploadedFile("cohort.csv", csv_bytes, content_type="text/csv"),
                "preview": "true",
            },
            format="multipart",
        )
        self.assertEqual(preview_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(preview_resp.data["summary"]["total_rows"], 2)
        self.assertEqual(preview_resp.data["summary"]["new_count"], 2)
        self.assertEqual(preview_resp.data["summary"]["error_count"], 0)
        self.assertTrue(preview_resp.data["summary"]["can_commit"])

        commit_resp = self.client.post(
            reverse("import-students"),
            {"file": SimpleUploadedFile("cohort.csv", csv_bytes, content_type="text/csv")},
            format="multipart",
        )
        self.assertEqual(commit_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(commit_resp.data["created"], 2)

        student = Student.objects.get(name="Prince Two")
        self.assertEqual(student.age, 11)
        self.assertEqual(student.gender, "Female")
        self.assertEqual(student.parental_myopia, "Both")
        visit = student.clinicalvisit_set.first()
        self.assertEqual(visit.visit_date, date(2025, 11, 11))
        self.assertEqual(visit.get_ocular_exam.axial_length_right_eye, "22.42")
        self.assertEqual(visit.get_ocular_exam.central_corneal_thickness_right_eye, "601.87")

        # Real bad row without descriptive markers still fails validation
        bad_csv = b"name,age,gender\nInvalid Age Kid,abc,Male\n"
        bad_resp = self.client.post(
            reverse("import-students"),
            {
                "file": SimpleUploadedFile("bad.csv", bad_csv, content_type="text/csv"),
                "preview": "true",
            },
            format="multipart",
        )
        self.assertEqual(bad_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(bad_resp.data["summary"]["error_count"], 1)
        self.assertFalse(bad_resp.data["summary"]["can_commit"])

    def test_flatten_preserves_zero_metrics_and_admin_filters_validate_inputs(self):
        """Zero numeric metrics export as 0 instead of N/A; invalid date filters return 400; reject guards active users."""
        from backend.clinic.data_exchange import flatten_clinical_visit
        from backend.clinic.models import ClinicalHistory, ClinicalVisit

        zero_student = Student.objects.create(
            student_id="STU-ZERO-01",
            name="Zero Metric Child",
            age=8,
            gender="Male",
            height=0.0,
            weight=0.0,
            num_siblings=0,
            siblings_myopia=0,
        )
        zero_visit = ClinicalVisit.objects.create(
            student=zero_student,
            visit_date=date(2026, 1, 15),
            visit_type="BASELINE",
            status="submitted",
            created_by=self.admin,
        )
        ClinicalHistory.objects.create(
            visit=zero_visit,
            diagnosed_earlier=True,
            age_at_diagnosis=0,
            previous_re=0.0,
            current_re=0.0,
        )
        flat = flatten_clinical_visit(zero_visit)
        self.assertEqual(flat["Height"], 0.0)
        self.assertEqual(flat["Weight"], 0.0)
        self.assertEqual(flat["Num_Siblings"], 0)
        self.assertEqual(flat["Siblings_Myopia"], 0)
        self.assertEqual(flat["Age_At_Diagnosis"], 0)
        self.assertEqual(flat["Previous_RE"], 0.0)
        self.assertEqual(flat["Current_RE"], 0.0)

        self.client.force_authenticate(user=self.admin)
        bad_date_resp = self.client.get("/api/admin/forms/", {"from_date": "not-a-date"})
        self.assertEqual(bad_date_resp.status_code, status.HTTP_400_BAD_REQUEST)

        # Active user reject returns 400 instead of deleting active accounts; missing user returns 404
        other_active = User.objects.create_user(
            username="other_active_doc",
            email="other_active@clinic.org",
            password="StrongPass123!",
            is_active=True,
        )
        Profile.objects.create(user=other_active, email_verified=True)
        reject_self = self.client.delete(f"/api/admin/users/{self.admin.id}/reject/")
        self.assertEqual(reject_self.status_code, status.HTTP_400_BAD_REQUEST)
        reject_active = self.client.delete(f"/api/admin/users/{other_active.id}/reject/")
        self.assertEqual(reject_active.status_code, status.HTTP_400_BAD_REQUEST)
        reject_missing = self.client.delete("/api/admin/users/999999/reject/")
        self.assertEqual(reject_missing.status_code, status.HTTP_404_NOT_FOUND)

        self.client.force_authenticate(user=other_active)
        followups_due = self.client.get(reverse("user-followups"), {"status": "due"})
        self.assertEqual(followups_due.status_code, status.HTTP_200_OK)
        self.assertTrue(len(followups_due.data["results"]) >= 1)
        self.assertIn(followups_due.data["results"][0]["status"], ("Due", "Overdue", "Completed", "Draft"))

    def test_user_students_visit_date_filter_uses_exists_without_duplicates(self):
        """Option A visit_from/visit_to matches any visit in range, avoids duplicates, and preserves last_visit."""
        from backend.clinic.models import ClinicalVisit

        self.client.force_authenticate(user=self.admin)

        # Student A: two visits inside November (must appear once) + one newer December visit (last_visit stays Dec 15)
        student_a = Student.objects.create(name="Asha Nov", age=10, gender="Female", school_name="Hill School")
        ClinicalVisit.objects.create(student=student_a, visit_date=date(2026, 11, 5), visit_type="BASELINE")
        ClinicalVisit.objects.create(student=student_a, visit_date=date(2026, 11, 20), visit_type="FOLLOW_UP")
        ClinicalVisit.objects.create(student=student_a, visit_date=date(2026, 12, 15), visit_type="FOLLOW_UP")

        # Student B: straddles November (Oct 1 and Dec 20) — must NOT match November
        student_b = Student.objects.create(name="Bala Straddle", age=11, gender="Male", school_name="Valley School")
        ClinicalVisit.objects.create(student=student_b, visit_date=date(2026, 10, 1), visit_type="BASELINE")
        ClinicalVisit.objects.create(student=student_b, visit_date=date(2026, 12, 20), visit_type="FOLLOW_UP")

        # Single exact date via visit_from == visit_to
        single_resp = self.client.get(
            reverse("user-students"),
            {"visit_from": "2026-11-20", "visit_to": "2026-11-20"},
        )
        self.assertEqual(single_resp.status_code, status.HTTP_200_OK)
        self.assertEqual([r["student_id"] for r in single_resp.data["results"]], [student_a.student_id])

        # Range query returns Student A once and preserves true last_visit (2026-12-15)
        range_resp = self.client.get(
            reverse("user-students"),
            {"visit_from": "2026-11-01", "visit_to": "2026-11-30"},
        )
        self.assertEqual(range_resp.status_code, status.HTTP_200_OK)
        self.assertEqual(range_resp.data["count"], 1)
        self.assertEqual(range_resp.data["results"][0]["student_id"], student_a.student_id)
        self.assertEqual(str(range_resp.data["results"][0]["last_visit"]), "2026-12-15")

        # Invalid format and inverted range return 400
        bad_format = self.client.get(reverse("user-students"), {"visit_from": "20-11-2026"})
        self.assertEqual(bad_format.status_code, status.HTTP_400_BAD_REQUEST)
        inverted = self.client.get(
            reverse("user-students"),
            {"visit_from": "2026-12-01", "visit_to": "2026-11-01"},
        )
        self.assertEqual(inverted.status_code, status.HTTP_400_BAD_REQUEST)
