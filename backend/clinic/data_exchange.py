"""Data exchange services (Import/Export)."""

import re 
from datetime import date, datetime, time as dt_time, timedelta
from numbers import Real
import csv
import io
import uuid
import math
from decimal import Decimal, InvalidOperation
from typing import Any, Literal, TypeAlias

import pandas as pd
from django.db import transaction
from django.http import FileResponse, StreamingHttpResponse
from django.utils.timezone import now

from backend.clinic.models import Student
from backend.clinic.models import AwarenessSafety, ClinicalHistory, ClinicalVisit, EnvironmentalFactor, LifestyleBehavior, OcularExamination
from .services import update_next_follow_up_date

ImportCast: TypeAlias = type[str] | type[int] | type[float] | Literal["date", "time", "decimal"]
ImportValue: TypeAlias = str | int | float | date | None

EXPORT_SECTION_FIELDS: dict[str, tuple[str, ...]] = {
    'A': (
        'Student_ID', 'Name', 'Age', 'Gender', 'School', 'Height', 'Weight',
        'Parental_Myopia', 'Num_Siblings', 'Birth_Order', 'Siblings_Myopia',
        'Status', 'Visit_Date', 'Visit_Type',
    ),
    'B': (
        'Outdoor_Time', 'Outdoor_Duration', 'Sun_Exposure', 'Near_Work_Hours',
        'Screen_Time', 'Primary_Device', 'Reading_Distance', 'Viewing_Posture_Ratio',
        'Dietary_Habit', 'Dietary_Other', 'Sleep_Duration', 'Usual_Bedtime',
    ),
    'C': (
        'School_Type', 'Classroom_Strength', 'Seating_Position',
        'Teaching_Methodology', 'Lighting', 'Sunlight_Source',
    ),
    'D': (
        'Diagnosed_Earlier', 'Age_At_Diagnosis', 'Power_Changed_Last_3Yrs',
        'Compliance', 'Previous_RE', 'Previous_LE', 'Current_RE', 'Current_LE',
    ),
    'E': (
        'Aware_Eye_Strain', 'Access_to_Vision_Care', 'Follows_Preventive_Measures',
        'Source_of_Awareness', 'Source_Other',
    ),
    'F': (
        'UCVA_RE', 'UCVA_LE', 'BCVA_RE', 'BCVA_LE',
        'Cyclo_Refraction_RE', 'Cyclo_Refraction_LE',
        'Spherical_Power_RE', 'Spherical_Power_LE',
        'Axial_Length_RE', 'Axial_Length_LE',
        'Corneal_K_RE', 'Corneal_K_LE', 'CCT_RE', 'CCT_LE',
        'Ant_Seg_RE', 'Ant_Seg_LE', 'Amblyopia_Strabismus',
        'Fundus_RE', 'Fundus_LE',
    ),
}


def normalize_export_sections(sections) -> tuple[str, ...] | None:
    """Normalize a list/CSV of section codes ('A'..'F'); returns None when all sections apply."""
    if not sections:
        return None
    if isinstance(sections, str):
        raw_items = sections.split(',')
    else:
        raw_items = sections
    selected = {str(s).strip().upper() for s in raw_items if str(s).strip()}
    ordered = tuple(code for code in ('A', 'B', 'C', 'D', 'E', 'F') if code in selected)
    return ordered or None


def get_export_headers(sections=None) -> list[str]:
    """Return ordered column headers for the requested section codes (all if omitted)."""
    normalized = normalize_export_sections(sections) or ('A', 'B', 'C', 'D', 'E', 'F')
    headers: list[str] = []
    for code in normalized:
        headers.extend(EXPORT_SECTION_FIELDS[code])
    return headers


def flatten_clinical_visit(v, sections=None):
    """Flattens a ClinicalVisit object into a dictionary for Excel/CSV export."""
    life = v.get_lifestyle
    env = v.get_environment
    hist = v.get_clinical_history
    aware = v.get_awareness
    ocular = v.get_ocular_exam

    full_row = {
        'Student_ID': v.student.student_id,
        'Name': v.student.name,
        'Age': v.student.age,
        'Gender': v.student.gender,
        'School': v.student.school_name,
        'Height': v.student.height if v.student.height is not None else "N/A",
        'Weight': v.student.weight if v.student.weight is not None else "N/A",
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
        'Age_At_Diagnosis': hist.age_at_diagnosis if (hist and hist.age_at_diagnosis is not None) else "N/A",
        'Power_Changed_Last_3Yrs': "Yes" if (hist and hist.power_changed_last_3yrs) else "No",
        'Compliance': hist.compliance if hist else "N/A",
        'Previous_RE': hist.previous_re if (hist and hist.previous_re is not None) else "N/A",
        'Previous_LE': hist.previous_le if (hist and hist.previous_le is not None) else "N/A",
        'Current_RE': hist.current_re if (hist and hist.current_re is not None) else "N/A",
        'Current_LE': hist.current_le if (hist and hist.current_le is not None) else "N/A",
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

    normalized = normalize_export_sections(sections)
    if not normalized:
        return full_row
    allowed_headers = get_export_headers(normalized)
    return {h: full_row[h] for h in allowed_headers}

def sanitize_export_cell(val):
    """Escape spreadsheet formula prefixes while keeping valid numeric signs (e.g. '-1.50')."""
    if isinstance(val, float):
        return "" if not math.isfinite(val) else val
    if not isinstance(val, str) or not val:
        return val

    stripped = val.lstrip()
    if stripped.startswith(("=", "@", "\t", "\r")):
        return f"'{val}"
    if stripped.startswith(("+", "-")):
        try:
            if not math.isfinite(float(stripped)):
                return f"'{val}"
        except ValueError:
            return f"'{val}"
    return val

    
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
                yield writer.writerow([sanitize_export_cell(flat.get(h, "")) for h in headers])
        except BrokenPipeError:
            # Client disconnected, stop yielding
            return

    response = StreamingHttpResponse(stream(), content_type='text/csv')
    response['Content-Disposition'] = f'attachment; filename="{filename}"'
    return response

def write_visits_to_excel(visits, output_target, sections=None):
    """Write flattened clinical visits to an Excel workbook path or file-like buffer."""
    from datetime import datetime
    from openpyxl import Workbook
    from openpyxl.cell import WriteOnlyCell
    from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
    from openpyxl.utils import get_column_letter

    headers = get_export_headers(sections)
    wb = Workbook(write_only=True)
    ws = wb.create_sheet()

    # In openpyxl write_only mode, column_dimensions must be configured before ws.append().
    for idx, h in enumerate(headers, start=1):
        min_width = 16 if h in ('Visit_Date', 'Student_ID', 'Status', 'Visit_Type') else 14
        ws.column_dimensions[get_column_letter(idx)].width = max(len(h) + 4, min_width)

    header_fill = PatternFill(start_color="0EA5E9", end_color="0EA5E9", fill_type="solid")
    header_font = Font(color="FFFFFF", bold=True)
    row_fill_even = PatternFill(start_color="F0F9FF", end_color="F0F9FF", fill_type="solid")
    thin_border = Border(
        left=Side(style='thin'),
        right=Side(style='thin'),
        top=Side(style='thin'),
        bottom=Side(style='thin'),
    )
    alignment = Alignment(horizontal='center', vertical='center')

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
        flat = flatten_clinical_visit(v, sections=sections)
        row = []
        fill = row_fill_even if i % 2 == 0 else None
        for h in headers:
            val = sanitize_export_cell(flat.get(h, ""))
            cell = WriteOnlyCell(ws, value=val)
            if isinstance(val, (date, datetime)):
                cell.number_format = "yyyy-mm-dd"
            if fill:
                cell.fill = fill
            cell.border = thin_border
            cell.alignment = alignment
            row.append(cell)
        ws.append(row)

    wb.save(output_target)


def generate_excel_response(visits, filename="Study_Data.xlsx", sections=None):
    """Generates an Excel response from a queryset of ClinicalVisit objects."""
    buffer = io.BytesIO()
    write_visits_to_excel(visits, buffer, sections=sections)
    buffer.seek(0)
    return FileResponse(buffer, as_attachment=True, filename=filename)


_ISO_DATE_PREFIX_RE = re.compile(r"^\d{4}[-/]\d{1,2}[-/]\d{1,2}(?:$|[T\s])")
_NA_PLACEHOLDERS = {'', 'nan', 'nat', 'none', 'n/a', 'na', 'denied'}
_DATE_ALIASES = ['visit_date', 'date', 'date_of_examination', 'date_of_eye_checkup']
_IMPORT_BATCH_SIZE = 500
_POSITIVE_SMALLINT_MAX = 32767
_DECIMAL_5_2_LIMIT = Decimal('1000')

# Comprehensive Clinical Synonym / Alias Dictionaries
OCULAR_MAP = {
    'uncorrectedvisual_acuity_right_eye': [
        'ucva_re', 'va_re', 'unaided_re', 'ucva_od', 'va_od', 'uncorrected_va_re', 'visionod__ucva', 'visionod_ucva'
    ],
    'uncorrectedvisual_acuity_left_eye': [
        'ucva_le', 'va_le', 'unaided_le', 'ucva_os', 'va_os', 'uncorrected_va_le', 'visionos__ucva', 'visionos_ucva'
    ],
    'bestcorrectedvisual_acuity_right_eye': [
        'bcva_re', 'best_va_re', 'bcva_od', 'best_va_od', 'corrected_va_re', 'visionod__bcva', 'visionod_bcva'
    ],
    'bestcorrectedvisual_acuity_left_eye': [
        'bcva_le', 'best_va_le', 'bcva_os', 'best_va_os', 'corrected_va_le', 'visionos__bcva', 'visionos_bcva'
    ],
    'cycloplegic_auto_refraction_right_eye': [
        'cyclo_re', 'cyclo_od', 'cycloplegic_re', 'cycloplegic_od', 'cycloplegic_auto_refraction_re'
    ],
    'cycloplegic_auto_refraction_left_eye': [
        'cyclo_le', 'cyclo_os', 'cycloplegic_le', 'cycloplegic_os', 'cycloplegic_auto_refraction_le'
    ],
    'spherical_power_right_eye': [
        'sphere_re', 'sph_re', 'spherical_re', 'spherical_power_re',
        'sphere_od', 'sph_od', 'power_re', 'power_od', 'sph_right', 'spheq'
    ],
    'spherical_power_left_eye': [
        'sphere_le', 'sph_le', 'spherical_le', 'spherical_power_le',
        'sphere_os', 'sph_os', 'power_le', 'power_os', 'sph_left'
    ],
    'axial_length_right_eye': [
        'al_re', 'axial_re', 'axial_length_re', 'axial_len_re',
        'al_od', 'axial_od', 'alod', 'axial_length_od', 'axial_length_right_eye', 'axial_right'
    ],
    'axial_length_left_eye': [
        'al_le', 'axial_le', 'axial_length_le', 'axial_len_le',
        'al_os', 'axial_os', 'alos', 'axial_length_os', 'axial_length_left_eye', 'axial_left'
    ],
    'corneal_curvature_right_eye': [
        'k_re', 'k1_re', 'k2_re', 'corneal_k_re', 'k_od', 'corneal_curvature_re', 'k_right'
    ],
    'corneal_curvature_left_eye': [
        'k_le', 'k1_le', 'k2_le', 'corneal_k_le', 'k_os', 'corneal_curvature_le', 'k_left'
    ],
    'central_corneal_thickness_right_eye': [
        'cct_re', 'pachymetry_re', 'cct_od', 'ctod', 'corneal_thickness_re', 'cct_right'
    ],
    'central_corneal_thickness_left_eye': [
        'cct_le', 'pachymetry_le', 'cct_os', 'ctos', 'corneal_thickness_le', 'cct_left'
    ],
    'anterior_segment_finding_right_eye': [
        'ant_seg_re', 'ant_seg_od', 'anterior_segment_re', 'anterior_seg_re'
    ],
    'anterior_segment_finding_left_eye': [
        'ant_seg_le', 'ant_seg_os', 'anterior_segment_le', 'anterior_seg_le'
    ],
    'fundus_examination_finding_right_eye': [
        'fundus_re', 'fundus_od', 'retina_re', 'retina_od'
    ],
    'fundus_examination_finding_left_eye': [
        'fundus_le', 'fundus_os', 'retina_le', 'retina_os'
    ]
}

LIFESTYLE_MAP = {
    'outdoor_time': ['outdoor_time', 'outdoor_hours', 'outdoor_play'],
    'outdoor_duration': ['outdoor_duration', 'sport_hr'],
    'sun_exposure': ['sun_exposure', 'sunlight_exposure'],
    'near_work_hours': ['near_work_hours', 'near_work', 'study_hours', 'reading_hours', 'study_hr'],
    'screen_time': ['screen_time', 'screen_hours', 'digital_screen_time', 'screen_hr'],
    'primary_device': ['primary_device', 'device_used'],
    'reading_distance': ['reading_distance'],
    'viewing_posture_ratio': ['viewing_posture_ratio'],
    'dietary_habit': ['dietary_habit', 'diet'],
    'dietary_other': ['dietary_other'],
    'sleep_duration': ['sleep_duration', 'sleep_hours'],
    'usual_bedtime': ['usual_bedtime', 'bedtime']
}

ENV_MAP = {
    'school_type': ['school_type'],
    'classroom_strength': ['classroom_strength'],
    'seating_position': ['seating_position'],
    'teaching_methodology': ['teaching_methodology'],
    'lighting': ['lighting'],
    'sunlight_source': ['sunlight_source']
}

HISTORY_MAP = {
    'compliance': ['compliance'],
    'previous_re': ['previous_re'],
    'previous_le': ['previous_le'],
    'current_re': ['current_re'],
    'current_le': ['current_le'],
    'age_at_diagnosis': ['age_at_diagnosis']
}

AWARE_MAP = {
    'follows_preventive_measures': ['follows_preventive_measures'],
    'source_of_awareness': ['source_of_awareness'],
    'source_other': ['source_other']
}

# Aggregate all clinical aliases to reliably detect clinical visit presence
ALL_CLINICAL_ALIASES = set(
    alias
    for mapping in [OCULAR_MAP, LIFESTYLE_MAP, ENV_MAP, HISTORY_MAP, AWARE_MAP]
    for aliases in mapping.values()
    for alias in aliases
) | {
    *_DATE_ALIASES,
    'amblyopia', 'amblyopia_or_strabismus', 'diagnosed_earlier', 'power_changed_last_3yrs',
    'aware_eye_strain', 'access_to_vision_care',
}

_SECTION_MODELS: tuple[tuple[str, type], ...] = (
    ('ocular', OcularExamination),
    ('lifestyle', LifestyleBehavior),
    ('environment', EnvironmentalFactor),
    ('history', ClinicalHistory),
    ('awareness', AwarenessSafety),
)


def _char_max_lengths_for_model(model_cls) -> dict[str, int]:
    lengths: dict[str, int] = {}
    for field in model_cls._meta.concrete_fields:
        max_len = getattr(field, 'max_length', None)
        if isinstance(max_len, int) and max_len > 0:
            lengths[field.name] = max_len
    return lengths


_MODEL_CHAR_MAX_LENGTHS: dict[type, dict[str, int]] = {
    model_cls: _char_max_lengths_for_model(model_cls)
    for model_cls in (
        Student,
        OcularExamination,
        LifestyleBehavior,
        EnvironmentalFactor,
        ClinicalHistory,
        AwarenessSafety,
    )
}


def _raw_cell_present(row: dict, df_columns: list, aliases: list[str]) -> tuple[bool, Any]:
    """Return (True, raw_value) if any alias cell contains a non-empty, non-NA value."""
    for alias in aliases:
        if alias in df_columns and pd.notna(row.get(alias)):
            val = row[alias]
            if isinstance(val, (date, datetime, dt_time)):
                return True, val
            raw_str = str(val).strip()
            if raw_str and raw_str.lower() not in _NA_PLACEHOLDERS:
                return True, val
    return False, None


def _validate_char_lengths(model_cls, payload: dict[str, Any], errors: list[str]) -> None:
    limits = _MODEL_CHAR_MAX_LENGTHS.get(model_cls, {})
    for field_name, val in payload.items():
        if isinstance(val, str):
            max_len = limits.get(field_name)
            if max_len is not None and len(val) > max_len:
                errors.append(
                    f"Field '{field_name}' exceeds maximum length of {max_len} characters."
                )


def _extract_clinical_section_payloads(row: dict, df_columns: list) -> dict[str, dict[str, Any]]:
    """Extract clinical section field dicts for a row without hitting the database."""
    field_casts: dict[str, ImportCast] = {
        'age_at_diagnosis': int,
        'outdoor_time': 'time',
        'previous_re': 'decimal',
        'previous_le': 'decimal',
        'current_re': 'decimal',
        'current_le': 'decimal',
    }

    def build_defaults(mapping, type_cast: ImportCast = str) -> dict[str, Any]:
        d: dict[str, Any] = {}
        for field, aliases in mapping.items():
            val = _get_val(row, df_columns, aliases, field_casts.get(field, type_cast))
            if val is not None:
                d[field] = val
        return d

    ocular_defaults = build_defaults(OCULAR_MAP)
    lifestyle_defaults = build_defaults(LIFESTYLE_MAP)
    env_defaults = build_defaults(ENV_MAP)
    history_defaults = build_defaults(HISTORY_MAP)
    aware_defaults = build_defaults(AWARE_MAP)

    if (val := _get_val(row, df_columns, ['amblyopia', 'amblyopia_or_strabismus'])) is not None:
        ocular_defaults['amblyopia_or_strabismus'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['diagnosed_earlier'])) is not None:
        history_defaults['diagnosed_earlier'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['power_changed_last_3yrs'])) is not None:
        history_defaults['power_changed_last_3yrs'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['aware_eye_strain'])) is not None:
        aware_defaults['aware_eye_strain'] = str(val).lower() in ['true', 'yes', '1', 'y']
    if (val := _get_val(row, df_columns, ['access_to_vision_care'])) is not None:
        aware_defaults['access_to_vision_care'] = str(val).lower() in ['true', 'yes', '1', 'y']

    return {
        'ocular': ocular_defaults,
        'lifestyle': lifestyle_defaults,
        'environment': env_defaults,
        'history': history_defaults,
        'awareness': aware_defaults,
    }


def _parse_import_date(val) -> date | None:
    if isinstance(val, datetime):
        return val.date()
    if isinstance(val, date):
        return val
    # Reject raw numbers/booleans so pandas doesn't coerce them to 1970-01-01.
    if isinstance(val, Real):
        return None
    raw = str(val).strip()
    if not raw or raw.lower() in {'nan', 'nat', 'none', 'n/a', 'na', 'denied'}:
        return None
    dayfirst = not bool(_ISO_DATE_PREFIX_RE.match(raw))
    dt = pd.to_datetime(raw, dayfirst=dayfirst, errors='coerce')
    return dt.date() if pd.notna(dt) else None


def _get_val(row, df_columns, aliases, type_cast: ImportCast = str) -> ImportValue:
    for alias in aliases:
        if alias in df_columns and pd.notna(row.get(alias)):
            try:
                val = row[alias]
                if type_cast == int:
                    num = float(val)
                    if not math.isfinite(num):
                        continue
                    return int(num)
                if type_cast == float:
                    num = float(val)
                    if not math.isfinite(num):
                        continue
                    return num
                if type_cast == 'decimal':
                    raw_dec = str(val).strip()
                    if not raw_dec or raw_dec.lower() in {'nan', 'none', 'n/a', 'na', 'denied'}:
                        continue
                    return Decimal(raw_dec)
                if type_cast == 'time':
                    if isinstance(val, dt_time):
                        return val
                    raw_time = str(val).strip()
                    if not raw_time or raw_time.lower() in {'nan', 'none', 'n/a', 'na', 'denied'}:
                        continue
                    parsed_dt = pd.to_datetime(raw_time, errors='coerce')
                    if pd.notna(parsed_dt):
                        return parsed_dt.time()
                    continue
                if type_cast == 'date':
                    parsed_date =_parse_import_date(val)
                    if parsed_date is not None:
                        return parsed_date
                    continue
                return str(val).strip()
            except (ValueError, TypeError, OverflowError, InvalidOperation):
                continue
    return None

def _is_descriptive_subheader_row(row: dict, name_col: str, df_columns: list) -> bool:
    """Detect a human-readable column description sub-header row right beneath short codes."""
    if _get_val(row, df_columns, ['age'], int) is not None:
        return False

    raw_age = str(row.get('age', '')).strip().lower()
    raw_name = str(row.get(name_col, '')).strip().lower()
    raw_gender = str(_get_val(row, df_columns, ['gender', 'sex']) or '').strip().lower()

    name_is_label = any(
        token in raw_name for token in ('name of the student', 'name of student', 'student name')
    )
    age_is_label = 'age' in raw_age
    gender_is_label = raw_gender in {'gender', 'sex'}
    matches = sum(bool(flag) for flag in (name_is_label, age_is_label, gender_is_label))
    return matches >= 2


def _parse_file_to_dataframe(file_obj):
    file_size = getattr(file_obj, 'size', None)
    if isinstance(file_size, int) and file_size > 10 * 1024 * 1024:
        raise ValueError('Import file exceeds the 10 MB limit.')

    fname = (getattr(file_obj, 'name', '') or '').lower()
    if fname.endswith('.csv'):
        df = pd.read_csv(file_obj)
    elif fname.endswith('.xlsx'):
        df = pd.read_excel(file_obj)
    elif fname.endswith('.xls'):
        raise ValueError("Legacy .xls files are not supported. Please save as .xlsx or .csv.")
    else:
        raise ValueError("Unsupported file format. Please upload CSV or Excel (.xlsx).")

    if len(df) > 10000:
        raise ValueError("Import file exceeds the maximum limit of 10,000 rows.")

    # Drop completely empty unnamed spacer columns (e.g. trailing/gap commas ',,')
    df = df.loc[
        :,
        ~(
            df.columns.astype(str).str.lower().str.startswith('unnamed:')
            & df.isna().all()
        ),
    ].copy()

    df.columns = [str(c).strip().lower().replace(' ', '_').replace('-', '_').replace('(', '').replace(')', '').replace('.', '') for c in df.columns]

    name_col = 'name'
    if 'name' not in df.columns:
        if 'student_name' in df.columns:
            name_col = 'student_name'
        else:
            raise ValueError("Missing required column: 'name' or 'student_name'")

    if 'age' not in df.columns and 'age_at_first_visit' in df.columns:
        df = df.rename(columns={'age_at_first_visit': 'age'})

    if df.columns.has_duplicates:
        dupes = sorted(set(df.columns[df.columns.duplicated()].tolist()))
        raise ValueError(f"Duplicate columns found after header normalization: {','.join(dupes)}")

    if not df.empty:
        first_row = df.iloc[0].to_dict()
        if _is_descriptive_subheader_row(first_row, name_col, list(df.columns)):
            df = df.iloc[1:].reset_index(drop=True)

    return df, name_col

def _extract_parental_myopia(row, df_columns) -> str | None:
    """Helper to resolve parental myopia from various column formats."""
    mom_val = _get_val(row, df_columns, ['mommy', 'mother_myopic'], int)
    dad_val = _get_val(row, df_columns, ['daddy', 'dadmy', 'father_myopic'], int)

    if dad_val is None and 'parental_myopia' in df_columns:
        try:
            val = row['parental_myopia']
            if pd.notna(val):
                dad_val = int(float(val))
        except (ValueError, TypeError):
            pass

    if mom_val is not None or dad_val is not None:
        is_mom, is_dad = (mom_val == 1), (dad_val == 1)
        if is_mom and is_dad:
            return 'Both'
        elif is_mom:
            return 'Mother'
        elif is_dad:
            return 'Father'
        return 'None'

    return _get_val(row, df_columns, ['parental_myopia', 'parents_myopia'])


def _validate_and_stage_row(
    row: dict,
    name_col: str,
    df_columns: list,
    existing_db_sids: set,
    seen_file_sids: set
) -> tuple[str, list[str], str, dict, date | None, dict[str, dict[str, Any]]]:
    """
    Validates a single row and classifies it:
    - 'error': Fails clinical schema or duplicate constraints.
    - 'update': Valid record matching an existing student_id in the database.
    - 'create': Valid brand-new student record.
    """
    errors: list[str] = []

    # 1. Name validation
    raw_name = str(row.get(name_col, '')).strip()
    if not raw_name or raw_name.lower() in ('nan', 'none'):
        errors.append("Student name is required.")
    elif len(raw_name) > 100:
        errors.append("Name exceeds 100 characters.")

    # 2. Pediatric Age validation (Study range: 3–25 years)
    raw_age = _get_val(row, df_columns, ['age'], int)
    if raw_age is None:
        errors.append("Valid age (integer) is required.")
    elif raw_age < 3 or raw_age > 25:
        errors.append(f"Age {raw_age} is outside the pediatric study range (3–25 years).")

    # 3. Student ID & Duplicate detection
    sid = None
    if 'student_id' in df_columns:
        val = str(row.get('student_id', '')).strip()
        if val and val.lower() != 'nan':
            sid = val
            if len(sid) > 20:
                errors.append(f"Student ID '{sid}' exceeds 20 characters.")
            elif sid in seen_file_sids:
                errors.append(f"Duplicate Student ID '{sid}' in uploaded file.")
            else:
                seen_file_sids.add(sid)

    if not sid:
        sid = f"STU-{uuid.uuid4().hex[:8].upper()}"

    # 4. Gender normalization
    gender_val = _get_val(row, df_columns, ['gender', 'sex'])
    if gender_val:
        g_lower = str(gender_val).lower()
        if g_lower in ['m', 'male', 'boy']:
            gender_val = 'Male'
        elif g_lower in ['f', 'female', 'girl']:
            gender_val = 'Female'
        else:
            gender_val = 'Other'
    else:
        gender_val = 'Other'

    # 5. Visit Date check (reject non-empty invalid dates instead of silently saving today)
    parsed_visit_date: date | None = None
    has_raw_date, raw_date_val = _raw_cell_present(row, df_columns, _DATE_ALIASES)
    if has_raw_date:
        parsed_visit_date = _parse_import_date(raw_date_val)
        if parsed_visit_date is None:
            errors.append(
                f"Invalid visit date '{raw_date_val}'. Expected a valid date (e.g., YYYY-MM-DD)."
            )
        elif parsed_visit_date > now().date():
            errors.append("Visit date cannot be in the future.")

    # 6. Numeric range validation for Student fields (prevents PositiveSmallInteger / negative DB errors)
    num_siblings_aliases = ['num_siblings', 'number_of_siblings', 'siblings']
    has_num_siblings, _ = _raw_cell_present(row, df_columns, num_siblings_aliases)
    num_siblings = _get_val(row, df_columns, num_siblings_aliases, int)
    if has_num_siblings:
        if num_siblings is None:
            errors.append("Number of siblings must be a non-negative integer.")
        elif num_siblings < 0:
            errors.append("Number of siblings cannot be negative (must be >= 0).")
        elif num_siblings > _POSITIVE_SMALLINT_MAX:
            errors.append(f"Number of siblings exceeds maximum allowed value ({_POSITIVE_SMALLINT_MAX}).")

    siblings_myopia_aliases = ['siblings_myopia', 'siblings_with_myopia']
    has_siblings_myopia, _ = _raw_cell_present(row, df_columns, siblings_myopia_aliases)
    siblings_myopia = _get_val(row, df_columns, siblings_myopia_aliases, int)
    if has_siblings_myopia:
        if siblings_myopia is None:
            errors.append("Siblings with myopia must be a non-negative integer.")
        elif siblings_myopia < 0:
            errors.append("Siblings with myopia cannot be negative (must be >= 0).")
        elif siblings_myopia > _POSITIVE_SMALLINT_MAX:
            errors.append(f"Siblings with myopia exceeds maximum allowed value ({_POSITIVE_SMALLINT_MAX}).")

    height = _get_val(row, df_columns, ['height', 'height_cm'], float)
    if height is not None and height < 0:
        errors.append("Height cannot be negative.")

    weight = _get_val(row, df_columns, ['weight', 'weight_kg'], float)
    if weight is not None and weight < 0:
        errors.append("Weight cannot be negative.")

    # 7. Stage Student & clinical section payloads and validate all CharField max_lengths / ranges
    student_candidate = {
        'name': raw_name,
        'age': raw_age,
        'school_name': _get_val(row, df_columns, ['school_name', 'school']),
        'gender': gender_val,
        'height': height,
        'weight': weight,
        'parental_myopia': _extract_parental_myopia(row, df_columns),
        'num_siblings': num_siblings,
        'birth_order': _get_val(row, df_columns, ['birth_order']),
        'siblings_myopia': siblings_myopia,
    }
    student_candidate = {k: v for k, v in student_candidate.items() if v is not None}
    _validate_char_lengths(
        Student,
        {k: v for k, v in student_candidate.items() if k != 'name'},
        errors,
    )

    clinical_sections: dict[str, dict[str, Any]] = {}
    if any(col in df_columns for col in ALL_CLINICAL_ALIASES):
        clinical_sections = _extract_clinical_section_payloads(row, df_columns)
        for section_key, model_cls in _SECTION_MODELS:
            section_data = clinical_sections.get(section_key, {})
            if section_data:
                _validate_char_lengths(model_cls, section_data, errors)

        history_data = clinical_sections.get('history', {})
        age_diag = history_data.get('age_at_diagnosis')
        if age_diag is not None and (age_diag < 0 or age_diag > _POSITIVE_SMALLINT_MAX):
            errors.append(f"Age at diagnosis must be between 0 and {_POSITIVE_SMALLINT_MAX}.")
        for dec_field in ('previous_re', 'previous_le', 'current_re', 'current_le'):
            dec_val = history_data.get(dec_field)
            if isinstance(dec_val, Decimal) and abs(dec_val) >= _DECIMAL_5_2_LIMIT:
                errors.append(f"Field '{dec_field}' exceeds numeric range (-999.99 to 999.99).")

    # Categorization
    if errors:
        row_status = 'error'
    elif sid in existing_db_sids:
        row_status = 'update'
    else:
        row_status = 'create'

    defaults = student_candidate if not errors else {}

    return row_status, errors, sid, defaults, parsed_visit_date, clinical_sections


def _bulk_upsert_clinical_sections(
    section_rows_by_key: dict[str, dict[int, dict[str, Any]]],
) -> None:
    """Batch-upsert all populated clinical section tables (at most 3 queries per section)."""
    for section_key, model_cls in _SECTION_MODELS:
        payloads_by_visit = section_rows_by_key.get(section_key)
        if not payloads_by_visit:
            continue

        existing_by_visit = {
            obj.visit_id: obj
            for obj in model_cls.objects.filter(visit_id__in=payloads_by_visit.keys())
        }
        to_create = []
        to_update = []
        dirty_fields: set[str] = set()

        for visit_id, fields_dict in payloads_by_visit.items():
            existing_obj = existing_by_visit.get(visit_id)
            if existing_obj is not None:
                for field_name, val in fields_dict.items():
                    setattr(existing_obj, field_name, val)
                    dirty_fields.add(field_name)
                to_update.append(existing_obj)
            else:
                to_create.append(model_cls(visit_id=visit_id, **fields_dict))

        if to_create:
            model_cls.objects.bulk_create(to_create, batch_size=_IMPORT_BATCH_SIZE)
        if to_update and dirty_fields:
            model_cls.objects.bulk_update(
                to_update,
                sorted(dirty_fields),
                batch_size=_IMPORT_BATCH_SIZE,
            )


def process_student_import(file_obj, user, preview=False):
    """
    Two-Phase Student Import:
    Phase 1 (preview=True): Validates, checks duplicates against DB, and returns preview stats.
    Phase 2 (preview=False): Batch-commits all valid records in a single atomic transaction.
    """
    df, name_col = _parse_file_to_dataframe(file_obj)
    df_columns = list(df.columns)

    # 1. Batch query existing student IDs in the database (1 single query)
    uploaded_sids = set()
    if 'student_id' in df_columns:
        for val in df['student_id'].dropna().astype(str).str.strip():
            if val and val.lower() != 'nan':
                uploaded_sids.add(val)

    existing_db_sids = set(
        Student.objects.filter(student_id__in=uploaded_sids).values_list('student_id', flat=True)
    )

    seen_file_sids = set()
    staged_records = []
    new_count = 0
    update_count = 0
    error_count = 0

    records = df.to_dict('records')
    for row in records:
        row_status, errors, sid, defaults, parsed_visit_date, clinical_sections = _validate_and_stage_row(
            row, name_col, df_columns, existing_db_sids, seen_file_sids
        )
        if row_status == 'error':
            error_count += 1
        elif row_status == 'update':
            update_count += 1
        else:
            new_count += 1

        clean_row = {
            k: ('' if (pd.isna(v) or (isinstance(v, float) and not math.isfinite(v))) else v)
            for k, v in row.items()
        }
        clean_row['__status'] = row_status
        clean_row['__errors'] = errors
        clean_row['__student_id'] = sid
        staged_records.append((clean_row, sid, defaults, parsed_visit_date, clinical_sections))

    # Phase 1: Preview & Staging response
    if preview:
        return {
            "preview": True,
            "summary": {
                "total_rows": len(records),
                "new_count": new_count,
                "update_count": update_count,
                "error_count": error_count,
                "can_commit": (error_count == 0),
            },
            "headers": df_columns,
            "data": [r[0] for r in staged_records[:100]],  # preview up to 100 rows
        }

    # Phase 2: Confirmation / Atomic Batch Commit
    if error_count > 0:
        raise ValueError(
            f"Cannot import: File contains {error_count} validation error(s). "
            f"Please review the preview and resolve all errors before importing."
        )

    has_clinical = any(col in df_columns for col in ALL_CLINICAL_ALIASES)
    today = now().date()
    all_sids = [sid for _, sid, _, _, _ in staged_records]

    # Single atomic transaction: all-or-nothing guarantee with O(batches) SQL queries
    with transaction.atomic():
        existing_students_by_sid = {
            s.student_id: s
            for s in Student.objects.filter(student_id__in=all_sids)
        }

        students_to_create: list[Student] = []
        students_to_update: list[Student] = []
        student_update_fields: set[str] = set()

        for _, sid, defaults, _, _ in staged_records:
            existing_student = existing_students_by_sid.get(sid)
            if existing_student is not None:
                for field_name, val in defaults.items():
                    setattr(existing_student, field_name, val)
                    student_update_fields.add(field_name)
                students_to_update.append(existing_student)
            else:
                students_to_create.append(Student(student_id=sid, **defaults))

        if students_to_create:
            Student.objects.bulk_create(students_to_create, batch_size=_IMPORT_BATCH_SIZE)
        if students_to_update and student_update_fields:
            Student.objects.bulk_update(
                students_to_update,
                sorted(student_update_fields),
                batch_size=_IMPORT_BATCH_SIZE,
            )

        created_count = len(students_to_create)
        updated_count = len(students_to_update)

        if has_clinical and staged_records:
            if any(s.pk is None for s in students_to_create):
                students_by_sid = {
                    s.student_id: s
                    for s in Student.objects.filter(student_id__in=all_sids)
                }
            else:
                students_by_sid = {
                    **existing_students_by_sid,
                    **{s.student_id: s for s in students_to_create},
                }

            student_pks = [s.pk for s in students_by_sid.values()]
            existing_visits_by_student_id = {
                v.student_id: v
                for v in ClinicalVisit.objects.filter(
                    student_id__in=student_pks,
                    visit_type='BASELINE',
                )
            }

            visits_to_create: list[ClinicalVisit] = []
            visits_to_update: list[ClinicalVisit] = []
            visit_by_sid: dict[str, ClinicalVisit] = {}
            followup_students_to_update: list[Student] = []

            for _, sid, _, parsed_visit_date, _ in staged_records:
                student = students_by_sid[sid]
                visit_date = parsed_visit_date if isinstance(parsed_visit_date, date) else today
                existing_visit = existing_visits_by_student_id.get(student.pk)

                if existing_visit is not None:
                    if isinstance(parsed_visit_date, date):
                        existing_visit.visit_date = parsed_visit_date
                    if existing_visit.status not in ('validated', 'locked'):
                        existing_visit.status = 'submitted'
                    visits_to_update.append(existing_visit)
                    visit = existing_visit
                else:
                    visit = ClinicalVisit(
                        student=student,
                        visit_type='BASELINE',
                        visit_date=visit_date,
                        created_by=user,
                        status='submitted',
                    )
                    visits_to_create.append(visit)

                visit_by_sid[sid] = visit

                if visit.status in ('submitted', 'validated', 'locked'):
                    candidate_followup = visit.visit_date + timedelta(days=180)
                    if not student.next_follow_up_date or candidate_followup > student.next_follow_up_date:
                        student.next_follow_up_date = candidate_followup
                        followup_students_to_update.append(student)

            if visits_to_create:
                ClinicalVisit.objects.bulk_create(visits_to_create, batch_size=_IMPORT_BATCH_SIZE)
            if visits_to_update:
                ClinicalVisit.objects.bulk_update(
                    visits_to_update,
                    ['visit_date', 'status'],
                    batch_size=_IMPORT_BATCH_SIZE,
                )
            if followup_students_to_update:
                Student.objects.bulk_update(
                    followup_students_to_update,
                    ['next_follow_up_date'],
                    batch_size=_IMPORT_BATCH_SIZE,
                )

            if any(v.pk is None for v in visits_to_create):
                refreshed_visits = {
                    v.student_id: v
                    for v in ClinicalVisit.objects.filter(
                        student_id__in=student_pks,
                        visit_type='BASELINE',
                    )
                }
                visit_by_sid = {
                    sid: refreshed_visits[students_by_sid[sid].pk]
                    for sid in visit_by_sid
                }

            section_rows_by_key: dict[str, dict[int, dict[str, Any]]] = {
                section_key: {} for section_key, _ in _SECTION_MODELS
            }
            for _, sid, _, _, clinical_sections in staged_records:
                visit_id = visit_by_sid[sid].pk
                for section_key, _ in _SECTION_MODELS:
                    section_data = clinical_sections.get(section_key)
                    if section_data:
                        section_rows_by_key[section_key][visit_id] = section_data

            _bulk_upsert_clinical_sections(section_rows_by_key)

        transaction.on_commit(Student._invalidate_face_encoding_cache)

    return {
        "message": f"Import complete. Successfully created {created_count} new student(s) and updated {updated_count} existing record(s).",
        "created": created_count,
        "updated": updated_count,
    }


def _process_clinical_sections(row, visit, df_columns):
    """Populates clinical exam and questionnaire child tables for a single visit."""
    section_payloads = _extract_clinical_section_payloads(row, df_columns)
    for section_key, model_cls in _SECTION_MODELS:
        defaults = section_payloads.get(section_key)
        if defaults:
            model_cls.objects.update_or_create(visit=visit, defaults=defaults)
