import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:careeros/backup.dart';
import 'package:careeros/plan.dart';

void main() {
  test(
    'completion dates and reflections transfer without inventing legacy dates',
    () {
      final m = Mission('completed', '2026-11-01')..markComplete('2026-11-19');
      m.reflection = 'Tested setup; next improve error messages.';
      final p = Plan()
        ..missions.addAll([m, Mission('legacy', '2026-11-01', state: 'done')]);
      final restored = mergeBackup(Plan(), readBackup(writeBackup(p))).plan;
      expect(restored.toJson(), p.toJson());
      expect(restored.find('legacy')!.completedOn, isEmpty);
      for (final edit in <void Function(Map)>[
        (m) => m['completedOn'] = '2026-02-30',
        (m) => m['state'] = 'planned',
        (m) => m['reflection'] = 'x' * 8193,
      ]) {
        final data = jsonDecode(writeBackup(p));
        edit(data['plan']['missions'][0]);
        expect(() => readBackup(jsonEncode(data)), throwsFormatException);
      }
    },
  );
  test(
    'growth backup keeps distinct drafts and rejects invalid workflow combinations',
    () {
      final p = Plan()
        ..missions.addAll([
          Mission(
            'first',
            '2026-11-12',
            workflow: 'post',
            note: 'Original',
            state: 'done',
            step: 2,
          ),
          Mission(
            'second',
            '2026-11-12',
            workflow: 'post',
            note: 'Next milestone',
            step: 1,
          ),
          Mission('growth', '2026-11-12', note: 'Legacy README'),
        ]);
      final merged = mergeBackup(Plan(), readBackup(writeBackup(p)));
      expect(merged.added, 3);
      expect(merged.plan.toJson(), p.toJson());
      expect(mergeBackup(merged.plan, p).added, 0);
      for (final edit in <void Function(Map)>[
        (m) => m['workflow'] = 'unknown',
        (m) => m['campus'] = 'Lahore',
        (m) => m['id'] = 'demo0',
        (m) => m['id'] = 'growth',
      ]) {
        final data = jsonDecode(writeBackup(p));
        edit(data['plan']['missions'][0]);
        expect(() => readBackup(jsonEncode(data)), throwsFormatException);
      }
    },
  );
  test('growth result URLs do not identify listings or other drafts', () {
    const day = '2026-12-14';
    const link = 'https://example.com/project';
    final current = Plan()
      ..missions.add(
        Mission('local-draft', day, workflow: 'readme', url: link),
      );
    final incoming = Plan()
      ..missions.addAll([
        Mission('incoming-draft', day, workflow: 'contribution', url: link),
        Mission('source-listing', day, url: link),
        Mission('local-draft', day, workflow: 'readme', note: 'Duplicate'),
      ]);
    final merged = mergeBackup(current, readBackup(writeBackup(incoming)));
    expect(merged.added, 2);
    expect(merged.kept, 1);
    expect(merged.plan.missions.map((m) => m.url), [link, link, link]);
    expect(
      merged.plan.missions.where((m) => m.canTrackApplication).single.id,
      'source-listing',
    );
    expect(merged.plan.find('local-draft')!.note, isEmpty);
    expect(mergeBackup(merged.plan, incoming).added, 0);
  });

  test(
    'application fields survive export/merge and invalid records are rejected',
    () {
      final p = Plan()
        ..missions.add(
          Mission(
            'app',
            '2026-11-11',
            url: 'https://example.com/job',
            deadline: '2026-11-12',
          ),
        );
      p.missions.single.recordApplication(
        'applied',
        '2026-11-11',
        '2026-11-15',
        'Follow up after exam',
        eligibility: 'meets',
      );
      final restored = readBackup(writeBackup(p));
      expect(
        mergeBackup(Plan(), restored).plan.missions.single.toJson(),
        p.missions.single.toJson(),
      );
      final receiving = readBackup(writeBackup(p));
      receiving.missions.single.recordApplication(
        'applied',
        '2026-11-11',
        '2026-11-15',
        'Follow up after exam',
        eligibility: 'unclear',
      );
      expect(
        mergeBackup(receiving, restored).plan.missions.single.eligibility,
        'unclear',
      );
      final oldBackup = jsonDecode(writeBackup(p));
      oldBackup['plan']['missions'][0].remove('eligibility');
      expect(readBackup(jsonEncode(oldBackup)).missions.single.eligibility, '');
      for (final edit in <void Function(Map)>[
        (m) => m['eligibility'] = 'invented',
        (m) => m['eligibility'] = 1,
        (m) => m
          ..remove('applicationStage')
          ..remove('followUp')
          ..remove('applicationNote')
          ..remove('applicationUpdated')
          ..remove('appliedOn'),
        (m) => m['applicationStage'] = 'invented',
        (m) => m['followUp'] = '2026-02-30',
        (m) => m['applicationStage'] = 'closed',
        (m) => m['campus'] = 'Lahore',
        (m) => m['applicationStage'] = '',
        (m) => m['applicationUpdated'] = '',
        (m) => m['appliedOn'] = '',
      ]) {
        final data = jsonDecode(writeBackup(p));
        edit(data['plan']['missions'][0]);
        expect(() => readBackup(jsonEncode(data)), throwsFormatException);
      }
    },
  );
  Plan fixture() => Plan()
    ..missions.add(
      Mission(
        'one',
        '2026-11-11',
        title: 'Private assignment',
        note: 'آزمائش',
        campus: 'Karachi',
        step: 1,
        state: 'running',
        suggestedDeadline: '2026-11-15',
        deadlineEvidence: 'Due 2026-11-15',
        noticeFingerprint: 'same-notice',
      ),
    );
  test(
    'backup round trip preserves notes, candidate dates and checkpoints',
    () {
      final p = fixture();
      expect(readBackup(writeBackup(p)).toJson(), p.toJson());
    },
  );
  test('merge preserves local conflicts, preferences and both input plans', () {
    final current = fixture()..english = true;
    current.missions.first.note = 'Newer local work';
    final incoming = fixture()..examUntil = '2026-11-20';
    incoming.missions.addAll([
      Mission('copied-notice', '2026-11-11', noticeFingerprint: 'same-notice'),
      Mission(
        'new',
        '2026-11-11',
        title: 'New task',
        url: 'https://example.com/job',
      ),
      Mission('same-link', '2026-11-11', url: 'https://example.com/job'),
    ]);
    final result = mergeBackup(current, incoming);
    expect(result.added, 1);
    expect(result.kept, 3);
    expect(result.plan.english, true);
    expect(result.plan.examUntil, '');
    expect(result.plan.missions.first.note, 'Newer local work');
    expect(current.missions.length, 1);
    expect(incoming.missions.length, 4);
    expect(mergeBackup(result.plan, incoming).added, 0);
  });
  test(
    'backup accepts legacy daily limit and keeps the receiving preference',
    () {
      final receiving = fixture()..dailyMissionLimit = 3;
      final previousBackup = writeBackup(fixture());
      final oldPlan = readBackup(previousBackup);
      expect(oldPlan.dailyMissionLimit, 2);
      expect(mergeBackup(receiving, oldPlan).plan.dailyMissionLimit, 3);

      final newerPlan = readBackup(writeBackup(receiving));
      expect(newerPlan.dailyMissionLimit, 3);
      expect(mergeBackup(Plan(), newerPlan).plan.dailyMissionLimit, 2);
      for (final invalid in [0, 4, null, '3', 3.0]) {
        final data = jsonDecode(previousBackup);
        data['plan']['dailyMissionLimit'] = invalid;
        expect(() => readBackup(jsonEncode(data)), throwsFormatException);
      }
    },
  );
  test(
    'unsafe URLs, bad dates, invalid steps and unknown future fields are rejected',
    () {
      for (final edit in <void Function(Map)>[
        (m) => m['url'] = 'javascript:alert(1)',
        (m) => m['url'] = 'https://user:secret@example.com',
        (m) => m['deadline'] = '2026-02-30',
        (m) => m['day'] = 'not-a-date',
        (m) => m['step'] = 3,
        (m) => m['step'] = -1,
        (m) => m['state'] = 'submitted',
        (m) => m['note'] = 42,
        (m) => m['futureFeature'] = 'must not silently drop',
      ]) {
        final data = jsonDecode(writeBackup(fixture()));
        edit(data['plan']['missions'][0]);
        expect(() => readBackup(jsonEncode(data)), throwsFormatException);
      }
    },
  );
  test('review weeks start on Monday in Pakistan calendar time', () {
    expect(
      reviewWeekStart(dayAt(DateTime.utc(2027, 1, 3, 18, 59))),
      '2026-12-28',
    );
    expect(reviewWeekStart(dayAt(DateTime.utc(2027, 1, 3, 19))), '2027-01-04');
    expect(reviewWeekStart('2028-03-05'), '2028-02-28');
    expect(() => reviewWeekStart('2028-02-30'), throwsFormatException);
  });

  test(
    'weekly reflections round trip while legacy backups preserve their shape',
    () {
      final plan = fixture();
      final legacy = jsonDecode(writeBackup(plan));
      expect(legacy['version'], 1);
      expect(legacy['plan']['version'], 1);
      expect(legacy['plan'], isNot(contains('weeklyReflections')));
      expect(readBackup(jsonEncode(legacy)).weeklyReflections, isEmpty);

      const week = '2026-12-14';
      const reflection = '  What worked\nAgla qadam: آزمائش  ';
      plan.weeklyReflections[week] = reflection;
      final revised = jsonDecode(writeBackup(plan));
      expect(revised['version'], 1);
      expect(revised['plan']['version'], 2);
      expect(readBackup(jsonEncode(revised)).toJson(), plan.toJson());
      expect(Plan.read(revised['plan']).weeklyReflections[week], reflection);

      plan.weeklyReflections.clear();
      expect(plan.toJson(), legacy['plan']);
    },
  );

  test('invalid reflection shapes and plan versions fail closed', () {
    const week = '2026-12-14';
    final plan = fixture().toJson();
    for (final modified in <Map<String, dynamic>>[
      {...plan, 'version': 2},
      {
        ...plan,
        'weeklyReflections': {week: 'Wrong version'},
      },
      {
        ...plan,
        'version': 3,
        'weeklyReflections': {week: 'Unknown version'},
      },
      for (final invalid in [
        null,
        'note',
        <String>[],
        <String, String>{},
        {'2026-12-15': 'Not Monday'},
        {'2026-02-30': 'Invalid date'},
        {week: 42},
        {week: '  \n  '},
        {week: 'x' * (maxWeeklyReflectionLength + 1)},
      ])
        {...plan, 'version': 2, 'weeklyReflections': invalid},
    ]) {
      expect(() => Plan.read(modified), throwsFormatException);
      expect(
        () => readBackup(
          jsonEncode({
            'format': 'careeros-missions',
            'version': 1,
            'plan': modified,
          }),
        ),
        throwsFormatException,
      );
    }
  });

  test('merge imports reflection-only backups and keeps receiving text', () {
    const matchingWeek = '2026-12-14';
    const earlierWeek = '2026-12-07';
    final current = fixture()..english = true;
    current.weeklyReflections[matchingWeek] = 'Keep local reflection';
    final incoming = Plan()
      ..weeklyReflections.addAll({
        matchingWeek: 'Conflicting reflection',
        earlierWeek: 'Missing reflection',
      });
    final result = mergeBackup(current, readBackup(writeBackup(incoming)));
    expect(result.added, 0);
    expect(result.kept, 0);
    expect(result.reflectionsAdded, 1);
    expect(result.reflectionsKept, 1);
    expect(result.plan.weeklyReflections, {
      matchingWeek: 'Keep local reflection',
      earlierWeek: 'Missing reflection',
    });
    expect(result.plan.english, isTrue);
    expect(
      result.plan.missions.single.toJson(),
      current.missions.single.toJson(),
    );
    expect(current.weeklyReflections.keys, [matchingWeek]);
    expect(incoming.weeklyReflections[matchingWeek], 'Conflicting reflection');

    final repeat = mergeBackup(result.plan, incoming);
    expect(repeat.reflectionsAdded, 0);
    expect(repeat.reflectionsKept, 2);
    expect(repeat.plan.toJson(), result.plan.toJson());
  });

  test('unsupported schemas and duplicate ids cannot partially import', () {
    final data = jsonDecode(writeBackup(fixture()));
    data['plan']['missions'].add(data['plan']['missions'][0]);
    expect(() => readBackup(jsonEncode(data)), throwsFormatException);
    expect(() => readBackup('{"version":99}'), throwsFormatException);
    expect(() => readBackup('not json'), throwsFormatException);
  });
}
