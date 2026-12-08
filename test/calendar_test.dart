import 'package:careeros/calendar.dart';
import 'package:careeros/plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'only a confirmed, valid deadline on an active notice is exportable',
    () {
      final notice = Mission(
        'notice',
        '2026-12-02',
        campus: 'karachi',
        suggestedDeadline: '2026-12-04',
      );
      expect(CalendarKind.deadline.dateFor(notice), isNull);
      notice.deadline = '2026-02-29';
      expect(CalendarKind.deadline.dateFor(notice), isNull);
      notice.deadline = '2026-12-05';
      expect(CalendarKind.deadline.dateFor(notice), '2026-12-05');
      notice.state = 'skipped';
      expect(CalendarKind.deadline.dateFor(notice), isNull);
    },
  );

  test('an open application can have a follow-up after mission completion', () {
    final application = Mission(
      'opportunity',
      '2026-12-02',
      url: 'https://example.org/',
      state: 'done',
    );
    expect(CalendarKind.followUp.dateFor(application), isNull);
    application.recordApplication('applied', '2026-12-02', '2026-12-07', '');
    expect(CalendarKind.followUp.dateFor(application), '2026-12-07');
    application.recordApplication('closed', '2026-12-02', '', '');
    expect(CalendarKind.followUp.dateFor(application), isNull);
  });

  test('application deadline export is separate from a follow-up', () {
    final mission = Mission(
      'listing',
      '2026-12-02',
      url: 'https://example.org/',
      deadline: '2026-12-05',
      state: 'done',
    )..recordApplication('preparing', '2026-12-02', '2026-12-04', '');
    expect(CalendarKind.deadline.dateFor(mission), isNull);
    expect(CalendarKind.applicationDeadline.dateFor(mission), '2026-12-05');
    expect(CalendarKind.followUp.dateFor(mission), '2026-12-04');
    mission.state = 'skipped';
    expect(CalendarKind.applicationDeadline.dateFor(mission), isNull);
    mission.state = 'done';
    mission.recordApplication('applied', '2026-12-02', '2026-12-07', '');
    expect(CalendarKind.applicationDeadline.dateFor(mission), isNull);
    expect(CalendarKind.followUp.dateFor(mission), '2026-12-07');
    mission.recordApplication('closed', '2026-12-02', '', '');
    expect(CalendarKind.applicationDeadline.dateFor(mission), isNull);
    expect(mission.deadline, '2026-12-05');
  });

  test('deadline reminders use confirmed PKT dates and preserve the plan', () {
    final day = dayAt(DateTime.utc(2028, 2, 28, 19));
    expect(day, '2028-02-29');

    Mission notice(String id, String deadline, {String state = 'planned'}) =>
        Mission(
          id,
          '2028-03-05',
          campus: 'Karachi',
          deadline: deadline,
          state: state,
        );
    Mission listing(String id, String deadline, {String state = 'planned'}) =>
        Mission(
          id,
          '2028-03-05',
          url: 'https://example.org/',
          deadline: deadline,
          state: state,
        );

    final plan = Plan()
      ..missions.addAll([
        listing('yesterday-listing', '2028-02-28'),
        listing('today-prep-done', '2028-02-29', state: 'done')
          ..recordApplication('preparing', day, '2028-03-01', ''),
        notice('today-fast-z', '2028-02-29'),
        notice('today-fast-a', '2028-02-29', state: 'running'),
        listing('tomorrow-listing', '2028-03-01'),
        notice('oldest-included', '2028-02-22'),
        notice('yesterday-fast', '2028-02-28'),
        notice('too-old', '2028-02-21'),
        listing('too-late', '2028-03-02'),
        notice('complete-fast', day, state: 'done'),
        notice('skipped-fast', day, state: 'skipped'),
        notice('suggested-only', '')..suggestedDeadline = day,
        notice('invalid-deadline', '2028-02-30'),
        listing('skipped-listing', day, state: 'skipped'),
        listing('already-applied', day)
          ..recordApplication('applied', day, day, ''),
        listing('closed-listing', day)
          ..recordApplication('closed', day, '', ''),
        listing('follow-up-only', '')
          ..recordApplication('preparing', day, day, ''),
        notice('demo0', day),
        Mission('growth', day, url: 'https://example.org/', deadline: day),
      ]);
    final before = plan.toJson();
    final reminders = deadlineReminders(plan, day);
    expect(
      reminders.map(
        (reminder) => (reminder.mission.id, reminder.kind, reminder.date),
      ),
      [
        ('today-fast-a', CalendarKind.deadline, day),
        ('today-fast-z', CalendarKind.deadline, day),
        ('today-prep-done', CalendarKind.applicationDeadline, day),
        ('tomorrow-listing', CalendarKind.applicationDeadline, '2028-03-01'),
        ('yesterday-fast', CalendarKind.deadline, '2028-02-28'),
        ('yesterday-listing', CalendarKind.applicationDeadline, '2028-02-28'),
        ('oldest-included', CalendarKind.deadline, '2028-02-22'),
      ],
    );
    expect(plan.toJson(), before);
    expect(() => deadlineReminders(plan, '2028-02-30'), throwsFormatException);
  });

  test('ICS preserves the selected PKT day and uses generic labels', () {
    final now = DateTime.parse('2026-12-02T00:01:02+05:00');
    final file = CalendarKind.deadline.eventFile(
      '2026-12-02',
      now,
      english: false,
    );
    expect(file, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(file, endsWith('END:VCALENDAR\r\n'));
    expect(file, contains('DTSTART;VALUE=DATE:20261202\r\n'));
    expect(file, contains('DTSTAMP:20261201T190102Z\r\n'));
    expect(file, contains('SUMMARY:CareerOS - FAST ki deadline\r\n'));
    expect(file, isNot(contains('BEGIN:VALARM')));
    expect(RegExp(r'UID:[a-f0-9]{32}@careeros\.local').hasMatch(file), isTrue);
    expect(
      CalendarKind.deadline.eventFile('2026-12-02', now, english: true),
      contains('SUMMARY:CareerOS - FAST deadline\r\n'),
    );
    expect(
      () => CalendarKind.deadline.eventFile('2026-02-29', now, english: true),
      throwsFormatException,
    );
  });
}
