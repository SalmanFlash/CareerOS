import 'package:careeros/discovery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cached source ages keep exact visibility boundaries after reload', () {
    final checked = DateTime.utc(2026, 11, 13);
    final snapshot = BoardSnapshot.fromJson(
      BoardSnapshot(checked, []).toJson(),
    );
    expect(
      snapshot.stale(checked.add(const Duration(hours: 23, minutes: 59))),
      false,
    );
    expect(snapshot.stale(checked.add(const Duration(hours: 24))), true);
    expect(
      snapshot.expired(
        checked.add(const Duration(days: 6, hours: 23, minutes: 59)),
      ),
      false,
    );
    expect(snapshot.expired(checked.add(const Duration(days: 7))), true);
    expect(snapshot.listings, isEmpty);
  });
  final job = {
    'id': 123,
    'internal_job_id': 42,
    'title': 'Software Engineer Intern',
    'location': {'name': 'Remote - Karachi'},
    'absolute_url': 'https://example.org/opening/123',
  };
  test(
    'only technical internships with a usable employer link are included',
    () {
      final jobs = [
        job,
        job,
        {...job, 'internal_job_id': null},
        {...job, 'title': 'Internal Software Engineer'},
        {...job, 'title': 'HR Intern'},
        {...job, 'absolute_url': 'javascript:alert(1)'},
      ];
      final parsed = parseBoard('careem', {'jobs': jobs});
      expect(parsed.single.pakistan, isTrue);
      expect(parsed.single.id, 'gh-careem-123');
    },
  );
  test(
    'remote status and references to Pakistan in boilerplate do not confirm eligibility',
    () {
      final abroad = {
        ...job,
        'location': {'name': 'Remote - California'},
        'content': 'We have offices in Pakistan',
      };
      final listing = parseBoard('careem', {
        'jobs': [abroad],
      }).single;
      expect(listing.pakistan, isFalse);
      final checked = DateTime.utc(2026, 11, 4);
      final restored = BoardSnapshot.fromJson(
        BoardSnapshot(checked, [listing]).toJson(),
      );
      expect(restored.stale(checked.add(const Duration(days: 1))), isTrue);
      expect(restored.listings.single.url, listing.url);
    },
  );
  test('successful empty board and malformed response are different', () {
    expect(parseBoard('careem', {'jobs': []}), isEmpty);
    expect(
      () => parseBoard('careem', {'error': 'rate-limited'}),
      throwsFormatException,
    );
  });

  final event = {
    'id': '10abf511-1fa0-4cbd-8ea4-613019c86617',
    'name': 'Student AI Hackathon',
    'url': 'https://hackalendar.com/e/student-ai',
    'registrationUrl': 'https://organizer.example/register',
    'startAt': '2026-12-02',
    'registrationDeadline': null,
    'cityLabel': 'Online',
    'mode': 'online',
    'themes': ['ai', 'student'],
    'status': 'published',
  };
  test('hackathon feed keeps only safe, student-tagged published events', () {
    final listings = parseBoard('hackathons', {
      'data': [
        event,
        {...event, 'id': '20abf511-1fa0-4cbd-8ea4-613019c86617'},
        {
          ...event,
          'id': '30abf511-1fa0-4cbd-8ea4-613019c86617',
          'themes': ['ai'],
        },
        {
          ...event,
          'id': '40abf511-1fa0-4cbd-8ea4-613019c86617',
          'status': 'draft',
        },
        {
          ...event,
          'id': '50abf511-1fa0-4cbd-8ea4-613019c86617',
          'registrationUrl': 'javascript:alert(1)',
        },
      ],
    });
    expect(listings, hasLength(3));
    final saved = listings.firstWhere(
      (item) => item.id.endsWith('10abf511-1fa0-4cbd-8ea4-613019c86617'),
    );
    expect(saved.source, 'hackathons');
    expect(saved.registrationDeadline, isNull);
    expect(saved.registrationUrl, 'https://organizer.example/register');
    expect(saved.broadLocation, isTrue);
    final missingRegistration = listings.firstWhere(
      (item) => item.id.contains('50abf511'),
    );
    expect(missingRegistration.registrationUrl, isNull);
  });

  test(
    'hackathon pagination rejects repeated pages and unstable cursors',
    () async {
      final calls = <Uri>[];
      final first = {
        'data': [event],
        'meta': {'offset': 0, 'total': 1, 'hasMore': true, 'nextOffset': 1},
      };
      await expectLater(
        fetchBoardData('hackathons', (uri) async {
          calls.add(uri);
          return calls.length == 1
              ? first
              : {
                  'data': [event],
                  'meta': {
                    'offset': 1,
                    'total': 1,
                    'hasMore': false,
                    'nextOffset': null,
                  },
                };
        }),
        throwsFormatException,
      );
      expect(calls, hasLength(2));
      expect(calls.first.queryParameters['theme'], 'student');
      expect(calls.first.queryParameters['limit'], '100');
      await expectLater(
        fetchBoardData(
          'hackathons',
          (_) async => {
            'data': [event],
            'meta': {'offset': 0, 'total': 1, 'hasMore': true, 'nextOffset': 4},
          },
        ),
        throwsFormatException,
      );
    },
  );

  final announcement = {
    'title': 'University scholarship applications announced',
    'link': '/government/news/university-scholarships--2',
    'public_timestamp': '2020-09-04T07:23:00Z',
    'format': 'world_news_story',
    'application_deadline': 'ignored',
  };
  Map<String, dynamic> fundingResponse(List<Map<String, dynamic>> entries) => {
    'results': entries,
    'total': entries.length,
    'start': 0,
  };

  test(
    'funding search makes one fixed public request and keeps headline data',
    () async {
      final calls = <Uri>[];
      final payload = await fetchBoardData(ukFundingSource, (uri) async {
        calls.add(uri);
        return fundingResponse([
          announcement,
          {...announcement, 'title': 'Embassy reception'},
        ]);
      });
      final request = calls.single;
      expect(
        request.origin + request.path,
        'https://www.gov.uk/api/search.json',
      );
      expect(request.queryParameters, {
        'q': 'scholarships',
        'count': '12',
        'order': '-public_timestamp',
        'filter_world_locations': 'pakistan',
        'filter_format': 'world_news_story',
        'fields': 'title,link,public_timestamp,format',
      });
      final item = parseBoard(ukFundingSource, payload).single;
      expect(item.toJson(), {
        'id': 'govuk-university-scholarships--2',
        'title': announcement['title'],
        'location': '',
        'url': 'https://www.gov.uk/government/news/university-scholarships--2',
        'source': ukFundingSource,
        'sourceUpdatedAt': '2020-09-04T07:23:00.000Z',
      });
      expect(
        BoardSnapshot.fromJson(
          BoardSnapshot(DateTime.utc(2026), [item]).toJson(),
        ).listings.single.sourceUpdatedAt,
        item.sourceUpdatedAt,
      );
    },
  );

  test('funding source rejects partial, duplicate and unsafe results', () {
    expect(parseBoard(ukFundingSource, fundingResponse([])), isEmpty);
    final malformed = [
      {
        ...fundingResponse([announcement]),
        'total': 15,
      },
      fundingResponse([announcement, announcement]),
      for (final path in [
        '//example.org/government/news/substitution',
        '/government/news/../substitution',
        '/government/news/scholarships?tracking=1',
      ])
        fundingResponse([
          {...announcement, 'link': path},
        ]),
      for (final timestamp in ['2099-01-01T12:00:00Z', '2020-02-31T12:00:00Z'])
        fundingResponse([
          {...announcement, 'public_timestamp': timestamp},
        ]),
    ];
    for (final payload in malformed) {
      expect(() => parseBoard(ukFundingSource, payload), throwsFormatException);
    }
  });
}
