import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:careeros/plan.dart';
import 'package:careeros/coaching.dart';

void main() {
  test('help covers every mission step without changing private records', () {
    final missions = [
      Mission(
        'listing',
        '2026-11-29',
        title: 'Research',
        url: 'https://example.org/job',
      ),
      Mission('mail', '2026-11-29', campus: 'Karachi', title: 'Verify notice'),
      Mission('demo0', '2026-11-29'),
      Mission('demo1', '2026-11-29'),
      Mission('growth', '2026-11-29'),
      for (final key in growthWorkflows.keys)
        Mission('growth-$key', '2026-11-29', workflow: key),
    ];
    for (final m in missions) {
      m.note = 'PRIVATE-NOTE';
      m.applicationNote = 'PRIVATE-APPLICATION';
      for (var i = 0; i < m.steps.length; i++) {
        m.step = i;
        final before = jsonEncode(m.toJson());
        final help = helpFor(m);
        expect(help.what, m.steps[i]);
        for (final words in [
          help.what,
          help.why,
          help.how,
          help.learn,
          help.next,
        ]) {
          expect(words.$1, isNotEmpty);
          expect(words.$2, isNotEmpty);
          expect(words.toString(), isNot(contains('PRIVATE-')));
        }
        if (i + 1 < m.steps.length) expect(help.next, m.steps[i + 1]);
        expect(jsonEncode(m.toJson()), before);
      }
    }
  });
  test(
    'guidance keeps unknown eligibility, date inference and submission separate',
    () {
      final m = Mission('listing', '2026-11-29');
      expect(helpFor(m).how.$2, contains('Mark missing requirements unknown'));
      m.step = 1;
      expect(
        helpFor(m).how.$2,
        contains('removal date is not an application deadline'),
      );
      m.step = 2;
      expect(helpFor(m).how.$2, contains('verify the submission yourself'));
      expect(helpFor(m).next.$2, contains('not evidence'));
      m.markComplete('2026-11-29');
      final before = jsonEncode(m.toJson());
      helpFor(m);
      expect(jsonEncode(m.toJson()), before);
      final mail = Mission('mail', '2026-11-29', campus: 'Lahore');
      expect(helpFor(mail).how.$2, contains('do not confirm a guessed date'));
    },
  );
}
