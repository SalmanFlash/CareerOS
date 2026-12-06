const ukFundingSource = 'uk-funding';
const fundingAnnouncementLimit = 12;

const boards = {
  'careem': 'Careem',
  'gomotive': 'Motive',
  'canonical': 'Canonical',
  'cloudflare': 'Cloudflare',
  'databricks': 'Databricks',
  'cern': 'CERN Summer Students',
  'hackathons': 'Student-tagged hackathons (Hackalendar)',
  ukFundingSource: 'GOV.UK Pakistan funding announcements',
};

final _internship = RegExp(
  r'\b(interns?|internships?|co[ -]?op)\b',
  caseSensitive: false,
);
final _pakistan = RegExp(
  r'\b(Pakistan|Lahore|Karachi|Islamabad|Rawalpindi|Faisalabad|Peshawar)\b',
  caseSensitive: false,
);
final _technical = RegExp(
  r'\b(software|engineer\w*|infrastructure|data|security|cyber\w*|developer|programming|research|AI|ML|machine learning|technical|technology|product management|product manager)\b',
  caseSensitive: false,
);

class Listing {
  const Listing(
    this.id,
    this.title,
    this.location,
    this.url,
    this.source, {
    this.registrationUrl,
    this.registrationDeadline,
    this.startsAt,
    this.mode,
    this.sourceUpdatedAt,
  });
  final String id, title, location, url, source;
  final String? registrationUrl, registrationDeadline, startsAt, mode;
  final String? sourceUpdatedAt;
  bool get pakistan => _pakistan.hasMatch(location);
  bool get broadLocation => RegExp(
    r'\b(remote|online|worldwide|global)\b',
    caseSensitive: false,
  ).hasMatch(location);
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'location': location,
    'url': url,
    'source': source,
    if (registrationUrl != null) 'registrationUrl': registrationUrl,
    if (registrationDeadline != null)
      'registrationDeadline': registrationDeadline,
    if (startsAt != null) 'startsAt': startsAt,
    if (mode != null) 'mode': mode,
    if (sourceUpdatedAt != null) 'sourceUpdatedAt': sourceUpdatedAt,
  };
  factory Listing.fromJson(Map j) => Listing(
    j['id'],
    j['title'],
    j['location'],
    j['url'],
    j['source'],
    registrationUrl: j['registrationUrl'],
    registrationDeadline: j['registrationDeadline'],
    startsAt: j['startsAt'],
    mode: j['mode'],
    sourceUpdatedAt: j['sourceUpdatedAt'],
  );
}

/// Only structured posting fields are used. Employer boilerplate can mention
/// countries unrelated to the role, so it is never used to confirm location.
List<Listing> parseBoard(String source, Map response) {
  if (source == 'cern') return parseCern(response);
  if (source == 'hackathons') return parseHackathons(response);
  if (source == ukFundingSource) return _parseFundingAnnouncements(response);
  final jobs = response['jobs'];
  if (jobs is! List) throw const FormatException('Invalid job board');
  final result = <String, Listing>{};
  for (final job in jobs.whereType<Map>()) {
    final title = job['title'];
    final id = job['id'];
    if (title is! String ||
        id is! int ||
        job['internal_job_id'] == null ||
        !_internship.hasMatch(title) ||
        !_technical.hasMatch(title))
      continue;
    final rawUrl = job['absolute_url'];
    final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty)
      continue;
    final location = job['location'] is Map ? job['location']['name'] : null;
    result[rawUrl] = Listing(
      'gh-$source-$id',
      title,
      location is String ? location : '',
      rawUrl,
      source,
    );
  }
  return result.values.toList();
}

class BoardSnapshot {
  BoardSnapshot(this.checked, this.listings);
  final DateTime checked;
  final List<Listing> listings;
  bool stale(DateTime now) =>
      now.difference(checked) >= const Duration(hours: 24);
  bool expired(DateTime now) =>
      now.difference(checked) >= const Duration(days: 7);
  Map<String, dynamic> toJson() => {
    'checked': checked.toUtc().toIso8601String(),
    'jobs': listings.map((l) => l.toJson()).toList(),
  };
  factory BoardSnapshot.fromJson(Map j) => BoardSnapshot(
    DateTime.parse(j['checked']),
    (j['jobs'] as List).map((l) => Listing.fromJson(l)).toList(),
  );
}

/// A partial or changing page set fails; callers keep the previous snapshot.
Future<Map> fetchBoardData(String source, Future<Map> Function(Uri) get) async {
  if (!boards.containsKey(source))
    throw const FormatException('Unknown source');
  if (source == ukFundingSource) {
    return get(
      Uri.https('www.gov.uk', '/api/search.json', {
        'q': 'scholarships',
        'count': fundingAnnouncementLimit.toString(),
        'order': '-public_timestamp',
        'filter_world_locations': 'pakistan',
        'filter_format': 'world_news_story',
        'fields': 'title,link,public_timestamp,format',
      }),
    );
  }
  if (source != 'cern') {
    if (source == 'hackathons') {
      final events = <Map>[];
      final ids = <String>{};
      var offset = 0;
      for (var page = 0; page < 5; page++) {
        final data = await get(
          Uri.https('hackalendar.com', '/api/events', {
            'theme': 'student',
            'limit': '100',
            'offset': offset.toString(),
          }),
        );
        final content = data['data'], meta = data['meta'];
        if (content is! List ||
            content.length > 100 ||
            meta is! Map ||
            meta['offset'] != offset ||
            meta['total'] != content.length ||
            meta['hasMore'] is! bool)
          throw const FormatException('Incomplete hackathon page');
        for (final event in content) {
          if (event is! Map || event['id'] is! String || !ids.add(event['id']))
            throw const FormatException('Repeated hackathon page');
          events.add(event);
        }
        if (meta['hasMore'] == false) return {'data': events};
        final next = meta['nextOffset'];
        if (next is! int || next != offset + content.length || content.isEmpty)
          throw const FormatException('Invalid hackathon cursor');
        offset = next;
      }
      throw const FormatException('Hackathon page limit');
    }
    return get(
      Uri.parse('https://boards-api.greenhouse.io/v1/boards/$source/jobs'),
    );
  }
  final content = <Map>[];
  final ids = <String>{};
  int? total;
  for (var page = 0; page < 5; page++) {
    final data = await get(
      Uri.https('api.smartrecruiters.com', '/v1/companies/CERN/postings', {
        'destination': 'PUBLIC',
        'limit': '100',
        'offset': content.length.toString(),
      }),
    );
    final found = data['totalFound'], items = data['content'];
    if (found is! int ||
        found < 0 ||
        found > 500 ||
        data['offset'] != content.length ||
        items is! List ||
        items.length > 100 ||
        (total != null && total != found))
      throw const FormatException('Incomplete source');
    total = found;
    for (final item in items) {
      if (item is! Map || item['id'] is! String || !ids.add(item['id'])) {
        throw const FormatException('Repeated or invalid source page');
      }
      content.add(item);
    }
    if (content.length == total) return {'content': content};
    if (items.isEmpty || content.length > total)
      throw const FormatException('Incomplete source');
  }
  throw const FormatException('Source page limit');
}

final _fundingTitle = RegExp(
  r'\b(scholarships?|fellowships?)\b',
  caseSensitive: false,
);
final _fundingPath = RegExp(r'^/government/news/([a-z0-9]+(?:-+[a-z0-9]+)*)$');
final _fundingTimestamp = RegExp(
  r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?Z$',
);

/// Normalize both direct GOV.UK results and the published copy by the same rules.
Listing? fundingAnnouncement(
  Object? title,
  Object? path,
  Object? timestamp,
  DateTime checked,
) {
  if (title is! String ||
      title.length > 500 ||
      !_fundingTitle.hasMatch(title) ||
      path is! String ||
      path.length > 300 ||
      timestamp is! String ||
      !_fundingTimestamp.hasMatch(timestamp)) {
    return null;
  }
  final match = _fundingPath.firstMatch(path);
  final updated = DateTime.tryParse(timestamp);
  if (match == null ||
      match.end != path.length ||
      updated == null ||
      updated.toIso8601String().substring(0, 19) !=
          timestamp.substring(0, 19) ||
      updated.isAfter(checked.add(const Duration(minutes: 5)))) {
    return null;
  }
  return Listing(
    'govuk-${match.group(1)}',
    title,
    '',
    'https://www.gov.uk$path',
    ukFundingSource,
    sourceUpdatedAt: updated.toIso8601String(),
  );
}

List<Listing> _parseFundingAnnouncements(Map response) {
  final results = response['results'];
  final total = response['total'];
  if (results is! List ||
      total is! int ||
      total < 0 ||
      response['start'] != 0 ||
      results.length !=
          (total < fundingAnnouncementLimit
              ? total
              : fundingAnnouncementLimit)) {
    throw const FormatException('Incomplete GOV.UK search response');
  }

  final announcements = <Listing>[];
  final ids = <String>{};
  final checked = DateTime.now().toUtc();
  for (final item in results) {
    if (item is! Map ||
        item['title'] is! String ||
        item['format'] != 'world_news_story') {
      throw const FormatException('Invalid GOV.UK search result');
    }
    if (!_fundingTitle.hasMatch(item['title'])) continue;
    final announcement = fundingAnnouncement(
      item['title'],
      item['link'],
      item['public_timestamp'],
      checked,
    );
    if (announcement == null || !ids.add(announcement.id)) {
      throw const FormatException('Invalid or repeated GOV.UK announcement');
    }
    announcements.add(announcement);
  }
  return announcements;
}

List<Listing> parseHackathons(Map response) {
  final content = response['data'];
  if (content is! List || content.length > 500)
    throw const FormatException('Invalid hackathon source');
  final events = <String, Listing>{};
  final idPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  bool safeHttps(Object? value) {
    if (value is! String || value.length > 2048) return false;
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  bool dateBoundary(Object? value) =>
      value == null ||
      (value is String &&
          value.length <= 40 &&
          DateTime.tryParse(value) != null);

  for (final event in content) {
    if (event is! Map ||
        event['id'] is! String ||
        !idPattern.hasMatch(event['id']) ||
        event['name'] is! String ||
        (event['name'] as String).trim().isEmpty ||
        (event['name'] as String).length > 500 ||
        event['status'] != 'published' ||
        event['cancelled'] == true ||
        event['themes'] is! List ||
        !(event['themes'] as List).contains('student') ||
        !safeHttps(event['url']) ||
        !dateBoundary(event['startAt']) ||
        !dateBoundary(event['registrationDeadline']))
      continue;
    final registrationUrl = event['registrationUrl'];
    final usableRegistrationUrl = safeHttps(registrationUrl)
        ? registrationUrl as String
        : null;
    final rawCity = event['cityLabel'];
    final city = rawCity is String && rawCity.length <= 120 ? rawCity : '';
    final rawMode = event['mode'];
    final mode = const {'in_person', 'online', 'hybrid'}.contains(rawMode)
        ? rawMode as String
        : '';
    final location = [city, mode].where((v) => v.isNotEmpty).join(' · ');
    final id = event['id'] as String;
    events[id] = Listing(
      'ha-$id',
      event['name'] as String,
      location,
      event['url'] as String,
      'hackathons',
      registrationUrl: usableRegistrationUrl,
      registrationDeadline: event['registrationDeadline'] as String?,
      startsAt: event['startAt'] as String?,
      mode: mode.isEmpty ? null : mode,
    );
  }
  return events.values.toList();
}

List<Listing> parseCern(Map response) {
  final content = response['content'];
  if (content is! List) throw const FormatException('Invalid CERN source');
  final jobs = <String, Listing>{};
  for (final item in content) {
    if (item is! Map) throw const FormatException('Invalid CERN posting');
    final id = item['id'], title = item['name'];
    // Graduate/technical/short-term roles have different eligibility policies.
    if (id is! String ||
        !RegExp(r'^\d+$').hasMatch(id) ||
        title is! String ||
        !RegExp(
          r'^CERN (OPENLAB )?Summer Student Programme\b',
          caseSensitive: false,
        ).hasMatch(title) ||
        item['visibility'] != 'PUBLIC' ||
        item['company'] is! Map ||
        item['company']['identifier'] != 'CERN')
      continue;
    final location = item['location'] is Map
        ? item['location']['fullLocation']
        : null;
    jobs[id] = Listing(
      'sr-cern-$id',
      title,
      location is String ? location : '',
      'https://jobs.smartrecruiters.com/CERN/$id',
      'cern',
    );
  }
  return jobs.values.toList();
}
