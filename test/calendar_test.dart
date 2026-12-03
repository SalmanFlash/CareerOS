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
