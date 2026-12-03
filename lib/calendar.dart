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
