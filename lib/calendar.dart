import 'dart:math';

import 'plan.dart';

enum CalendarKind {
  deadline(('CareerOS - FAST ki deadline', 'CareerOS - FAST deadline')),
  applicationDeadline((
    'CareerOS - Apply karne ki aakhri tareekh',
    'CareerOS - Application deadline',
  )),
  followUp((
    'CareerOS - Application ka follow-up',
    'CareerOS - Application follow-up',
  ));

  const CalendarKind(this.summary);
  final Words summary;

  String? dateFor(Mission mission) {
    final date = switch (this) {
      deadline =>
        mission.active && mission.campus.isNotEmpty ? mission.deadline : '',
      applicationDeadline =>
        mission.applicationPending && mission.state != 'skipped'
            ? mission.deadline
            : '',
      followUp =>
        mission.canTrackApplication &&
                mission.tracked &&
                mission.applicationStage != 'closed'
            ? mission.followUp
            : '',
    };
    return validDay(date) ? date : null;
  }

  String eventFile(String date, DateTime now, {required bool english}) {
    if (!validDay(date)) throw const FormatException('Invalid calendar date');
    final random = Random.secure();
    final uid = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final stamp =
        now
            .toUtc()
            .toIso8601String()
            .substring(0, 19)
            .replaceAll(RegExp('[-:]'), '') +
        'Z';
    // Fixed, short summaries need no iCalendar text escaping or line folding.
    return [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//CareerOS//Calendar Export//EN',
      'BEGIN:VEVENT',
      'UID:$uid@careeros.local',
      'DTSTAMP:$stamp',
      'DTSTART;VALUE=DATE:${date.replaceAll('-', '')}',
      'SUMMARY:${english ? summary.$2 : summary.$1}',
      'CLASS:PRIVATE',
      'TRANSP:TRANSPARENT',
      'END:VEVENT',
      'END:VCALENDAR',
      '',
    ].join('\r\n');
  }
}

List<({Mission mission, CalendarKind kind, String date})> deadlineReminders(
  Plan plan,
  String day,
) {
  if (!validDay(day)) throw const FormatException('Invalid reminder date');
  final today = DateTime.parse('${day}T00:00:00Z');
  String offsetDay(int days) =>
      today.add(Duration(days: days)).toIso8601String().substring(0, 10);
  final first = offsetDay(-7), last = offsetDay(1);
  final reminders = <({Mission mission, CalendarKind kind, String date})>[];
  for (final mission in plan.missions) {
    if (mission.demo || mission.isGrowth) continue;
    final kind = mission.campus.isEmpty
        ? CalendarKind.applicationDeadline
        : CalendarKind.deadline;
    final date = kind.dateFor(mission);
    if (date != null &&
        date.compareTo(first) >= 0 &&
        date.compareTo(last) <= 0) {
      reminders.add((mission: mission, kind: kind, date: date));
    }
  }
  return reminders..sort((a, b) {
    final aPassed = a.date.compareTo(day) < 0;
    final bPassed = b.date.compareTo(day) < 0;
    if (aPassed != bPassed) return aPassed ? 1 : -1;
    final dateOrder = aPassed
        ? b.date.compareTo(a.date)
        : a.date.compareTo(b.date);
    if (dateOrder != 0) return dateOrder;
    final kindOrder = a.kind.index.compareTo(b.kind.index);
    if (kindOrder != 0) return kindOrder;
    return a.mission.id.compareTo(b.mission.id);
  });
}
