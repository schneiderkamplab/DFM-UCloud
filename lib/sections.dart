import 'package:flutter/material.dart';

/// Groups related settings without relying on whitespace between controls.
class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, this.children, {this.action, super.key});
  final String title;
  final List<Widget> children;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title.isNotEmpty) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    ?action,
                  ],
                ),
                const SizedBox(height: 10),
              ],
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class SettingDetail extends StatelessWidget {
  const SettingDetail(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 10,
      runSpacing: 4,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class SettingNotice extends StatelessWidget {
  const SettingNotice(this.text, {this.warning = false, super.key});
  final String text;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: warning
          ? Theme.of(context).colorScheme.errorContainer
          : Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: TextStyle(
        height: 1.35,
        fontSize: 13,
        color: warning
            ? Theme.of(context).colorScheme.onErrorContainer
            : Theme.of(context).colorScheme.onSecondaryContainer,
      ),
    ),
  );
}

/// Compact third-level navigation. Never shrink a label below the user's text size.
class Subtabs extends StatelessWidget {
  const Subtabs(
    this.labels,
    this.index,
    this.onChanged, {
    this.short,
    this.counts,
    super.key,
  });
  final List<String> labels;
  final List<String>? short, counts;
  final int index;
  final ValueChanged<int>? onChanged;
  @override
  Widget build(BuildContext context) {
    // Alerts measure their children intrinsically. Fixed labels can scroll
    // without measuring the parent constraints with a LayoutBuilder.
    if (short == null) return _tabs(context, MediaQuery.sizeOf(context).width);
    return LayoutBuilder(
      builder: (context, constraints) => _tabs(context, constraints.maxWidth),
    );
  }

  Widget _tabs(BuildContext context, double width) {
    final compact =
        width < 500 || MediaQuery.textScalerOf(context).scale(14) > 17;
    final titles = compact ? short ?? labels : labels;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<int>(
            style: SegmentedButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 19),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            showSelectedIcon: false,
            segments: [
              for (final (i, label) in titles.indexed)
                ButtonSegment(
                  value: i,
                  label: counts == null
                      ? Text(label)
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [Text(label), Text(' ${counts![i]}')],
                        ),
                  tooltip: labels[i],
                ),
            ],
            selected: {index},
            onSelectionChanged: onChanged == null
                ? null
                : (values) => onChanged!(values.single),
          ),
        ),
      ),
    );
  }
}
