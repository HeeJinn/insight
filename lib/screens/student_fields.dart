import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/student.dart';
import '../providers/sessions_provider.dart';
import '../services/session_clock.dart';
import '../ui/insight_ui.dart';

/// Shared by enrollment and the student card: choose a program or year
/// level from an action sheet. Null when dismissed.
Future<String?> pickProgram(BuildContext context, String? current) => _pick(
  context,
  'Program',
  [for (final p in programs) (label: p, value: p, on: p == current)],
);

Future<int?> pickYearLevel(BuildContext context, int? current) =>
    _pick(context, 'Year Level', [
      for (var y = 1; y <= maxYearLevel; y++)
        (label: yearLevelLabel(y), value: y, on: y == current),
    ]);

Future<T?> _pick<T>(
  BuildContext context,
  String title,
  List<({String label, T value, bool on})> options,
) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (context) => CupertinoActionSheet(
      title: Text(title),
      actions: [
        for (final o in options)
          CupertinoActionSheetAction(
            isDefaultAction: o.on,
            onPressed: () => Navigator.of(context).pop(o.value),
            child: Text(o.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
    ),
  );
}

/// Shared by enrollment and the student card: the sessions a student can
/// check in to. Those listing their section ([group]) are included already;
/// the rest are ticked one by one, for irregular students. [picked] holds
/// the ids of the individually ticked sessions.
class SubjectsSection extends ConsumerWidget {
  const SubjectsSection({
    super.key,
    required this.group,
    required this.picked,
    required this.onToggle,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
  });

  final String? group;
  final Set<String> picked;
  final void Function(String sessionId, bool on) onToggle;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sessions = ref
        .watch(sessionsProvider)
        .where((s) => !s.isOneOff || !s.date!.isBefore(today));
    if (sessions.isEmpty) return const SizedBox.shrink();

    return InsightListSection(
      header: 'Subjects',
      footer:
          "Sessions for the student's section are included. Tick any "
          'others they take.',
      margin: margin,
      dividerInset: 16,
      children: [
        for (final s in sessions)
          () {
            final bySection = s.sections.contains(group);
            final on = bySection || picked.contains(s.id);
            return InsightRow(
              title: s.title,
              subtitle: [
                if (bySection) 'With their section',
                formatRecurrence(s, now),
                formatSessionRange(s),
              ].join(' · '),
              showChevron: false,
              trailing: on
                  ? Icon(
                      CupertinoIcons.checkmark,
                      size: 17,
                      color:
                          (bySection
                                  ? InsightColors.tertiaryLabel
                                  : InsightColors.accent)
                              .resolveFrom(context),
                    )
                  : null,
              onTap: bySection
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onToggle(s.id, !on);
                    },
            );
          }(),
      ],
    );
  }
}

/// Trimmed and upper-cased, or null when blank.
String? cleanSection(String text) {
  final s = text.trim().toUpperCase();
  return s.isEmpty ? null : s;
}
