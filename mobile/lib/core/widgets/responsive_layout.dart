import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';

/// Places [first] and [second] side-by-side when space and text scale allow,
/// and stacks them vertically on compact phones or enlarged OS text scales.
class ResponsiveFieldPair extends StatelessWidget {
  final Widget first;
  final Widget second;
  final double gap;
  final double minTwoColumnWidth;

  const ResponsiveFieldPair({
    super.key,
    required this.first,
    required this.second,
    this.gap = 12,
    this.minTwoColumnWidth = 290,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = AppTheme.textScaleFactor(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final stackVertically =
            constraints.maxWidth < minTwoColumnWidth || textScale >= 1.35;
        if (stackVertically) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, SizedBox(height: gap), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            SizedBox(width: gap),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// Renders a wrapping clinical label/value pair with light/dark theme contrast.
class LabeledValueRow extends StatelessWidget {
  final String label;
  final String value;
  final double fontSize;
  final FontWeight valueWeight;
  final Color? valueColor;
  final EdgeInsetsGeometry padding;

  const LabeledValueRow({
    super.key,
    required this.label,
    required this.value,
    this.fontSize = 13,
    this.valueWeight = FontWeight.bold,
    this.valueColor,
    this.padding = const EdgeInsets.symmetric(vertical: 4.0),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: AppTheme.mutedTextColor(context),
                fontSize: fontSize,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: valueWeight,
                fontSize: fontSize,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 6-digit OTP input whose letter spacing adapts to screen width and font scale.
class AdaptiveOtpTextField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted;

  const AdaptiveOtpTextField({
    super.key,
    required this.controller,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = AppTheme.textScaleFactor(context);
    final isDark = AppTheme.isDark(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final innerWidth = math.max(120.0, constraints.maxWidth - 40.0);
        final fontSize = innerWidth < 260 ? 22.0 : 28.0;
        final charWidth = fontSize * textScale;
        final maxSpacing = math.max(2.0, (innerWidth - (charWidth * 6)) / 6.0);
        final spacing = math.min(18.0, maxSpacing);

        return TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          maxLength: 6,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            letterSpacing: spacing,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '000000',
            hintStyle: TextStyle(
              color: isDark
                  ? const Color(0xFF475569)
                  : const Color(0xFFCBD5E1),
              letterSpacing: spacing,
            ),
          ),
          onSubmitted: onSubmitted,
        );
      },
    );
  }
}
