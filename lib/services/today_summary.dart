import '../models/attendance.dart';
import '../models/session_entry.dart';
import '../models/student.dart';
import 'session_clock.dart';

/// The figures behind the admin Today screen, computed from local records.
class TodaySummary {
  TodaySummary._({
    required this.now,
    required this.active,
    required this.next,
    required this.todaysRecords,
    required this.activeRecords,
    required this.checkedInToday,
    required this.lateToday,
    required this.enrolled,
    required this.onListNow,
    required this.averageScanMs,
    required this.notCheckedIn,
    required this.excusedNow,
  });

  factory TodaySummary.compute({
    required List<Student> students,
    required Iterable<Attendance> attendance,
    required List<SessionEntry> sessions,
    required DateTime now,
  }) {
    final active = activeSessionAt(sessions, now);
    final byTitle = {for (final s in sessions) s.title: s};

    final todaysAll =
        attendance.where((a) => isSameDay(a.timestamp, now)).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    // Excused records account for a student without counting as present.
    final todays = todaysAll.where((a) => !a.excused).toList();

    // "Now" means the running session, or today's general check-ins when
    // there is no schedule at all.
    final nowTitle = active?.title;
    final noSessionNow = sessions.isNotEmpty && active == null;
    final activeRecords = noSessionNow
        ? const <Attendance>[]
        : todays.where((a) => a.sessionTitle == nowTitle).toList();
    final excusedIds = noSessionNow
        ? const <String>{}
        : todaysAll
              .where((a) => a.excused && a.sessionTitle == nowTitle)
              .map((a) => a.studentId)
              .toSet();

    final late = todays.where((a) {
      final s = byTitle[a.sessionTitle];
      return s != null && isLateFor(s, a.timestamp);
    }).length;

    final latencies = todays
        .map((a) => a.latencyMs)
        .whereType<int>()
        .toList(growable: false);

    final presentIds = activeRecords.map((a) => a.studentId).toSet();
    final missing =
        students
            .where((s) => !presentIds.contains(s.id))
            .where((s) => !excusedIds.contains(s.id))
            .where((s) => active?.admits(s) ?? true)
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );

    return TodaySummary._(
      now: now,
      active: active,
      next: nextSessionAfter(sessions, now),
      todaysRecords: todays,
      activeRecords: activeRecords,
      checkedInToday: todays.map((a) => a.studentId).toSet().length,
      lateToday: late,
      enrolled: students.length,
      onListNow: active?.headcount(students) ?? students.length,
      averageScanMs: latencies.isEmpty
          ? null
          : latencies.reduce((a, b) => a + b) ~/ latencies.length,
      notCheckedIn: missing,
      excusedNow: excusedIds.length,
    );
  }

  final DateTime now;
  final SessionEntry? active;
  final SessionEntry? next;

  /// Every check-in today, newest first.
  final List<Attendance> todaysRecords;

  /// Check-ins for the running session (or general ones with no schedule).
  final List<Attendance> activeRecords;

  /// Distinct students with at least one check-in today.
  final int checkedInToday;
  final int lateToday;
  final int enrolled;

  /// Students on the running session's class list, or everyone enrolled
  /// when no session is running.
  final int onListNow;
  final int? averageScanMs;

  /// Students on the running session's class list (everyone enrolled when
  /// no session is running) without a check-in for it.
  final List<Student> notCheckedIn;

  /// Students excused from the running session.
  final int excusedNow;

  int get presentNow => activeRecords.map((a) => a.studentId).toSet().length;

  /// [onListNow] less anyone excused.
  int get expectedNow => onListNow - excusedNow;
}
