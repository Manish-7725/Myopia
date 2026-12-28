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

    def test_import_preserves_iso_dates_rejects_numbers_and_guards_duplicates_and_xls(self):
        """ISO/DMY dates parse accurately, invalid/numeric dates reject (never silently save today), inf sanitizes, .xls/dupes reject."""
        from backend.clinic.models import ClinicalVisit

        valid_csv = """
        name,age,gender,visit_date,height
        Iso Date Child,10,Female,2026-04-07,138.5
        Dmy Date Child,11,Male,08/04/2026,inf
        Blank Date Child,9,Other,,125.0
        """
        file_obj = self._create_mock_file(valid_csv, filename="IMPORT.CSV")
        preview_res = process_student_import(file_obj, self.user, preview=True)
        self.assertTrue(preview_res["summary"]["can_commit"])
        # Non-finite float 'inf' must sanitize cleanly to '' instead of breaking JSON encoding.
        self.assertEqual(preview_res["data"][1]["height"], "")

        file_obj.seek(0)
        commit_res = process_student_import(file_obj, self.user, preview=False)
        self.assertEqual(commit_res["created"], 3)

        iso_visit = ClinicalVisit.objects.get(student__name="Iso Date Child")
        self.assertEqual(iso_visit.visit_date, date(2026, 4, 7))
        dmy_visit = ClinicalVisit.objects.get(student__name="Dmy Date Child")
        self.assertEqual(dmy_visit.visit_date, date(2026, 4, 8))
        blank_visit = ClinicalVisit.objects.get(student__name="Blank Date Child")
        self.assertIsNotNone(blank_visit.visit_date)

        # Invalid numeric or garbage dates must be rejected instead of silently saving today
        invalid_date_csv = """
        name,age,gender,visit_date
        Num Date Child,9,Other,2
        Garbage Date Child,10,Female,not-a-date
        """
        bad_date_file = self._create_mock_file(invalid_date_csv, filename="bad_dates.csv")
        bad_preview = process_student_import(bad_date_file, self.user, preview=True)
        self.assertFalse(bad_preview["summary"]["can_commit"])
        self.assertEqual(bad_preview["summary"]["error_count"], 2)
        self.assertTrue(any("Invalid visit date" in e for e in bad_preview["data"][0]["__errors"]))
        self.assertTrue(any("Invalid visit date" in e for e in bad_preview["data"][1]["__errors"]))

        bad_date_file.seek(0)
        with self.assertRaises(ValueError):
            process_student_import(bad_date_file, self.user, preview=False)
        self.assertFalse(Student.objects.filter(name="Num Date Child").exists())

        xls_file = self._create_mock_file("name,age\nTest,10\n", filename="legacy.xls")
        with self.assertRaises(ValueError):
            process_student_import(xls_file, self.user, preview=True)

        dupe_file = self._create_mock_file("Name,name,age\nA,B,10\n", filename="dupes.csv")
        with self.assertRaises(ValueError):
            process_student_import(dupe_file, self.user, preview=True)

    def test_import_preview_validates_negative_siblings_and_field_lengths(self):
        """Preview rejects negative num_siblings/siblings_myopia and overlong CharFields before commit."""
        long_school = "S" * 105
        long_sphere = "-1.50 DS / -0.75 DC x 180"  # 25 chars > max_length=20

        csv_content = (
            "name,age,gender,num_siblings,siblings_myopia,school_name,sphere_re\n"
            f"Neg Sib Child,10,Male,-2,0,Good School,-1.25\n"
            f"Neg Myopia Sib,10,Female,2,-1,Good School,-1.25\n"
            f"Long School Kid,11,Male,1,0,{long_school},-1.25\n"
            f"Long Sphere Kid,12,Female,1,0,Good School,{long_sphere}\n"
        )
        file_obj = self._create_mock_file(csv_content)
        preview = process_student_import(file_obj, self.user, preview=True)

        self.assertFalse(preview["summary"]["can_commit"])
        self.assertEqual(preview["summary"]["error_count"], 4)
        self.assertTrue(any("cannot be negative" in e for e in preview["data"][0]["__errors"]))
        self.assertTrue(any("cannot be negative" in e for e in preview["data"][1]["__errors"]))
        self.assertTrue(any("school_name" in e and "100" in e for e in preview["data"][2]["__errors"]))
        self.assertTrue(any("spherical_power_right_eye" in e and "20" in e for e in preview["data"][3]["__errors"]))

        file_obj.seek(0)
        with self.assertRaises(ValueError):
            process_student_import(file_obj, self.user, preview=False)
        self.assertEqual(Student.objects.count(), 0)

    def test_clinical_import_is_batch_optimized_with_constant_query_count(self):
        """Importing 25 full clinical rows executes O(1) batched SQL queries instead of ~49 queries/row."""
        from django.db import connection
        from django.test.utils import CaptureQueriesContext
        from backend.clinic.models import ClinicalVisit

        header = (
            "student_id,name,age,gender,school,num_siblings,visit_date,"
            "sphere_re,outdoor_duration,school_type,compliance,source_of_awareness"
        )
        rows = [
            f"STU-BATCH-{i:03d},Batch Child {i},10,Male,Camp School,1,2026-03-15,-1.50,1-2 hrs,Urban,Always,School"
            for i in range(25)
        ]
        csv_content = "\n".join([header, *rows])
        file_obj = self._create_mock_file(csv_content)

        with CaptureQueriesContext(connection) as ctx:
            result = process_student_import(file_obj, self.user, preview=False)

        self.assertEqual(result["created"], 25)
        self.assertEqual(result["updated"], 0)
        # Constant batched query count (well under 30 queries total vs ~1,225 unbatched)
        self.assertLessEqual(len(ctx), 30)

        sample = Student.objects.get(student_id="STU-BATCH-010")
        self.assertEqual(sample.next_follow_up_date, date(2026, 9, 11))
        visit = ClinicalVisit.objects.get(student=sample, visit_type="BASELINE")
        self.assertEqual(visit.get_ocular_exam.spherical_power_right_eye, "-1.5")
        self.assertEqual(visit.get_lifestyle.outdoor_duration, "1-2 hrs")
        self.assertEqual(visit.get_environment.school_type, "Urban")
        self.assertEqual(visit.get_clinical_history.compliance, "Always")
        self.assertEqual(visit.get_awareness.source_of_awareness, "School")

        # Re-importing same students updates in batch with zero duplicates
        updated_rows = [
            f"STU-BATCH-{i:03d},Batch Child Updated {i},11,Male,Camp School,2,2026-04-01,-1.75,2-3 hrs,Urban,Always,School"
            for i in range(25)
        ]
        reimport_file = self._create_mock_file("\n".join([header, *updated_rows]))
        with CaptureQueriesContext(connection) as update_ctx:
            update_result = process_student_import(reimport_file, self.user, preview=False)

        self.assertEqual(update_result["created"], 0)
        self.assertEqual(update_result["updated"], 25)
        self.assertLessEqual(len(update_ctx), 30)
        sample.refresh_from_db()
        self.assertEqual(sample.name, "Batch Child Updated 10")
        self.assertEqual(sample.num_siblings, 2)
        visit.refresh_from_db()
        self.assertEqual(visit.get_ocular_exam.spherical_power_right_eye, "-1.75")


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
        self.assertContains(response, '/static/js/user_dash.js')
        self.assertNotContains(response, 'user_dash.js?v=')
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
            '/static/js/admin_dash.js',
        ):
            self.assertContains(response, element_id)
        self.assertNotContains(response, 'admin_dash.js?v=')
        self.assertContains(response, '<input type="text" class="form-control" id="edit_outdoor_time">')
        self.assertNotContains(response, '<input type="time" class="form-control" id="edit_outdoor_time">')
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

    def test_admin_student_detail_returns_baseline_clinical_history(self):
        """GET /api/admin/student/<id>/ returns baseline sections including ClinicalHistory without AttributeError."""
        from backend.clinic.models import ClinicalHistory

        self.client.force_authenticate(user=self.admin)
        url = f"/api/admin/student/{self.flagged_student.student_id}/"

        # 1. Baseline visit without ClinicalHistory -> empty dict, no 500
        resp_empty = self.client.get(url)
        self.assertEqual(resp_empty.status_code, status.HTTP_200_OK)
        self.assertEqual(resp_empty.data["student_id"], self.flagged_student.student_id)
        self.assertEqual(resp_empty.data["baseline"]["history"], {})
        self.assertEqual(
            resp_empty.data["baseline"]["ocular"]["spherical_power_right_eye"],
            "-1.50",
        )

        # 2. Baseline visit with ClinicalHistory -> serialized fields returned cleanly
        ClinicalHistory.objects.create(
            visit=self.visit_baseline,
            diagnosed_earlier=True,
            age_at_diagnosis=8,
            compliance="Always",
        )
        resp_populated = self.client.get(url)
        self.assertEqual(resp_populated.status_code, status.HTTP_200_OK)
        self.assertTrue(resp_populated.data["baseline"]["history"]["diagnosed_earlier"])
        self.assertEqual(resp_populated.data["baseline"]["history"]["age_at_diagnosis"], 8)
        self.assertEqual(resp_populated.data["baseline"]["history"]["compliance"], "Always")

    def test_healthz_exempt_from_ssl_redirect_and_no_hardcoded_ip(self):
        """/healthz/ returns 200 even with SECURE_SSL_REDIRECT=True and hardcoded IP is removed."""
        from django.conf import settings
        from django.test import override_settings

        self.assertNotIn("http://65.1.105.187", settings.CSRF_TRUSTED_ORIGINS)
        self.assertIn(r"^healthz/$", settings.SECURE_REDIRECT_EXEMPT)

        with override_settings(SECURE_SSL_REDIRECT=True):
            resp = self.client.get("/healthz/")
            self.assertEqual(resp.status_code, status.HTTP_200_OK)
            self.assertEqual(resp.json(), {"status": "ok"})

    def test_gcs_signed_url_exports_and_download_redirect(self):
        """When GCS_BUCKET_NAME is set, exports upload to GCS and return V4 signed URLs."""
        from unittest.mock import MagicMock, patch
        from django.test import override_settings

        self.client.force_authenticate(user=self.admin)

        mock_blob = MagicMock()
        mock_blob.exists.return_value = True
        mock_blob.generate_signed_url.return_value = (
            "https://storage.googleapis.com/myopia-prod-bucket/exports/Study_Export_12345678.csv?X-Goog-Signature=abc"
        )
        mock_bucket = MagicMock()
        mock_bucket.blob.return_value = mock_blob
        mock_storage_client = MagicMock()
        mock_storage_client.bucket.return_value = mock_bucket

        mock_creds = MagicMock()
        mock_creds.signer = object()  # Local keyfile credential path

        with (
            override_settings(GCS_BUCKET_NAME="myopia-prod-bucket"),
            patch("google.cloud.storage.Client", return_value=mock_storage_client),
            patch("google.auth.default", return_value=(mock_creds, "myopia-prod")),
        ):
            # 1. Standard export returns signed GCS URL
            resp = self.client.get(reverse("export-excel"), {"format": "CSV", "sections": "F"})
            self.assertEqual(resp.status_code, status.HTTP_202_ACCEPTED)
            self.assertTrue(resp.data["result"].startswith("https://storage.googleapis.com/"))
            mock_blob.upload_from_filename.assert_called_once()
            mock_blob.generate_signed_url.assert_called()

            # 2. ML-ready export uploads to exports/ml_ready/... and returns signed GCS URL
            ml_resp = self.client.get(reverse("export-ml-ready"), {"format": "csv", "sections": "F"})
            self.assertEqual(ml_resp.status_code, status.HTTP_202_ACCEPTED)
            self.assertTrue(ml_resp.data["result"].startswith("https://storage.googleapis.com/"))

            # 3. DownloadExportView redirects to fresh signed URL and still blocks path traversal
            dl_resp = self.client.get("/api/admin/exports/download/Study_Export_12345678.csv")
            self.assertEqual(dl_resp.status_code, status.HTTP_302_FOUND)
            self.assertTrue(dl_resp["Location"].startswith("https://storage.googleapis.com/"))

            bad_resp = self.client.get("/api/admin/exports/download/../../etc/passwd")
            self.assertEqual(bad_resp.status_code, status.HTTP_404_NOT_FOUND)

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

    def test_export_sanitizes_formulas_blocks_null_byte_and_gates_schema_docs(self):
        """Exports neutralize formula prefixes, null bytes return 404, and schema docs require admin auth."""
        import csv
        import os
        from django.conf import settings
        from backend.clinic.models import ClinicalVisit, OcularExamination

        formula_student = Student.objects.create(
            student_id="STU-FORMULA-1",
            name="=CMD|' /C calc'!A0",
            age=10,
            gender="Male",
        )
        visit = ClinicalVisit.objects.create(
            student=formula_student,
            visit_date=date(2026, 5, 1),
            visit_type="BASELINE",
            created_by=self.admin,
        )
        OcularExamination.objects.create(
            visit=visit,
            spherical_power_right_eye="-1.50",
        )

        self.client.force_authenticate(user=self.admin)
        resp = self.client.get(reverse("export-excel"), {"format": "csv", "sections": "A,F"})
        self.assertEqual(resp.status_code, status.HTTP_202_ACCEPTED)
        download_prefix = "/api/admin/exports/download/"
        self.assertTrue(resp.data["result"].startswith(download_prefix))
        disk_path = os.path.join(settings.MEDIA_ROOT, "exports", resp.data["result"][len(download_prefix):])
        self.addCleanup(lambda p=disk_path: os.path.exists(p) and os.remove(p))

        dl_resp = self.client.get(resp.data["result"])
        self.assertEqual(dl_resp.status_code, status.HTTP_200_OK)
        self.assertNotIn("no-store", dl_resp.get("Cache-Control", ""))
        csv_text = b"".join(dl_resp.streaming_content).decode("utf-8")
        rows = list(csv.reader(csv_text.splitlines()))
        headers = rows[0]
        formula_row = next(r for r in rows[1:] if r[headers.index("Student_ID")] == "STU-FORMULA-1")
        self.assertEqual(formula_row[headers.index("Name")], "'=CMD|' /C calc'!A0")
        self.assertEqual(formula_row[headers.index("Spherical_Power_RE")], "-1.50")

        null_resp = self.client.get(f"{download_prefix}bad%00.csv")
        self.assertEqual(null_resp.status_code, status.HTTP_404_NOT_FOUND)

        self.client.force_authenticate(user=None)
        schema_resp = self.client.get(reverse("schema"))
        self.assertEqual(schema_resp.status_code, status.HTTP_401_UNAUTHORIZED)

    def test_followup_overdue_metrics_exclude_completed_visits_and_track_next_followup_date(self):
        """Completed past follow-ups are never overdue; past next_follow_up_date and past drafts are overdue."""
        from django.utils.timezone import localdate, timedelta
        from backend.clinic.models import ClinicalVisit

        today = localdate()
        clinician = User.objects.create_user(
            username="overdue_clinician",
            email="overdue_clinician@clinic.org",
            password="StrongPass123!",
            is_active=True,
        )
        Profile.objects.create(user=clinician, email_verified=True)

        # 1. Completed past follow-up with future next_follow_up_date -> NOT overdue
        completed_student = Student.objects.create(
            student_id="STU-FU-DONE",
            name="Completed Followup",
            age=10,
            gender="Female",
            next_follow_up_date=today + timedelta(days=150),
        )
        ClinicalVisit.objects.create(
            student=completed_student,
            visit_date=today - timedelta(days=30),
            visit_type="FOLLOW_UP",
            status="submitted",
            created_by=clinician,
        )

        # 2. Student whose next_follow_up_date is in the past -> OVERDUE (even with no follow-up row yet)
        overdue_schedule_student = Student.objects.create(
            student_id="STU-FU-LATE",
            name="Overdue Scheduled",
            age=11,
            gender="Male",
            next_follow_up_date=today - timedelta(days=10),
        )
        ClinicalVisit.objects.create(
            student=overdue_schedule_student,
            visit_date=today - timedelta(days=190),
            visit_type="BASELINE",
            status="submitted",
            created_by=clinician,
        )

        # 3. Draft past follow-up -> OVERDUE
        draft_student = Student.objects.create(
            student_id="STU-FU-DRAFT",
            name="Draft Past Followup",
            age=9,
            gender="Male",
            next_follow_up_date=today - timedelta(days=5),
        )
        ClinicalVisit.objects.create(
            student=draft_student,
            visit_date=today - timedelta(days=5),
            visit_type="FOLLOW_UP",
            status="draft",
            created_by=clinician,
        )

        # 4. Inactive student with past next_follow_up_date -> excluded from overdue
        Student.objects.create(
            student_id="STU-FU-INACT",
            name="Inactive Student",
            age=10,
            gender="Female",
            status="inactive",
            next_follow_up_date=today - timedelta(days=20),
        )

        self.client.force_authenticate(user=clinician)
        overview = self.client.get(reverse("user-overview"))
        self.assertEqual(overview.status_code, status.HTTP_200_OK)
        # Exactly 2 overdue students: overdue_schedule_student + draft_student (deduplicated)
        self.assertEqual(overview.data["overdue_count"], 2)

        # user_followups?status=overdue returns ONLY the draft past follow-up, NOT the submitted past follow-up
        fu_overdue = self.client.get(reverse("user-followups"), {"status": "overdue"})
        self.assertEqual(fu_overdue.status_code, status.HTTP_200_OK)
        overdue_ids = [r["student_id"] for r in fu_overdue.data["results"]]
        self.assertEqual(overdue_ids, ["STU-FU-DRAFT"])
        self.assertEqual(fu_overdue.data["results"][0]["status"], "Overdue")

        # user_followups?status=completed labels past submitted follow-up as "Completed" (not "Overdue")
        fu_completed = self.client.get(reverse("user-followups"), {"status": "completed"})
        self.assertEqual(fu_completed.status_code, status.HTTP_200_OK)
        done_row = next(r for r in fu_completed.data["results"] if r["student_id"] == "STU-FU-DONE")
        self.assertEqual(done_row["status"], "Completed")

        # admin_overview missed_followups also matches 2 (excludes completed past follow-up)
        self.client.force_authenticate(user=self.admin)
        admin_ov = self.client.get("/api/admin/overview/")
        self.assertEqual(admin_ov.status_code, status.HTTP_200_OK)
        self.assertEqual(admin_ov.data["missed_followups"], 2)


class StaticCacheBustingAndOfflineQueueTests(APITestCase):
    """Verify Django {% static %} manifest cache-busting and user-scoped web offline queue."""

    def test_all_spa_templates_use_django_static_tags_without_manual_query_versions(self):
        for route_name in ("login", "signup", "user_dashboard", "admin_dashboard"):
            resp = self.client.get(reverse(route_name))
            self.assertEqual(resp.status_code, status.HTTP_200_OK, route_name)
            html = resp.content.decode("utf-8")
            self.assertNotIn("?v=", html, f"Found stale manual ?v= cache-buster in {route_name}")
            self.assertIn("/static/js/utils.js", html, f"Missing static utils.js in {route_name}")

    def test_compressed_manifest_staticfiles_storage_collects_and_hashes_all_assets(self):
        import json
        import tempfile
        from pathlib import Path
        from django.conf import settings
        from django.core.management import call_command
        from django.test import override_settings

        with tempfile.TemporaryDirectory() as tmpdir:
            storages_override = {
                **settings.STORAGES,
                "staticfiles": {
                    "BACKEND": "whitenoise.storage.CompressedManifestStaticFilesStorage",
                },
            }
            with override_settings(STATIC_ROOT=tmpdir, STORAGES=storages_override):
                call_command("collectstatic", "--noinput", "--clear", verbosity=0)
                manifest_path = Path(tmpdir) / "staticfiles.json"
                self.assertTrue(manifest_path.exists())
                manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
                paths = manifest.get("paths", {})
                for asset in (
                    "js/utils.js",
                    "js/login.js",
                    "js/signup.js",
                    "js/centralize.js",
                    "js/user_dash.js",
                    "js/admin_dash.js",
                    "js/face_capture.js",
                    "css/dashboard_sidebar.css",
                    "css/user_dash.css",
                    "css/admin_dash.css",
                    "css/clinical_form.css",
                ):
                    self.assertIn(asset, paths)
                    self.assertNotEqual(paths[asset], asset)

                # Rendered HTML templates resolve to content-hashed URLs from the manifest
                resp = self.client.get(reverse("user_dashboard"))
                self.assertEqual(resp.status_code, status.HTTP_200_OK)
                self.assertContains(resp, f"/static/{paths['js/user_dash.js']}")
                self.assertContains(resp, f"/static/{paths['css/user_dash.css']}")

    def test_web_utils_offline_queue_is_user_scoped(self):
        from pathlib import Path
        from django.conf import settings

        utils_src = (settings.BASE_DIR.parent / "frontend" / "js" / "utils.js").read_text(encoding="utf-8")
        self.assertIn("const OFFLINE_QUEUE_PREFIX = 'myopia_offline_queue:'", utils_src)
        self.assertNotIn("const OFFLINE_QUEUE_KEY = 'myopia_offline_queue'", utils_src)
        self.assertIn("getOfflineQueueOwner", utils_src)
        self.assertIn("if (getOfflineQueueOwner() !== owner)", utils_src)



