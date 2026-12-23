import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/responsive_layout.dart';
import 'package:mobile/features/clinical_entry/presentation/clinical_form_state.dart';

/// Shared date selector matching Web's read-only today + optional backdate switch.
class VisitDateSelectorCard extends StatelessWidget {
  final ClinicalFormData form;
  final VoidCallback onChanged;

  const VisitDateSelectorCard({
    super.key,
    required this.form,
    required this.onChanged,
  });

  Future<void> _pickDate(BuildContext context) async {
    if (!form.backdateVisit) return;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: form.visitDate.isAfter(now) ? now : form.visitDate,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked != null) {
      form.visitDate = picked;
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.mutedTextColor(context);
    final accent = AppTheme.accentColor(context);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: Theme.of(context).dividerColor.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.event_outlined, size: 20, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: form.backdateVisit ? () => _pickDate(context) : null,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Visit Date',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                          Text(
                            form.formattedVisitDate,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: form.backdateVisit ? accent : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Backdate',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                    Switch.adaptive(
                      value: form.backdateVisit,
                      activeTrackColor: AppTheme.primaryColor,
                      onChanged: (enabled) {
                        form.backdateVisit = enabled;
                        if (!enabled) {
                          form.visitDate = DateTime.now();
                        }
                        onChanged();
                        if (enabled) {
                          _pickDate(context);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
            if (form.backdateVisit)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _pickDate(context),
                  icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                  label: const Text('Change Historical Date'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Complete Section F (Ocular Examination) shared between Baseline & Follow-up.
class OcularExamSection extends StatelessWidget {
  final ClinicalFormData form;
  final VoidCallback onChanged;

  const OcularExamSection({
    super.key,
    required this.form,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionLabel('Visual Acuity (Uncorrected Snellen)'),
        const SizedBox(height: 10),
        ResponsiveFieldPair(
          first: _AcuityInputField(
            controller: form.vaRightController,
            label: 'UCVA Right Eye (OD)',
            hint: 'e.g. 6/6',
            onChanged: onChanged,
          ),
          second: _AcuityInputField(
            controller: form.vaLeftController,
            label: 'UCVA Left Eye (OS)',
            hint: 'e.g. 6/6',
            onChanged: onChanged,
          ),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Best Corrected Visual Acuity (BCVA)'),
        const SizedBox(height: 10),
        ResponsiveFieldPair(
          first: _AcuityInputField(
            controller: form.bcvaRightController,
            label: 'BCVA Right Eye (OD)',
            hint: 'e.g. 6/6',
            onChanged: onChanged,
          ),
          second: _AcuityInputField(
            controller: form.bcvaLeftController,
            label: 'BCVA Left Eye (OS)',
            hint: 'e.g. 6/6',
            onChanged: onChanged,
          ),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Spherical Power (Diopters: e.g. -1.25)'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.sphereRightController,
          leftController: form.sphereLeftController,
          rightLabel: 'Sphere OD (Right)',
          leftLabel: 'Sphere OS (Left)',
          hint: '-1.25',
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Cycloplegic Auto-Refraction (SE)'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.cycloRightController,
          leftController: form.cycloLeftController,
          rightLabel: 'Cyclo OD (Right)',
          leftLabel: 'Cyclo OS (Left)',
          hint: '-1.50',
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Axial Length (Optical Biometry - mm)'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.axialRightController,
          leftController: form.axialLeftController,
          rightLabel: 'Axial OD (mm)',
          leftLabel: 'Axial OS (mm)',
          hint: '23.50',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Corneal Curvature (K Readings)'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.cornealKRightController,
          leftController: form.cornealKLeftController,
          rightLabel: 'K Reading OD',
          leftLabel: 'K Reading OS',
          hint: '43.50',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Central Corneal Thickness (μm)'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.cctRightController,
          leftController: form.cctLeftController,
          rightLabel: 'CCT OD (μm)',
          leftLabel: 'CCT OS (μm)',
          hint: '545',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: 18),
        const _SectionLabel('Anterior Segment Findings (Torch light)'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.anteriorSegRightController,
          leftController: form.anteriorSegLeftController,
          rightLabel: 'Anterior OD',
          leftLabel: 'Anterior OS',
          hint: 'e.g. Normal',
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Presence of Amblyopia / Strabismus'),
          value: form.amblyopiaOrStrabismus,
          activeThumbColor: AppTheme.primaryColor,
          onChanged: (val) {
            form.amblyopiaOrStrabismus = val;
            onChanged();
          },
        ),
        const SizedBox(height: 10),
        const _SectionLabel('Fundus Examination Findings'),
        const SizedBox(height: 10),
        _EyeTextPair(
          rightController: form.fundusRightController,
          leftController: form.fundusLeftController,
          rightLabel: 'Fundus OD (Right)',
          leftLabel: 'Fundus OS (Left)',
          hint: 'Findings or numeric',
          keyboardType: TextInputType.text,
        ),
      ],
    );
  }
}

/// Complete Section B (Behavioral & Lifestyle) matching Web field options.
class LifestyleSection extends StatelessWidget {
  final ClinicalFormData form;
  final VoidCallback onChanged;

  const LifestyleSection({
    super.key,
    required this.form,
    required this.onChanged,
  });

  Future<void> _pickOutdoorTime(BuildContext context) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: form.outdoorTime ?? const TimeOfDay(hour: 16, minute: 30),
    );
    if (picked != null) {
      form.outdoorTime = picked;
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = AppTheme.mutedTextColor(context);
    final accent = AppTheme.accentColor(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Time of Daily Outdoor Activity (TimeField)
        InkWell(
          onTap: () => _pickOutdoorTime(context),
          borderRadius: BorderRadius.circular(10),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: 'Time of Daily Outdoor Activity',
              prefixIcon: const Icon(Icons.access_time),
              suffixIcon: form.outdoorTime != null
                  ? IconButton(
                      tooltip: 'Clear time',
                      icon: Icon(Icons.close, size: 18, color: muted),
                      onPressed: () {
                        form.outdoorTime = null;
                        onChanged();
                      },
                    )
                  : Icon(Icons.schedule, color: accent),
            ),
            child: Text(
              form.formattedOutdoorTime ?? 'Tap to select time (optional)',
              style: TextStyle(color: form.outdoorTime == null ? muted : null),
            ),
          ),
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Daily Outdoor Activity',
          icon: Icons.wb_sunny_outlined,
          value: form.outdoorDuration,
          options: ClinicalFormOptions.outdoorDurations,
          allowNull: false,
          onChanged: (val) {
            form.outdoorDuration = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Average Daily Sun Exposure',
          icon: Icons.light_mode_outlined,
          value: form.sunExposure,
          options: ClinicalFormOptions.sunExposures,
          onChanged: (val) {
            form.sunExposure = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Near-Work Reading Duration',
          icon: Icons.menu_book_outlined,
          value: form.nearWorkHours,
          options: ClinicalFormOptions.nearWorkHours,
          allowNull: false,
          onChanged: (val) {
            form.nearWorkHours = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Daily Digital Screen Time',
          icon: Icons.smartphone,
          value: form.screenTime,
          options: ClinicalFormOptions.screenTimes,
          allowNull: false,
          onChanged: (val) {
            form.screenTime = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Primary Digital Device',
          icon: Icons.devices,
          value: form.primaryDevice,
          options: ClinicalFormOptions.primaryDevices,
          allowNull: false,
          onChanged: (val) {
            form.primaryDevice = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Usual Reading / Viewing Distance',
          icon: Icons.straighten,
          value: form.readingDistance,
          options: ClinicalFormOptions.readingDistances,
          allowNull: false,
          onChanged: (val) {
            form.readingDistance = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Viewing Posture Ratio (Distance/Height)',
          icon: Icons.accessibility_new_outlined,
          value: form.viewingPostureRatio,
          options: ClinicalFormOptions.viewingPostures,
          onChanged: (val) {
            form.viewingPostureRatio = val;
            onChanged();
          },
        ),
        const SizedBox(height: 16),
        _MultiSelectFilterGroup(
          title: 'Dietary Habits',
          options: ClinicalFormOptions.dietaryHabits,
          selected: form.dietaryHabits,
          otherController: form.dietaryOtherController,
          otherHint: 'Specify other dietary habit',
          onChanged: onChanged,
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Average Sleep Duration per Night',
          icon: Icons.bedtime_outlined,
          value: form.sleepDuration,
          options: ClinicalFormOptions.sleepDurations,
          onChanged: (val) {
            form.sleepDuration = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Usual Bedtime',
          icon: Icons.nights_stay_outlined,
          value: form.usualBedtime,
          options: ClinicalFormOptions.usualBedtimes,
          onChanged: (val) {
            form.usualBedtime = val;
            onChanged();
          },
        ),
      ],
    );
  }
}

/// Complete Section C (Environmental Factors) matching Web options.
class EnvironmentSection extends StatelessWidget {
  final ClinicalFormData form;
  final VoidCallback onChanged;

  const EnvironmentSection({
    super.key,
    required this.form,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NullableOptionDropdown(
          label: 'School Type (Urban / Rural)',
          icon: Icons.apartment,
          value: form.schoolType,
          options: ClinicalFormOptions.schoolTypes,
          allowNull: false,
          onChanged: (val) {
            form.schoolType = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Classroom Strength',
          icon: Icons.groups_outlined,
          value: form.classroomStrength,
          options: ClinicalFormOptions.classroomStrengths,
          onChanged: (val) {
            form.classroomStrength = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Seating Position in Classroom',
          icon: Icons.event_seat_outlined,
          value: form.seatingPosition,
          options: ClinicalFormOptions.seatingPositions,
          onChanged: (val) {
            form.seatingPosition = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _PairedOptionDropdown(
          label: 'Teaching Methodology',
          icon: Icons.cast_for_education_outlined,
          value: form.teachingMethodology,
          options: ClinicalFormOptions.teachingMethodologies,
          onChanged: (val) {
            form.teachingMethodology = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Study Environment Lighting',
          icon: Icons.lightbulb_outline,
          value: form.lighting,
          options: ClinicalFormOptions.lightingConditions,
          allowNull: false,
          onChanged: (val) {
            form.lighting = val;
            onChanged();
          },
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Source of Sunlight in Study Area',
          icon: Icons.wb_twilight_outlined,
          value: form.sunlightSource,
          options: ClinicalFormOptions.sunlightSources,
          onChanged: (val) {
            form.sunlightSource = val;
            onChanged();
          },
        ),
      ],
    );
  }
}

/// Complete Section D (Clinical History) matching Web conditional history & power fields.
class ClinicalHistorySection extends StatelessWidget {
  final ClinicalFormData form;
  final VoidCallback onChanged;

  const ClinicalHistorySection({
    super.key,
    required this.form,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Diagnosed with Refractive Error Earlier?'),
          subtitle: const Text(
            'Has the student previously worn corrective lenses?',
          ),
          value: form.diagnosedEarlier,
          activeThumbColor: AppTheme.primaryColor,
          onChanged: (val) {
            form.diagnosedEarlier = val;
            onChanged();
          },
        ),
        if (form.diagnosedEarlier) ...[
          const SizedBox(height: 8),
          TextFormField(
            controller: form.ageAtDiagnosisController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Age at First Diagnosis (Years)',
              prefixIcon: Icon(Icons.history_outlined),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Power Changed in Last 3 Years?'),
            subtitle: const Text(
              'Noticeable worsening or prescription increase',
            ),
            value: form.powerChangedLast3Yrs,
            activeThumbColor: AppTheme.primaryColor,
            onChanged: (val) {
              form.powerChangedLast3Yrs = val;
              onChanged();
            },
          ),
          const SizedBox(height: 8),
          _NullableOptionDropdown(
            label: 'Spectacle Wear Compliance',
            icon: Icons.remove_red_eye_outlined,
            value: form.compliance,
            options: ClinicalFormOptions.spectacleCompliance,
            allowNull: false,
            onChanged: (val) {
              form.compliance = val;
              onChanged();
            },
          ),
          const SizedBox(height: 16),
          const _SectionLabel('Previous Prescription Power (Diopters)'),
          const SizedBox(height: 8),
          _EyeTextPair(
            rightController: form.previousReController,
            leftController: form.previousLeController,
            rightLabel: 'Previous RE',
            leftLabel: 'Previous LE',
            hint: '-1.00',
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
          ),
          const SizedBox(height: 16),
          const _SectionLabel('Current Prescription Power (Diopters)'),
          const SizedBox(height: 8),
          _EyeTextPair(
            rightController: form.currentReController,
            leftController: form.currentLeController,
            rightLabel: 'Current RE',
            leftLabel: 'Current LE',
            hint: '-1.50',
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
          ),
        ],
      ],
    );
  }
}

/// Complete Section E (Awareness & Safety) matching Web fields.
class AwarenessSection extends StatelessWidget {
  final ClinicalFormData form;
  final VoidCallback onChanged;

  const AwarenessSection({
    super.key,
    required this.form,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          elevation: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 14.0,
              vertical: 8.0,
            ),
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Access to Vision Care in Your Area?'),
                  value: form.accessToVisionCare,
                  activeThumbColor: AppTheme.primaryColor,
                  onChanged: (val) {
                    form.accessToVisionCare = val;
                    onChanged();
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Aware of Digital Eye Strain Symptoms?'),
                  subtitle: const Text('Blurring, headache, or watering eyes'),
                  value: form.awareEyeStrain,
                  activeThumbColor: AppTheme.primaryColor,
                  onChanged: (val) {
                    form.awareEyeStrain = val;
                    onChanged();
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _NullableOptionDropdown(
          label: 'Follows Preventive Measures?',
          icon: Icons.health_and_safety_outlined,
          value: form.followsPreventiveMeasures,
          options: ClinicalFormOptions.preventiveMeasures,
          onChanged: (val) {
            form.followsPreventiveMeasures = val;
            onChanged();
          },
        ),
        const SizedBox(height: 16),
        _MultiSelectFilterGroup(
          title: 'Source of Awareness (if any)',
          options: ClinicalFormOptions.awarenessSources,
          selected: form.sourceOfAwareness,
          otherController: form.sourceOtherController,
          otherHint: 'Specify other awareness source',
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
    );
  }
}

class _AcuityInputField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final VoidCallback onChanged;

  const _AcuityInputField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: PopupMenuButton<String>(
          tooltip: 'Pick Snellen value',
          icon: const Icon(Icons.arrow_drop_down),
          onSelected: (preset) {
            controller.text = preset;
            onChanged();
          },
          itemBuilder: (_) => ClinicalFormOptions.vaPresets
              .map((v) => PopupMenuItem<String>(value: v, child: Text(v)))
              .toList(),
        ),
      ),
    );
  }
}

class _EyeTextPair extends StatelessWidget {
  final TextEditingController rightController;
  final TextEditingController leftController;
  final String rightLabel;
  final String leftLabel;
  final String hint;
  final TextInputType keyboardType;

  const _EyeTextPair({
    required this.rightController,
    required this.leftController,
    required this.rightLabel,
    required this.leftLabel,
    required this.hint,
    required this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return ResponsiveFieldPair(
      first: TextFormField(
        controller: rightController,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: rightLabel, hintText: hint),
      ),
      second: TextFormField(
        controller: leftController,
        keyboardType: keyboardType,
        decoration: InputDecoration(labelText: leftLabel, hintText: hint),
      ),
    );
  }
}

class _NullableOptionDropdown extends StatelessWidget {
  final String label;
  final IconData icon;
  final String? value;
  final List<String> options;
  final bool allowNull;
  final ValueChanged<String?> onChanged;

  const _NullableOptionDropdown({
    required this.label,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
    this.allowNull = true,
  });

  @override
  Widget build(BuildContext context) {
    final safeValue = (value != null && options.contains(value)) ? value : null;
    final items = <DropdownMenuItem<String?>>[
      if (allowNull)
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('Not specified'),
        ),
      ...options.map(
        (opt) => DropdownMenuItem<String?>(value: opt, child: Text(opt)),
      ),
    ];

    return DropdownButtonFormField<String?>(
      initialValue: allowNull ? safeValue : (safeValue ?? options.first),
      isExpanded: true,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: items,
      onChanged: onChanged,
    );
  }
}

class _PairedOptionDropdown extends StatelessWidget {
  final String label;
  final IconData icon;
  final String? value;
  final List<({String value, String label})> options;
  final ValueChanged<String?> onChanged;

  const _PairedOptionDropdown({
    required this.label,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final validValues = options.map((e) => e.value).toSet();
    final safeValue = (value != null && validValues.contains(value))
        ? value
        : null;

    return DropdownButtonFormField<String?>(
      initialValue: safeValue,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('Not specified'),
        ),
        ...options.map(
          (opt) => DropdownMenuItem<String?>(
            value: opt.value,
            child: Text(opt.label),
          ),
        ),
      ],
      onChanged: onChanged,
    );
  }
}

class _MultiSelectFilterGroup extends StatelessWidget {
  final String title;
  final List<String> options;
  final Set<String> selected;
  final TextEditingController otherController;
  final String otherHint;
  final VoidCallback onChanged;

  const _MultiSelectFilterGroup({
    required this.title,
    required this.options,
    required this.selected,
    required this.otherController,
    required this.otherHint,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accentColor(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isChecked = selected.contains(option);
            return FilterChip(
              label: Text(option),
              selected: isChecked,
              selectedColor: accent.withValues(alpha: 0.18),
              checkmarkColor: accent,
              onSelected: (picked) {
                if (picked) {
                  selected.add(option);
                } else {
                  selected.remove(option);
                }
                onChanged();
              },
            );
          }).toList(),
        ),
        if (selected.contains('Other')) ...[
          const SizedBox(height: 10),
          TextFormField(
            controller: otherController,
            decoration: InputDecoration(
              labelText: otherHint,
              prefixIcon: const Icon(Icons.edit_note_outlined),
            ),
          ),
        ],
      ],
    );
  }
}

/// Sticky bottom bar for wizard Continue/Submit and Back controls so they stay
/// reachable without scrolling past long clinical sections.
class WizardNavigationBar extends StatelessWidget {
  final int currentStep;
  final String primaryLabel;
  final bool isSubmitting;
  final VoidCallback onContinue;
  final VoidCallback onBack;

  const WizardNavigationBar({
    super.key,
    required this.currentStep,
    required this.primaryLabel,
    required this.isSubmitting,
    required this.onContinue,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Material(
      color: isDark ? AppTheme.darkCard : AppTheme.lightCard,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.grey.shade300,
            ),
          ),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(140, 48),
              ),
              onPressed: isSubmitting ? null : onContinue,
              child: isSubmitting
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(primaryLabel),
            ),
            if (currentStep > 0)
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(100, 48),
                ),
                onPressed: isSubmitting ? null : onBack,
                child: const Text('Back'),
              ),
          ],
        ),
      ),
    );
  }
}
