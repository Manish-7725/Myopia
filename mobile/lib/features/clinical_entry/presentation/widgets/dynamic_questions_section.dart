import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/clinical_entry/data/clinical_entry_repository.dart';

class DynamicQuestionsController {
  final List<DynamicFormQuestion> _questions = [];
  final Map<int, TextEditingController> _textControllers = {};
  final Map<int, String> booleanAnswers = {};

  List<DynamicFormQuestion> get questions => List.unmodifiable(_questions);

  void setQuestions(List<DynamicFormQuestion> loaded) {
    _questions
      ..clear()
      ..addAll(loaded.where((q) => q.isActive));
  }

  List<DynamicFormQuestion> forSections(Iterable<String> sections) {
    final normalized = sections.map((s) => s.toUpperCase()).toSet();
    return _questions.where((q) => normalized.contains(q.section)).toList();
  }

  TextEditingController controllerFor(int questionId) {
    return _textControllers.putIfAbsent(questionId, TextEditingController.new);
  }

  Map<String, String> buildPayload() {
    final result = <String, String>{};
    for (final q in _questions) {
      if (q.inputType == 'boolean') {
        final answer = booleanAnswers[q.id];
        if (answer != null && answer.isNotEmpty) {
          result[q.label] = answer;
        }
      } else {
        final text = _textControllers[q.id]?.text.trim() ?? '';
        if (text.isNotEmpty) {
          result[q.label] = text;
        }
      }
    }
    return result;
  }

  void dispose() {
    for (final controller in _textControllers.values) {
      controller.dispose();
    }
    _textControllers.clear();
  }
}

class DynamicQuestionsSection extends StatelessWidget {
  final DynamicQuestionsController controller;
  final List<String> sections;
  final VoidCallback onChanged;

  const DynamicQuestionsSection({
    super.key,
    required this.controller,
    required this.sections,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final sectionQuestions = controller.forSections(sections);
    if (sectionQuestions.isEmpty) {
      return const SizedBox.shrink();
    }

    final accent = AppTheme.accentColor(context);
    final muted = AppTheme.mutedTextColor(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        Text(
          'Additional Study Questions',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: accent,
          ),
        ),
        const SizedBox(height: 10),
        for (final q in sectionQuestions) ...[
          _buildQuestionField(context, q, muted),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _buildQuestionField(
    BuildContext context,
    DynamicFormQuestion q,
    Color muted,
  ) {
    if (q.inputType == 'boolean') {
      final selected = controller.booleanAnswers[q.id];
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(
            color: muted.withValues(alpha: 0.3),
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              q.label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ['Yes', 'No'].map((option) {
                final isSelected = selected == option;
                return ChoiceChip(
                  label: Text(option),
                  selected: isSelected,
                  onSelected: (checked) {
                    if (checked) {
                      controller.booleanAnswers[q.id] = option;
                    } else {
                      controller.booleanAnswers.remove(q.id);
                    }
                    onChanged();
                  },
                );
              }).toList(),
            ),
          ],
        ),
      );
    }

    final isNumber = q.inputType == 'number';
    final isTextarea = q.inputType == 'textarea';
    return TextFormField(
      controller: controller.controllerFor(q.id),
      keyboardType: isNumber
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : (isTextarea ? TextInputType.multiline : TextInputType.text),
      minLines: isTextarea ? 2 : 1,
      maxLines: isTextarea ? 4 : 1,
      decoration: InputDecoration(
        labelText: q.label,
      ),
    );
  }
}
