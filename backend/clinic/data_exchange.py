"""Data exchange services (Import/Export)."""

import csv
import io
import uuid
from datetime import date
from typing import Any, Literal, TypeAlias

import pandas as pd
from django.db import transaction
from django.http import FileResponse, StreamingHttpResponse
from django.utils.timezone import now

from backend.clinic.models import Student
from backend.clinic.models import AwarenessSafety, ClinicalHistory, ClinicalVisit, EnvironmentalFactor, LifestyleBehavior, OcularExamination
from .services import update_next_follow_up_date

ImportCast: TypeAlias = type[str] | type[int] | type[float] | Literal["date"]
ImportValue: TypeAlias = str | int | float | date | None

def flatten_clinical_visit(v):
    """Flattens a ClinicalVisit object into a dictionary for Excel export."""
    life = v.get_lifestyle
    env = v.get_environment
    hist = v.get_clinical_history
    aware = v.get_awareness
    ocular = v.get_ocular_exam
    
    return {
        'Student_ID': v.student.student_id,
        'Name': v.student.name,
        'Age': v.student.age,
        'Gender': v.student.gender,
        'School': v.student.school_name,
        'Height': v.student.height if v.student.height else "N/A",
        'Weight': v.student.weight if v.student.weight else "N/A",
        'Parental_Myopia': v.student.parental_myopia or "N/A",
        'Num_Siblings': v.student.num_siblings if v.student.num_siblings is not None else "N/A",
        'Birth_Order': v.student.birth_order or "N/A",
        'Siblings_Myopia': v.student.siblings_myopia if v.student.siblings_myopia is not None else "N/A",
        'Status': v.student.status,
        'Visit_Date': v.visit_date,
        'Visit_Type': v.visit_type,
        'Outdoor_Time': life.outdoor_time if life else "N/A",
        'Outdoor_Duration': life.outdoor_duration if life else "N/A",
        'Sun_Exposure': life.sun_exposure if life else "N/A",
        'Near_Work_Hours': life.near_work_hours if life else "N/A",
        'Screen_Time': life.screen_time if life else "N/A",
        'Primary_Device': life.primary_device if life else "N/A",
        'Reading_Distance': life.reading_distance if life else "N/A",
        'Viewing_Posture_Ratio': life.viewing_posture_ratio if life else "N/A",
        'Dietary_Habit': life.dietary_habit if life else "N/A",
        'Dietary_Other': life.dietary_other if life else "N/A",
        'Sleep_Duration': life.sleep_duration if life else "N/A",
        'Usual_Bedtime': life.usual_bedtime if life else "N/A",
        'School_Type': env.school_type if env else "N/A",
        'Classroom_Strength': env.classroom_strength if env else "N/A",
        'Seating_Position': env.seating_position if env else "N/A",
        'Teaching_Methodology': env.teaching_methodology if env else "N/A",
        'Lighting': env.lighting if env else "N/A",
        'Sunlight_Source': env.sunlight_source if env else "N/A",
        'Diagnosed_Earlier': "Yes" if (hist and hist.diagnosed_earlier) else "No",
        'Age_At_Diagnosis': hist.age_at_diagnosis if (hist and hist.age_at_diagnosis) else "N/A",
        'Power_Changed_Last_3Yrs': "Yes" if (hist and hist.power_changed_last_3yrs) else "No",
        'Compliance': hist.compliance if hist else "N/A",
        'Previous_RE': hist.previous_re if (hist and hist.previous_re) else "N/A",
        'Previous_LE': hist.previous_le if (hist and hist.previous_le) else "N/A",
        'Current_RE': hist.current_re if (hist and hist.current_re) else "N/A",
        'Current_LE': hist.current_le if (hist and hist.current_le) else "N/A",
        'Aware_Eye_Strain': "Yes" if (aware and aware.aware_eye_strain) else "No",
        'Access_to_Vision_Care': "Yes" if (aware and aware.access_to_vision_care) else "No",
        'Follows_Preventive_Measures': aware.follows_preventive_measures if aware else "N/A",
        'Source_of_Awareness': aware.source_of_awareness if aware else "N/A",
        'Source_Other': aware.source_other if aware else "N/A",
        'UCVA_RE': ocular.uncorrectedvisual_acuity_right_eye if ocular else "N/A",
        'UCVA_LE': ocular.uncorrectedvisual_acuity_left_eye if ocular else "N/A",
        'BCVA_RE': ocular.bestcorrectedvisual_acuity_right_eye if ocular else "N/A",
        'BCVA_LE': ocular.bestcorrectedvisual_acuity_left_eye if ocular else "N/A",
        'Cyclo_Refraction_RE': ocular.cycloplegic_auto_refraction_right_eye if ocular else "N/A",
        'Cyclo_Refraction_LE': ocular.cycloplegic_auto_refraction_left_eye if ocular else "N/A",
        'Spherical_Power_RE': ocular.spherical_power_right_eye if ocular else "N/A",
        'Spherical_Power_LE': ocular.spherical_power_left_eye if ocular else "N/A",
        'Axial_Length_RE': ocular.axial_length_right_eye if ocular else "N/A",
        'Axial_Length_LE': ocular.axial_length_left_eye if ocular else "N/A",
        'Corneal_K_RE': ocular.corneal_curvature_right_eye if ocular else "N/A",
        'Corneal_K_LE': ocular.corneal_curvature_left_eye if ocular else "N/A",
        'CCT_RE': ocular.central_corneal_thickness_right_eye if ocular else "N/A",
        'CCT_LE': ocular.central_corneal_thickness_left_eye if ocular else "N/A",
        'Ant_Seg_RE': ocular.anterior_segment_finding_right_eye if ocular else "N/A",
        'Ant_Seg_LE': ocular.anterior_segment_finding_left_eye if ocular else "N/A",
        'Amblyopia_Strabismus': "Yes" if (ocular and ocular.amblyopia_or_strabismus) else "No",
        'Fundus_RE': ocular.fundus_examination_finding_right_eye if ocular else "N/A",
        'Fundus_LE': ocular.fundus_examination_finding_left_eye if ocular else "N/A",
    }


class Echo:
    """An object that implements just the write method of the file-like interface."""
    def write(self, value):
        return value

def generate_csv_response(visits, filename="Study_Data.csv"):
    """Generates a streaming CSV response from a queryset of ClinicalVisit objects."""
    def stream():
        pseudo_buffer = Echo()
        writer = csv.writer(pseudo_buffer)
        first_visit = visits.first()
        if not first_visit: return
        first_flat = flatten_clinical_visit(first_visit)
        headers = list(first_flat.keys())
        try:
            yield writer.writerow(headers)
            for v in visits.iterator(chunk_size=1000):
                flat = flatten_clinical_visit(v)
                yield writer.writerow([flat.get(h, "") for h in headers])
        except BrokenPipeError:
            # Client disconnected, stop yielding
            return

    response = StreamingHttpResponse(stream(), content_type='text/csv')
    response['Content-Disposition'] = f'attachment; filename="{filename}"'
    return response

def generate_excel_response(visits, filename="Study_Data.xlsx"):
    """Generates an Excel response from a queryset of ClinicalVisit objects."""
    from openpyxl import Workbook
    from openpyxl.cell import WriteOnlyCell
    from openpyxl.styles import PatternFill, Font, Alignment, Border, Side

    wb = Workbook(write_only=True)
    ws = wb.create_sheet()

    header_fill = PatternFill(start_color="0EA5E9", end_color="0EA5E9", fill_type="solid")
    header_font = Font(color="FFFFFF", bold=True)
    row_fill_even = PatternFill(start_color="F0F9FF", end_color="F0F9FF", fill_type="solid")
    thin_border = Border(left=Side(style='thin'), right=Side(style='thin'), top=Side(style='thin'), bottom=Side(style='thin'))
    alignment = Alignment(horizontal='center', vertical='center')

    first_visit = visits.first()
    if not first_visit:
        buffer = io.BytesIO()
        wb.save(buffer)
        buffer.seek(0)
        return FileResponse(buffer, as_attachment=True, filename=filename)

    headers = list(flatten_clinical_visit(first_visit).keys())

    header_row = []
    for h in headers:
        cell = WriteOnlyCell(ws, value=h)
        cell.fill = header_fill
        cell.font = header_font
        cell.alignment = alignment
        cell.border = thin_border
        header_row.append(cell)
    ws.append(header_row)

    for i, v in enumerate(visits.iterator(chunk_size=1000), start=2):
        flat = flatten_clinical_visit(v)
        row = []
        fill = row_fill_even if i % 2 == 0 else None
        for h in headers:
            val = flat.get(h, "")
            cell = WriteOnlyCell(ws, value=val)
            if fill: cell.fill = fill
            cell.border = thin_border
            cell.alignment = alignment
            row.append(cell)
        ws.append(row)

    buffer = io.BytesIO()
    wb.save(buffer)
    buffer.seek(0)
    return FileResponse(buffer, as_attachment=True, filename=filename)

def _get_val(row, df_columns, aliases, type_cast: ImportCast = str) -> ImportValue:
    for alias in aliases:
        if alias in df_columns and pd.notna(row.get(alias)):
            try:
                val = row[alias]
                if type_cast == int: return int(float(val))
                if type_cast == float: return float(val)
                if type_cast == 'date':
                    dt = pd.to_datetime(val, dayfirst=True, errors='coerce')
                    if pd.notna(dt): return dt.date()
                return str(val).strip()
            except (ValueError, TypeError):
                continue
    return None

def _parse_file_to_dataframe(file_obj):
    if file_obj.name.endswith('.csv'):
        df = pd.read_csv(file_obj)
    elif file_obj.name.endswith(('.xls', '.xlsx')):
        df = pd.read_excel(file_obj)
    else:
        raise ValueError("Unsupported file format. Please upload CSV or Excel.")

    df.columns = [str(c).strip().lower().replace(' ', '_').replace('-', '_').replace('(', '').replace(')', '').replace('.', '') for c in df.columns]

    name_col = 'name'
    if 'name' not in df.columns:
        if 'student_name' in df.columns:
            name_col = 'student_name'
        else:
            raise ValueError("Missing required column: 'name' or 'student_name'")

    if 'age' not in df.columns and 'age_at_first_visit' in df.columns:
        df.rename(columns={'age_at_first_visit': 'age'}, inplace=True)
    return df, name_col

def _extract_student_defaults(row, name_col, df_columns):
    sid = None
    if 'student_id' in df_columns:
        val = str(row.get('student_id', '')).strip()
        if val and val.lower() != 'nan':
            sid = val
    
    if not sid:
        sid = f"STU-{uuid.uuid4().hex[:8].upper()}"

    valid_age = _get_val(row, df_columns, ['age'], int)
    if valid_age is None:
        return None, None

    pm_val = None
    mom_val = _get_val(row, df_columns, ['mommy', 'mother_myopic'], int)
    dad_val = _get_val(row, df_columns, ['daddy', 'father_myopic'], int)
    
    if dad_val is None and 'parental_myopia' in df_columns:
        try:
            val = row['parental_myopia']
            if pd.notna(val): dad_val = int(float(val))
        except (ValueError, TypeError): pass

    if mom_val is not None or dad_val is not None:
        is_mom, is_dad = (mom_val == 1), (dad_val == 1)
        if is_mom and is_dad: pm_val = 'Both'
        elif is_mom: pm_val = 'Mother'
        elif is_dad: pm_val = 'Father'
        else: pm_val = 'None'
    else:
        pm_val = _get_val(row, df_columns, ['parental_myopia', 'parents_myopia'])

    defaults = {
        'name': row[name_col],
        'age': valid_age,
        'school_name': _get_val(row, df_columns, ['school_name', 'school']),
        'gender': _get_val(row, df_columns, ['gender', 'sex']),
        'height': _get_val(row, df_columns, ['height', 'height_cm'], float),
        'weight': _get_val(row, df_columns, ['weight', 'weight_kg'], float),
        'parental_myopia': pm_val,
        'num_siblings': _get_val(row, df_columns, ['num_siblings', 'number_of_siblings', 'siblings'], int),
        'birth_order': _get_val(row, df_columns, ['birth_order']),
        'siblings_myopia': _get_val(row, df_columns, ['siblings_myopia', 'siblings_with_myopia'], int),
    }
    return sid, {k: v for k, v in defaults.items() if v is not None}

def _process_clinical_sections(row, visit, df_columns):
    ocular_map = {'uncorrectedvisual_acuity_right_eye': ['ucva_re'], 'uncorrectedvisual_acuity_left_eye': ['ucva_le'], 'bestcorrectedvisual_acuity_right_eye': ['bcva_re'], 'bestcorrectedvisual_acuity_left_eye': ['bcva_le'], 'cycloplegic_auto_refraction_right_eye': ['cyclo_re'], 'cycloplegic_auto_refraction_left_eye': ['cyclo_le'], 'spherical_power_right_eye': ['sphere_re'], 'spherical_power_left_eye': ['sphere_le'], 'axial_length_right_eye': ['al_re'], 'axial_length_left_eye': ['al_le'], 'corneal_curvature_right_eye': ['k_re'], 'corneal_curvature_left_eye': ['k_le'], 'central_corneal_thickness_right_eye': ['cct_re'], 'central_corneal_thickness_left_eye': ['cct_le'], 'anterior_segment_finding_right_eye': ['ant_seg_re'], 'anterior_segment_finding_left_eye': ['ant_seg_le'], 'fundus_examination_finding_right_eye': ['fundus_re'], 'fundus_examination_finding_left_eye': ['fundus_le']}
    lifestyle_map = {'outdoor_time': ['outdoor_time'], 'outdoor_duration': ['outdoor_duration'], 'sun_exposure': ['sun_exposure'], 'near_work_hours': ['near_work_hours'], 'screen_time': ['screen_time'], 'primary_device': ['primary_device'], 'reading_distance': ['reading_distance'], 'viewing_posture_ratio': ['viewing_posture_ratio'], 'dietary_habit': ['dietary_habit'], 'dietary_other': ['dietary_other'], 'sleep_duration': ['sleep_duration'], 'usual_bedtime': ['usual_bedtime']}
    env_map = {'school_type': ['school_type'], 'classroom_strength': ['classroom_strength'], 'seating_position': ['seating_position'], 'teaching_methodology': ['teaching_methodology'], 'lighting': ['lighting'], 'sunlight_source': ['sunlight_source']}
    history_map = {'compliance': ['compliance'], 'previous_re': ['previous_re'], 'previous_le': ['previous_le'], 'current_re': ['current_re'], 'current_le': ['current_le'], 'age_at_diagnosis': ['age_at_diagnosis']}
    aware_map = {'follows_preventive_measures': ['follows_preventive_measures'], 'source_of_awareness': ['source_of_awareness'], 'source_other': ['source_other']}

    def build_defaults(mapping, type_cast: ImportCast = str) -> dict[str, Any]:
        d: dict[str, Any] = {}
        for field, aliases in mapping.items():
            val = _get_val(row, df_columns, aliases, int if field == 'age_at_diagnosis' else type_cast)
            if val is not None: d[field] = val
        return d

    ocular_defaults = build_defaults(ocular_map)
    lifestyle_defaults = build_defaults(lifestyle_map)
    env_defaults = build_defaults(env_map)
    history_defaults = build_defaults(history_map)
    aware_defaults = build_defaults(aware_map)

    if (val := _get_val(row, df_columns, ['amblyopia', 'amblyopia_or_strabismus'])) is not None: ocular_defaults['amblyopia_or_strabismus'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['diagnosed_earlier'])) is not None: history_defaults['diagnosed_earlier'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['power_changed_last_3yrs'])) is not None: history_defaults['power_changed_last_3yrs'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['aware_eye_strain'])) is not None: aware_defaults['aware_eye_strain'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['access_to_vision_care'])) is not None: aware_defaults['access_to_vision_care'] = str(val).lower() in ['true', 'yes', '1', 'y']

    if ocular_defaults: OcularExamination.objects.update_or_create(visit=visit, defaults=ocular_defaults)
    if lifestyle_defaults: LifestyleBehavior.objects.update_or_create(visit=visit, defaults=lifestyle_defaults)
    if env_defaults: EnvironmentalFactor.objects.update_or_create(visit=visit, defaults=env_defaults)
    if history_defaults: ClinicalHistory.objects.update_or_create(visit=visit, defaults=history_defaults)
    if aware_defaults: AwarenessSafety.objects.update_or_create(visit=visit, defaults=aware_defaults)

def process_student_import(file_obj, user, preview=False):
    try:
        df, name_col = _parse_file_to_dataframe(file_obj)
    except ValueError as e:
        raise e

    if preview:
        return {
            "preview": True,
            "headers": list(df.columns),
            "data": df.head(5).fillna('').to_dict('records'),
            "total_rows": len(df)
        }

    created_count = 0
    updated_count = 0
    df_columns = list(df.columns)

    BATCH_SIZE = 100
    for chunk_start in range(0, len(df), BATCH_SIZE):
        chunk_end = min(chunk_start + BATCH_SIZE, len(df))
        df_chunk = df.iloc[chunk_start:chunk_end]

        with transaction.atomic():
            for row in df_chunk.to_dict('records'):
                sid, defaults = _extract_student_defaults(row, name_col, df_columns)
                if not sid or not defaults:
                    continue

                student, created = Student.objects.update_or_create(student_id=sid, defaults=defaults)
                if created: created_count += 1
                else: updated_count += 1

                if any(col in df_columns for col in ['ucva_re', 'outdoor_time', 'school_type', 'compliance']):
                    parsed_visit_date = _get_val(row, df_columns, ['visit_date', 'date'], 'date')
                    visit_date = parsed_visit_date if isinstance(parsed_visit_date, date) else now().date()
                    visit, created_visit = ClinicalVisit.objects.get_or_create(
                        student=student, visit_type='BASELINE', 
                        defaults={'visit_date': visit_date, 'created_by': user, 'status': 'submitted'}
                    )
                    if not created_visit:
                        if visit_date:
                            visit.visit_date = visit_date
                        visit.status = 'submitted'
                        visit.save()
                    
                    _process_clinical_sections(row, visit, df_columns)
                    update_next_follow_up_date(visit)

    return {"message": f"Import complete. Created: {created_count}, Updated: {updated_count}", "created": created_count, "updated": updated_count}
