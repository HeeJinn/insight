import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insight/models/session_entry.dart';
import 'package:insight/models/student.dart';
import 'package:insight/providers/sessions_provider.dart';
import 'package:insight/screens/session_editor.dart';
import 'package:insight/screens/sessions_screen.dart';
import 'package:insight/services/session_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  // Sunday 27 September 2026.
  DateTime at(int day, int h, int m) => DateTime(2026, 9, day, h, m);

  const mwf = SessionEntry(
    id: 'mwf',
    title: 'CS 101',
    room: '204',
    startMinuteOfDay: 9 * 60,
    endMinuteOfDay: 10 * 60 + 30,
    expected: 0,
    weekdays: {1, 3, 5},
    lateAfterMinutes: 10,
  );

  group('SessionEntry', () {
    test('sessions saved before repeat days run every day', () {
      final legacy = SessionEntry.fromJson({
        'id': 'x',
        'title': 'Old',
        'room': '',
        'startMinuteOfDay': 480,
        'endMinuteOfDay': 540,
        'expected': 3,
      });
      expect(legacy.weekdays, SessionEntry.everyDay);
      expect(legacy.isOneOff, isFalse);
      expect(legacy.lateAfterMinutes, SessionEntry.defaultLateAfterMinutes);
    });

    test('round-trips recurring and one-off sessions through JSON', () {
      final oneOff = mwf.copyWith(date: DateTime(2026, 10, 2, 15, 30));
      for (final s in [mwf, oneOff]) {
        final back = SessionEntry.fromJson(s.toJson());
        expect(back.weekdays, s.weekdays);
        expect(back.lateAfterMinutes, 10);
        expect(back.date == null, s.date == null);
      }
      expect(
        SessionEntry.fromJson(oneOff.toJson()).date,
        DateTime(2026, 10, 2),
        reason: 'stored as a calendar day',
      );
    });

    test('a class list limits who checks in and sets the headcount', () {
      Student student(String id, [String? section]) => Student(
        id: id,
        name: id,
        embeddings: [],
        program: section == null ? null : 'BS Nursing',
        yearLevel: section == null ? null : 2,
        section: section,
      );
      const nursing2b = 'BS Nursing · 2nd Year · Section B';
      final s1 = student('s1');
      final inB = student('s2', 'B');
      final inA = student('s3', 'A');
      final all = [s1, inB, inA];

      expect(mwf.hasClassList, isFalse);
      expect(mwf.admits(s1), isFalse, reason: 'no list: nobody');
      expect(mwf.copyWith(expected: 25).headcount(all), 0);

      final listed = mwf.copyWith(sections: {nursing2b}, studentIds: {'s1'});
      expect(listed.hasClassList, isTrue);
      expect(listed.admits(s1), isTrue, reason: 'listed individually');
      expect(listed.admits(inB), isTrue, reason: 'their section is listed');
      expect(listed.admits(inA), isFalse);
      expect(listed.headcount(all), 2);
      expect(
        listed.copyWith(studentIds: {}).admits(student('new', 'B')),
        isTrue,
        reason: 'enrolled into the section later',
      );

      final back = SessionEntry.fromJson(listed.toJson());
      expect(back.sections, {nursing2b});
      expect(back.studentIds, {'s1'});
    });

    test('occurs on its weekdays, or only on its date', () {
      expect(mwf.occursOn(at(28, 9, 0)), isTrue, reason: 'Monday');
      expect(mwf.occursOn(at(29, 9, 0)), isFalse, reason: 'Tuesday');
      final oneOff = mwf.copyWith(date: DateTime(2026, 9, 29));
      expect(oneOff.occursOn(at(29, 9, 0)), isTrue);
      expect(oneOff.occursOn(at(28, 9, 0)), isFalse);
    });
  });

  group('session_clock', () {
    final makeUp = mwf.copyWith(
      title: 'CS 101 Make-up',
      startMinuteOfDay: 9 * 60 + 30,
      date: DateTime(2026, 9, 28),
    );

    test('only sessions meeting today are active or next', () {
      expect(activeSessionAt([mwf], at(28, 9, 30))?.id, 'mwf');
      expect(activeSessionAt([mwf], at(29, 9, 30)), isNull);
      expect(nextSessionAfter([mwf], at(29, 8, 0)), isNull);
      expect(nextSessionAfter([mwf], at(28, 8, 0))?.id, 'mwf');
    });

    test('a one-off overrides the weekly session while both run', () {
      expect(
        activeSessionAt([mwf, makeUp], at(28, 9, 45))?.title,
        'CS 101 Make-up',
      );
      expect(activeSessionAt([mwf, makeUp], at(28, 9, 10))?.title, 'CS 101');
    });

    test('lateness uses each session\'s own cutoff', () {
      expect(isLateFor(mwf, at(28, 9, 10)), isFalse);
      expect(isLateFor(mwf, at(28, 9, 11)), isTrue);
    });

    test('describes repeat days and dates', () {
      expect(formatWeekdays({1, 2, 3, 4, 5}), 'Weekdays');
      expect(formatWeekdays({6, 7}), 'Weekends');
      expect(formatWeekdays(SessionEntry.everyDay), 'Every day');
      expect(formatWeekdays({5, 1, 3}), 'Mon, Wed, Fri');
      final now = at(27, 12, 0);
      expect(
        formatRecurrence(mwf.copyWith(date: DateTime(2026, 9, 27)), now),
        'Today',
      );
      expect(
        formatRecurrence(mwf.copyWith(date: DateTime(2026, 9, 28)), now),
        'Tomorrow',
      );
      expect(
        formatRecurrence(mwf.copyWith(date: DateTime(2026, 10, 2)), now),
        'Fri, Oct 2',
      );
      expect(
        formatRecurrence(mwf.copyWith(date: DateTime(2027, 1, 4)), now),
        'Mon, Jan 4, 2027',
      );
    });
  });

  group('screens', () {
    late TestData data;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      data = await TestData.open();
    });
    tearDownAll(() => data.close());

    test(
      'a rename carries check-ins along unless the title is shared',
      () async {
        final original = data.sessions.single;
        int filedUnder(String title) =>
            data.attendance.values.where((a) => a.sessionTitle == title).length;
        final count = filedUnder(original.title);
        expect(count, greaterThan(0));

        final sessions = FixedSessions([original]);
        await sessions.updateSession(
          original.copyWith(title: 'CS 101'),
          attendance: data.attendance,
        );
        expect(filedUnder('CS 101'), count);

        // A one-off still uses "CS 101", so its history stays put.
        final shared = FixedSessions([
          original.copyWith(title: 'CS 101'),
          mwf.copyWith(date: DateTime(2026, 9, 28)),
        ]);
        await shared.updateSession(
          original.copyWith(title: 'Renamed'),
          attendance: data.attendance,
        );
        expect(filedUnder('CS 101'), count);

        // Restore the shared fixture for the screen tests.
        await sessions.updateSession(original, attendance: data.attendance);
        expect(filedUnder(original.title), count);
      },
    );

    test('deleting a student drops them from class lists', () async {
      final sessions = FixedSessions([
        mwf.copyWith(studentIds: {'s1', 's2'}),
      ]);
      await sessions.removeStudent('s1');
      expect(sessions.state.single.studentIds, {'s2'});
    });

    test('a student is ticked into and out of one session', () async {
      final lab = SessionEntry.fromJson({...mwf.toJson(), 'id': 'lab'});
      final sessions = FixedSessions([mwf, lab]);
      await sessions.setStudent('lab', 's1', true);
      expect(sessions.state.first.studentIds, isEmpty);
      expect(sessions.state.last.studentIds, {'s1'});
      await sessions.setStudent('lab', 's1', false);
      expect(sessions.state.last.studentIds, isEmpty);
    });

    for (final (name, size) in testSizes) {
      testWidgets('Sessions renders without overflow on a $name', (
        tester,
      ) async {
        await pumpScreen(
          tester,
          data: data,
          size: size,
          home: const SessionsScreen(),
        );
        expectNoOverflow(tester);
        expect(find.text('Sessions'), findsWidgets);
        expect(find.text('Weekly Schedule'), findsOneWidget);
        expect(find.textContaining('7 checked in'), findsOneWidget);
      });
    }

    for (final (name, size) in testSizes) {
      testWidgets('editor fits on a $name', (tester) async {
        await pumpScreen(
          tester,
          data: data,
          size: size,
          home: const _EditorHost(),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expectNoOverflow(tester);
        expect(find.text('New Session'), findsOneWidget);
      });
    }

    testWidgets('editor validates, then saves a weekly session', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        data: data,
        size: const Size(390, 844),
        home: const _EditorHost(),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      CupertinoButton save() => tester.widget(
        find.ancestor(
          of: find.text('Save'),
          matching: find.byType(CupertinoButton),
        ),
      );
      expect(save().onPressed, isNull, reason: 'needs a name');

      await tester.enterText(find.byType(CupertinoTextField).first, 'Physics');
      await tester.pump();
      expect(save().onPressed, isNotNull);

      // Clearing every day blocks saving with an explanation.
      for (final day in [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
      ]) {
        await tester.tap(find.bySemanticsLabel(day));
        await tester.pump();
      }
      expect(save().onPressed, isNull);
      expect(find.text('Choose at least one day.'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Tuesday'));
      await tester.tap(find.bySemanticsLabel('Thursday'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_EditorHost)),
      );
      final saved = container
          .read(sessionsProvider)
          .firstWhere((s) => s.title == 'Physics');
      expect(saved.weekdays, {2, 4});
      expect(saved.isOneOff, isFalse);
      expect(find.text('New Session'), findsNothing, reason: 'sheet closed');
    });

    testWidgets('a section row adds and removes the whole section', (
      tester,
    ) async {
      const label = 'BS Nursing · 2nd Year · Section B';
      await tester.runAsync(
        () => data.students.putAll({
          for (final id in ['n1', 'n2'])
            id: Student(
              id: id,
              name: 'Nurse $id',
              embeddings: [],
              program: 'BS Nursing',
              yearLevel: 2,
              section: 'B',
            ),
        }),
      );
      addTearDown(
        () => tester.runAsync(() => data.students.deleteAll(['n1', 'n2'])),
      );
      await pumpScreen(
        tester,
        data: data,
        size: const Size(390, 844),
        home: const _EditorHost(),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(CupertinoTextField).first, 'Anatomy');

      Future<void> tapRow(String text) async {
        // Centered, so the glass navigation bar doesn't cover it.
        await Scrollable.ensureVisible(
          tester.element(find.text(text)),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }

      await tapRow('Class List');
      await tapRow(label);
      expect(find.text('2 Students'), findsOneWidget);
      await tapRow(label);
      expect(find.text('No One'), findsOneWidget);
      await tapRow(label);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(_EditorHost)),
      );
      final saved = container
          .read(sessionsProvider)
          .firstWhere((s) => s.title == 'Anatomy');
      expect(saved.sections, {label}, reason: 'the section, not a snapshot');
      expect(saved.studentIds, isEmpty);
    });

    testWidgets('Start Now drafts a one-time session from now', (tester) async {
      final now = DateTime.now();
      final draft = draftSessionNow(now);
      expect(draft.isOneOff, isTrue);
      expect(draft.occursOn(now), isTrue);
      expect(draft.startMinuteOfDay, minuteOfDay(now));
      expect(
        draft.endMinuteOfDay - draft.startMinuteOfDay,
        lessThanOrEqualTo(60),
      );
    });
  });
}

class _EditorHost extends StatelessWidget {
  const _EditorHost();

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: Center(
        child: CupertinoButton(
          onPressed: () => showSessionEditor(context),
          child: const Text('Open'),
        ),
      ),
    );
  }
}
