import 'discovery.dart';

class PublicFeed {
  PublicFeed(this.generated, this.boards, this.failed);
  final DateTime generated;
  final Map<String, BoardSnapshot> boards;
  final Set<String> failed;
  Map<String, dynamic> toJson() => {
    'version': 1,
    'generated': generated.toUtc().toIso8601String(),
    'boards': {
      for (final entry in boards.entries)
        if (entry.key != ukFundingSource) entry.key: entry.value.toJson(),
    },
    'failed': failed.where((key) => key != ukFundingSource).toList(),
    if (boards[ukFundingSource] case final funding?)
      'fundingAnnouncements': funding.toJson(),
    if (failed.contains(ukFundingSource)) 'fundingAnnouncementsFailed': true,
  };
}

PublicFeed readPublicFeed(Map data, DateTime now) {
  final generated = DateTime.tryParse(
    data['generated'] is String ? data['generated'] : '',
  );
  final snapshots = data['boards'];
  final failed = data['failed'];
  final fundingFailed = data['fundingAnnouncementsFailed'];
  if (data['version'] != 1 ||
      generated == null ||
      generated.isAfter(now.add(const Duration(minutes: 5))) ||
      snapshots is! Map ||
      failed is! List ||
      failed.length >= boards.length ||
      failed.any((k) => !boards.containsKey(k) || k == ukFundingSource) ||
      snapshots.keys.any(
        (k) => !boards.containsKey(k) || k == ukFundingSource,
      ) ||
      (fundingFailed != null && fundingFailed != true)) {
    throw const FormatException();
  }
  // Version 1 readers before the funding panel only read boards and failed.
  final allSnapshots = {
    ...snapshots,
    if (data.containsKey('fundingAnnouncements'))
      ukFundingSource: data['fundingAnnouncements'],
  };
  final parsed = <String, BoardSnapshot>{};
  for (final key in allSnapshots.keys) {
    final raw = allSnapshots[key];
    if (raw is! Map ||
        raw['checked'] is! String ||
        raw['jobs'] is! List ||
        (raw['jobs'] as List).length >
            (key == ukFundingSource ? fundingAnnouncementLimit : 500))
      throw const FormatException();
    final checked = DateTime.tryParse(raw['checked']);
    if (checked == null || checked.isAfter(generated))
      throw const FormatException();
    final jobs = <Listing>[];
    final ids = <String>{};
    for (final job in raw['jobs']) {
      if (job is! Map ||
          [
            'id',
            'title',
            'location',
            'url',
            'source',
          ].any((k) => job[k] is! String || (job[k] as String).length > 8192) ||
          job['source'] != key ||
          (key != ukFundingSource && !_validSourceId(key, job['id'])) ||
          !ids.add(job['id']))
        throw const FormatException();
      for (final field in [
        'registrationUrl',
        'registrationDeadline',
        'startsAt',
        'mode',
      ]) {
        final value = job[field];
        if (value != null && (value is! String || value.length > 2048)) {
          throw const FormatException();
        }
      }
      final registrationUrl = job['registrationUrl'];
      if (registrationUrl != null) {
        final uri = Uri.tryParse(registrationUrl as String);
        if (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty)
          throw const FormatException();
      }
      if (key == 'hackathons') {
        final deadline = job['registrationDeadline'];
        final startsAt = job['startsAt'];
        if ((deadline != null &&
                DateTime.tryParse(deadline as String) == null) ||
            (startsAt != null &&
                DateTime.tryParse(startsAt as String) == null) ||
            (job['mode'] != null &&
                !const {'in_person', 'online', 'hybrid'}.contains(job['mode'])))
          throw const FormatException();
      }
      final uri = Uri.tryParse(job['url']);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty)
        throw const FormatException();
      if (key == ukFundingSource) {
        final listing = fundingAnnouncement(
          job['title'],
          uri.path,
          job['sourceUpdatedAt'],
          checked,
        );
        if (listing == null ||
            listing.id != job['id'] ||
            listing.url != job['url'] ||
            job['location'] != '' ||
            job['registrationUrl'] != null ||
            job['registrationDeadline'] != null ||
            job['startsAt'] != null ||
            job['mode'] != null) {
          throw const FormatException();
        }
        jobs.add(listing);
      } else {
        jobs.add(Listing.fromJson({...job}..remove('sourceUpdatedAt')));
      }
    }
    parsed[key] = BoardSnapshot(checked, jobs);
  }
  return PublicFeed(generated, parsed, {
    ...failed.cast<String>(),
    if (fundingFailed == true) ukFundingSource,
  });
}

bool _validSourceId(String source, String id) {
  if (source == 'hackathons') {
    return RegExp(
      r'^ha-[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      caseSensitive: false,
    ).hasMatch(id);
  }
  return RegExp(
    (source == 'cern' ? '^sr-' : '^gh-') + source + r'-\d+$',
  ).hasMatch(id);
}

/// A scheduled snapshot must not overwrite a newer direct check on this device.
void mergePublicFeed(
  Map<String, BoardSnapshot> current,
  Set<String> failed,
  PublicFeed incoming,
) {
  for (final key in boards.keys) {
    final local = current[key], remote = incoming.boards[key];
    if (local != null && local.checked.isAfter(incoming.generated)) continue;
    if (remote != null &&
        (local == null || !local.checked.isAfter(remote.checked))) {
      current[key] = remote;
      if (!incoming.failed.contains(key)) failed.remove(key);
    }
    if (incoming.failed.contains(key)) failed.add(key);
  }
}
