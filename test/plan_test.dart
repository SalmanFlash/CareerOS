import 'dart:convert';
import 'package:careeros/plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'weekly completions exclude demos, unknown dates and dates outside the PKT window',
    () {
      final p = Plan();
      for (final pair in [
        ('first', '2026-11-13'),
        ('today', '2026-11-19'),
        ('old', '2026-11-12'),
        ('future', '2026-11-20'),
      ]) {
        final m = Mission(pair.$1, '2026-10-01');
        m.markComplete(pair.$2);
        p.missions.add(m);
      }
      p.missions.addAll([
        Mission('legacy', '2026-11-19', state: 'done'),
        Mission('demo0', '2026-11-19')..markComplete('2026-11-19'),
      ]);
      expect(p.recentCompletions('2026-11-19').map((m) => m.id), [
        'today',
        'first',
      ]);
      final first = p.find('first')!;
      first.markComplete('2026-11-20');
      expect(first.completedOn, '2026-11-13');
      p.find('legacy')!.markComplete('2026-11-19');
      expect(p.find('legacy')!.completedOn, isEmpty);
      final pending = Mission('pending', '2026-11-19');
      expect(() => pending.markComplete('2026-02-30'), throwsFormatException);
      expect(pending.state, 'planned');
      expect(Plan.read(p.toJson()).recentCompletions('2026-11-19').length, 2);
    },
  );
  test('weekly applications count the first recorded Applied day', () {
    const reviewDay = '2027-01-03';
    const url = 'https://example.com/job';
    final plan = Plan();
    for (final (id, appliedOn) in [
      ('first', '2026-12-28'),
      ('today', reviewDay),
      ('old', '2026-12-27'),
      ('future', '2027-01-04'),
    ]) {
      plan.missions.add(
        Mission(id, reviewDay, url: url)
          ..recordApplication('applied', appliedOn, '', ''),
      );
    }
    plan.missions.addAll([
      Mission('untracked', reviewDay, url: url)..markComplete(reviewDay),
      Mission('direct-interview', reviewDay, url: url)
        ..recordApplication('interview', reviewDay, '', ''),
      Mission(
        'malformed',
        reviewDay,
        url: url,
        applicationStage: 'applied',
        appliedOn: '2026-12-32',
      ),
      Mission(
        'demo0',
        reviewDay,
        url: url,
        applicationStage: 'applied',
        appliedOn: reviewDay,
      ),
    ]);
    plan.find('first')!.recordApplication('closed', reviewDay, '', '');
    final reapplied = plan.find('old')!;
    reapplied.recordApplication('preparing', reviewDay, '', '');
    reapplied.recordApplication('applied', reviewDay, '', '');
    expect(reapplied.appliedOn, '2026-12-27');
    expect(plan.recentApplicationCount(reviewDay), 2);
    expect(Plan.read(plan.toJson()).recentApplicationCount(reviewDay), 2);
    expect(
      () => plan.recentApplicationCount('2026-02-30'),
      throwsFormatException,
    );
  });
  const day = '2026-11-04';
  test(
    'growth drafts survive reload, pause for exams and cannot become applications',
    () {
      final p = Plan()..examUntil = day;
      for (final key in growthWorkflows.keys) {
        p.missions.add(
          Mission(
            'draft-$key',
            day,
            workflow: key,
            step: 1,
            note: 'My evidence',
            url: 'https://example.com/project',
          ),
        );
      }
      p.missions.add(Mission('growth', day, step: 2, note: 'Legacy README'));
      final restored = Plan.read(jsonDecode(jsonEncode(p.toJson())));
      expect(restored.toJson(), p.toJson());
      expect(restored.today(day), isEmpty);
      expect(restored.today('2026-11-05').length, 2);
      for (final m in restored.missions) {
        expect(m.canTrackApplication, false);
        expect(m.steps, growthWorkflows[m.workflowKey]!.steps);
        expect(
          () => m.recordApplication('applied', day, '', ''),
          throwsFormatException,
        );
      }
      expect(restored.find('growth')!.steps, growthSteps);
      expect(restored.find('growth')!.note, 'Legacy README');
    },
  );
  test(
    'application records never infer submission from mission completion',
    () {
      final m = Mission('listing', day, url: 'https://example.com/job');
      m.state = 'done';
      expect(m.tracked, false);
      m.recordApplication('applied', day, '2026-11-07', 'Check portal');
      expect(m.state, 'done');
      expect(m.appliedOn, day);
      m.recordApplication('interview', '2026-11-06', '2026-11-09', 'Prepare');
      expect(m.appliedOn, day);
      expect(m.applicationUpdated, '2026-11-06');
      final restored = Mission.read(m.toJson());
      expect(restored.toJson(), m.toJson());
      m.recordApplication(
        'closed',
        '2026-11-07',
        '2026-11-09',
        'No longer pursuing',
      );
      expect(m.followUp, '');
      expect(m.state, 'done');
    },
  );
  test(
    'due follow-ups persist independently of skipped or completed missions',
    () {
      final p = Plan();
      for (final (id, due, stage, state) in [
        ('later', '2026-11-05', 'applied', 'done'),
        ('overdue', '2026-11-02', 'preparing', 'skipped'),
        ('today', day, 'interview', 'done'),
        ('closed', day, 'closed', 'done'),
      ]) {
        final m = Mission(
          id,
          day,
          url: 'https://example.com/$id',
          state: state,
        );
        m.recordApplication(stage, day, due, '');
        p.missions.add(m);
      }
      expect(p.followUps(day).map((m) => m.id), ['overdue', 'today']);
      p.examUntil = day;
      expect(p.followUps(day).length, 2);
    },
  );
  test('application eligibility survives reload and routine edits', () {
    final mission = Mission('listing', day, url: 'https://example.com/job');
    expect(mission.eligibility, '');
    expect(mission.toJson(), isNot(contains('eligibility')));
    mission.recordApplication('saved', day, '', '', eligibility: 'meets');
    mission.recordApplication('preparing', day, day, 'Prepare one example');
    final restored = Mission.read(mission.toJson());
    expect(restored.eligibility, 'meets');
    expect(restored.applicationStage, 'preparing');
    expect(restored.state, 'planned');
    expect(
      Mission.read({
        ...restored.toJson(),
        'eligibility': 'unknown',
      }).eligibility,
      '',
    );
    expect(
      Mission.read(
        {...restored.toJson()}..remove('applicationStage'),
      ).eligibility,
      '',
    );
    restored.recordApplication(
      'preparing',
      day,
      day,
      restored.applicationNote,
      eligibility: '',
    );
    expect(restored.toJson(), isNot(contains('eligibility')));
    expect(restored.followUp, day);
  });
  test('invalid application updates cannot partially mutate a record', () {
    final m = Mission('listing', day, url: 'https://example.com/job');
    final before = m.toJson();
    for (final (stage, date, next) in [
      ('sent', day, ''),
      ('applied', 'bad', ''),
      ('applied', day, '2026-02-30'),
    ]) {
      expect(
        () => m.recordApplication(stage, date, next, ''),
        throwsFormatException,
      );
      expect(m.toJson(), before);
    }
    expect(
      () => m.recordApplication('applied', day, '', '', eligibility: 'unknown'),
      throwsFormatException,
    );
    expect(m.toJson(), before);
    for (final m in [
      Mission('demo0', day, url: 'https://example.com'),
      Mission('mail', day, url: 'https://example.com', campus: 'Lahore'),
    ]) {
      expect(
        () => m.recordApplication('applied', day, '', ''),
        throwsFormatException,
      );
    }
  });
  test(
    'a saved notice remains linked when the other campus copy becomes newest',
    () {
      final original = Plan()
        ..missions.add(
          Mission(
            'karachi-message',
            day,
            noticeFingerprint: 'same-source-content',
            state: 'done',
          ),
        );
      final restored = Plan.read(jsonDecode(jsonEncode(original.toJson())));
      expect(
        restored.noticeMission('lahore-copy', 'same-source-content')?.id,
        'karachi-message',
      );
      expect(restored.noticeMission('unrelated', ''), isNull);
      expect(restored.noticeMission('karachi-message', ''), isNotNull);
    },
  );
  test(
    'upcoming FAST deadline leads in Exam Mode without changing postponed tasks',
    () {
      final p = Plan()..examUntil = day;
      p.missions.addAll([
        Mission('a', day),
        Mission('later', '2026-11-06', campus: 'Lahore', deadline: day),
        Mission(
          'urgent',
          day,
          title: 'Upload project',
          subject: 'Submission',
          campus: 'Karachi',
          deadline: '2026-11-05',
        ),
      ]);
      final restored = Plan.read(jsonDecode(jsonEncode(p.toJson())));
      final notice = restored.today(day).single;
      expect(notice.id, 'urgent');
      expect(notice.steps[1].$2, 'Upload project');
      expect(notice.subject, 'Submission');
      notice.state = 'done';
      expect(restored.today(day).single.id, 'a');
    },
  );
  test('legacy mission without notice fields loads', () {
    final m = Mission.read({
      'id': 'demo0',
      'day': day,
      'title': '',
      'state': 'running',
      'step': 1,
      'note': '',
      'url': '',
    });
    expect(m.campus, isEmpty);
    expect(m.steps, cvSteps);
  });
  test('PKT day rolls over at 19:00 UTC', () {
    expect(dayAt(DateTime.utc(2026, 11, 3, 18, 59)), '2026-11-03');
    expect(dayAt(DateTime.utc(2026, 11, 3, 19)), day);
  });
  test('overdue tasks return, postponed and finished tasks stay out', () {
    final p = Plan()
      ..missions.addAll([
        Mission('old', '2026-11-03'),
        Mission('later', '2026-11-05'),
        Mission('finished', day, state: 'done'),
        Mission('skip', day, state: 'skipped'),
      ]);
    expect(p.today(day).map((m) => m.id), ['old']);
    expect(p.today('2026-11-05').map((m) => m.id), ['old', 'later']);
  });
  test('Exam Mode pauses growth, shrinks daily workload and expires', () {
    final p = Plan()
      ..examUntil = day
      ..dailyMissionLimit = 3;
    for (final id in ['growth', 'a', 'b', 'c']) {
      p.missions.add(Mission(id, day));
    }
    expect(p.today(day).map((m) => m.id), ['a']);
    expect(p.today('2026-11-05').length, 3);
  });
  test('daily limit changes only the prioritized Today list', () {
    final plan = Plan()
      ..missions.addAll([
        Mission('first', day),
        Mission('second', day, step: 1, note: 'Keep this checkpoint'),
        Mission('third', day),
        Mission('urgent', day, campus: 'Karachi', deadline: day),
      ]);
    final legacy = plan.toJson();
    expect(legacy.containsKey('dailyMissionLimit'), isFalse);
    expect(Plan.read(legacy).today(day).map((m) => m.id), ['urgent', 'first']);

    plan.dailyMissionLimit = 3;
    final reopened = Plan.read(plan.toJson());
    expect(reopened.today(day).map((m) => m.id), ['urgent', 'first', 'second']);
    reopened.dailyMissionLimit = 2;
    expect(reopened.today(day).length, 2);
    expect(reopened.missions.length, 4);
    expect(reopened.find('second')!.step, 1);
    expect(reopened.find('second')!.note, 'Keep this checkpoint');

    for (final invalid in [0, 4, null, '3', 3.0]) {
      legacy['dailyMissionLimit'] = invalid;
      final recovered = Plan.read(legacy);
      expect(recovered.dailyMissionLimit, 2);
      expect(recovered.missions.length, 4);
    }
  });
  test(
    'pending deadlines due today or tomorrow follow urgent FAST notices',
    () {
      Mission listing(String id, String deadline) =>
          Mission(id, day, url: 'https://example.org/$id', deadline: deadline);
      final dueToday = listing('due-today', day);
      final plan = Plan()
        ..dailyMissionLimit = 3
        ..missions.addAll([
          listing('routine', ''),
          listing('past', '2026-11-03'),
          listing('already-applied', day)
            ..recordApplication('applied', day, '', ''),
          listing('due-tomorrow', '2026-11-05'),
          dueToday,
          Mission('fast', day, campus: 'Karachi', deadline: day),
        ]);
      expect(plan.today(day).map((m) => m.id), [
        'fast',
        'due-today',
        'due-tomorrow',
      ]);
      dueToday.recordApplication('closed', day, '', '');
      expect(dueToday.deadline, day);
      expect(plan.today(day).map((m) => m.id), [
        'fast',
        'due-tomorrow',
        'routine',
      ]);
      plan.examUntil = day;
      expect(plan.today(day).map((m) => m.id), ['fast']);
    },
  );
  test(
    'language, exam mode, mission notes and checkpoint survive a reload',
    () {
      final p = Plan()
        ..english = true
        ..examUntil = day;
      p.missions.add(
        Mission('demo0', day, state: 'running', step: 2, note: 'draft'),
      );
      final restored = Plan.read(jsonDecode(jsonEncode(p.toJson())));
      expect(restored.toJson(), p.toJson());
      expect(restored.find('demo0')!.demo, isTrue);
      expect(Mission('listing-1', day).demo, isFalse);
    },
  );
}
