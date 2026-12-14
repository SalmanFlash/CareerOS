import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'plan.dart';
import 'discovery.dart';
import 'public_feed.dart';
import 'backup.dart';
import 'coaching.dart';
import 'calendar.dart';

@JS('fetch')
external JSPromise<_Response> fetchBoard(JSString url, JSObject options);
@JS('AbortSignal.timeout')
external JSObject requestTimeout(int milliseconds);
extension type _Response(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSString> text();
}

@JS('localStorage.getItem')
external JSString? readStore(JSString key);
@JS('localStorage.setItem')
external void writeStore(JSString key, JSString value);
@JS('careerosOpenPlan')
external JSPromise<JSString> openPlanStore(
  JSString? legacy,
  JSBoolean legacyValid,
  JSBoolean legacyReadable,
);
@JS('careerosSavePlan')
external JSPromise<JSNumber?> savePlanStore(JSNumber revision, JSString raw);
@JS('location.reload')
external void reloadApp();
@JS('window.open')
external void openSource(JSString url, JSString target, JSString features);
@JS('careerosOfflineStatus')
external JSString get shellStatus;
@JS('careerosInstallState')
external JSString installState();
@JS('careerosInstall')
external JSPromise<JSAny?> installApp();
@JS('careerosUpdateState')
external JSString updateState();
@JS('careerosCheckUpdate')
external JSPromise<JSAny?> checkUpdate();
@JS('addEventListener')
external void addBrowserEvent(JSString type, JSFunction callback);
@JS('removeEventListener')
external void removeBrowserEvent(JSString type, JSFunction callback);
@JS('careerosBackup.encrypt')
external JSPromise<JSString> encryptBackup(JSString text, JSString password);
@JS('careerosBackup.decrypt')
external JSPromise<JSString> decryptBackup(JSString text, JSString password);
@JS('careerosBackup.pick')
external JSPromise<JSString> pickBackup();
@JS('careerosBackup.download')
external void downloadBackup(JSString text);
@JS('careerosDownloadCalendar')
external void downloadCalendar(JSString text);

const hosted = bool.fromEnvironment('CAREEROS_HOSTED');

const ink = Color(0xff080611),
    surface = Color(0xff171024),
    lilac = Color(0xffb996ff);
void main() => runApp(
  MaterialApp(
    title: 'CareerOS',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: ink,
      colorScheme: ColorScheme.fromSeed(
        seedColor: lilac,
        brightness: Brightness.dark,
      ).copyWith(surface: surface, primary: lilac),
    ),
    home: const Desk(),
  ),
);

class Desk extends StatefulWidget {
  const Desk({super.key});
  @override
  State<Desk> createState() => _DeskState();
}

class _DeskState extends State<Desk> {
  Plan plan = Plan();
  int tab = 0;
  final feed = <String, BoardSnapshot>{};
  final failedBoards = <String>{};
  bool searching = false, pkOnly = false, showCoverage = false;
  String publicStatus = 'loading';
  DateTime? publicChecked;
  String query = '';
  String progressStage = '';
  int limit = 5;
  DateTime? lastAttempt;
  bool saved = true, unreadable = false;
  bool openingPlan = true, planConflict = false, legacyChanged = false;
  int? storageRevision;
  int planEditCount = 0, savedEditCount = 0;
  Future<void> planWrites = Future<void>.value();
  bool importSaving = false;
  Plan? legacyRecovery;
  late String today;
  Timer? clock;
  String? focus;
  int draftRevision = 0;
  Map<String, dynamic>? gmail;
  bool gmailLoading = false, gmailOffline = false;
  late final JSFunction appStatusListener;
  bool backupBusy = false;
  String backupMessage = '', preparedBackup = '';
  String t(String ur, String en) => plan.english ? en : ur;
  String word(Words pair) => t(pair.$1, pair.$2);
  @override
  void initState() {
    super.initState();
    today = dayAt(DateTime.now());
    try {
      final raw = readStore('careeros.boards.v1'.toJS)?.toDart;
      if (raw != null) {
        final cached = jsonDecode(raw) as Map;
        for (final key in boards.keys) {
          if (cached[key] is Map)
            feed[key] = BoardSnapshot.fromJson(cached[key]);
        }
      }
    } catch (_) {
      /* A fresh search replaces unusable cached public data. */
    }
    unawaited(loadPlan());
    appStatusListener = ((JSAny? _) {
      if (mounted && tab == 4) setState(() {});
    }).toJS;
    addBrowserEvent('careeros-app-status'.toJS, appStatusListener);
    clock = Timer.periodic(const Duration(seconds: 30), (_) {
      final date = dayAt(DateTime.now());
      if (date != today) setState(() => today = date);
      refreshGmail();
    });
    refreshGmail();
    if (hosted) refreshPublishedFeed();
  }

  @override
  void dispose() {
    clock?.cancel();
    removeBrowserEvent('careeros-app-status'.toJS, appStatusListener);
    searchInput.dispose();
    super.dispose();
  }

  Future<void> loadPlan() async {
    String? raw;
    Plan? previous;
    var readable = false, valid = false;
    try {
      raw = readStore('careeros.v1'.toJS)?.toDart;
      readable = true;
      previous = raw == null ? Plan() : Plan.read(jsonDecode(raw));
      valid = true;
    } catch (_) {
      // Never seed a missing database with an unreadable legacy plan.
    }
    try {
      final result =
          jsonDecode(
                (await openPlanStore(
                  raw?.toJS,
                  valid.toJS,
                  readable.toJS,
                ).toDart).toDart,
              )
              as Map;
      final loadedRaw = result['raw'] as String?;
      final loaded = loadedRaw == null
          ? Plan()
          : Plan.read(jsonDecode(loadedRaw));
      if (!mounted) return;
      setState(() {
        plan = loaded;
        storageRevision = result['revision'] as int;
        legacyChanged = result['legacyChanged'] == true;
        if (legacyChanged && raw != null) legacyRecovery = previous;
        openingPlan = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        plan = previous ?? Plan();
        saved = false;
        unreadable = !valid;
        openingPlan = false;
      });
    }
  }

  Future<int?> commitPlan(int revision, String raw) async =>
      (await savePlanStore(revision.toJS, raw.toJS).toDart)?.toDartInt;

  Future<bool> change(VoidCallback action) {
    if (importSaving) return Future.value(false);
    setState(action);
    final edit = ++planEditCount;
    if (storageRevision == null || planConflict) return Future.value(false);
    final raw = jsonEncode(plan.toJson());
    final write = planWrites.then((_) async {
      if (planConflict) return false;
      try {
        final next = await commitPlan(storageRevision!, raw);
        if (next == null) {
          planConflict = true;
          saved = false;
        } else {
          storageRevision = next;
          savedEditCount = edit;
          saved = true;
        }
      } catch (_) {
        saved = false;
      }
      if (mounted) setState(() {});
      return saved;
    });
    planWrites = write.then<void>((_) {});
    return write;
  }

  void go(int i) => setState(() {
    if (tab != i) progressStage = '';
    focus = null;
    tab = i;
  });
  Future<void> add(Mission m, {bool start = false}) async {
    final applied = await change(() {
      if (plan.find(m.id) == null) {
        if (start) m.state = 'running';
        plan.missions.add(m);
      }
      tab = 0;
      focus = start ? m.id : null;
    });
    if (applied && mounted && !start && !plan.today(today).contains(m))
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t('Mission Progress mein save hai.', 'Mission saved in Progress.'),
          ),
        ),
      );
  }

  List<String> get tabs => [
    t('Aaj', 'Today'),
    t('Mauqay', 'Opportunities'),
    t('Taraqqi', 'Growth'),
    'Progress',
  ];
  static const icons = [
    Icons.wb_sunny_outlined,
    Icons.explore_outlined,
    Icons.eco_outlined,
    Icons.insights_outlined,
  ];
  Widget eyebrow(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      color: lilac,
      fontWeight: FontWeight.w700,
      letterSpacing: 1.6,
      fontSize: 12,
    ),
  );
  Widget heading(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 32,
      height: 1.15,
      fontWeight: FontWeight.w700,
      letterSpacing: -1,
    ),
  );
  Widget panel(List<Widget> items, {bool accent = false}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: accent ? const Color(0xff25163a) : surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: accent ? const Color(0xff64478a) : const Color(0xff342a43),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: items,
    ),
  );
  Widget button(String label, VoidCallback onTap) =>
      FilledButton(onPressed: onTap, child: Text(label));
  Widget link(String label, VoidCallback onTap) =>
      TextButton(onPressed: onTap, child: Text(label));
  Widget titleText(String s) => Text(
    s,
    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 21),
  );
  String stateName(Mission m) => switch (m.state) {
    'done' => t('Mukammal', 'Completed'),
    'skipped' => t('Skip kiya', 'Skipped'),
    'running' => t('Jaari hai', 'In progress'),
    _ =>
      m.day.compareTo(today) > 0
          ? t('Baad ke liye', 'Postponed')
          : t('Tayyar', 'Planned'),
  };
  Widget get brand => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.layers_rounded, color: lilac),
      const SizedBox(width: 9),
      Text(
        'CareerOS',
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    if (openingPlan) {
      return const Scaffold(
        body: Center(child: Text('CareerOS plan load ho raha hai…')),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 850;
    final active = plan.find(focus ?? '');
    final content = active != null
        ? guide(active)
        : switch (tab) {
            0 => daily(),
            1 => opps(),
            2 => growth(),
            3 => progress(),
            _ => settings(),
          };
    return Scaffold(
      appBar: AppBar(
        title: brand,
        backgroundColor: ink,
        actions: [
          IconButton(
            tooltip: t('Settings aur zabaan', 'Settings and language'),
            icon: const Icon(Icons.tune),
            onPressed: () => go(4),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Row(
        children: [
          if (wide)
            SizedBox(
              width: 200,
              child: Column(
                children: [
                  const SizedBox(height: 22),
                  for (var i = 0; i < 4; i++)
                    ListTile(
                      selected: tab == i,
                      leading: Icon(icons[i]),
                      title: Text(tabs[i]),
                      onTap: () => go(i),
                    ),
                ],
              ),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView(
                  key: ValueKey(focus ?? tab),
                  padding: EdgeInsets.all(wide ? 32 : 18),
                  children: [
                    if (planConflict)
                      panel([
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            t(
                              'CareerOS ki doosri window ne naya plan save kiya. Is window ki unsaved tabdeeliyan backup mein rakh sakte ho.',
                              'Another CareerOS window saved a newer plan. You can export this window’s unsaved edits before reloading.',
                            ),
                          ),
                        ),
                        link(
                          t('Backup settings', 'Backup settings'),
                          () => go(4),
                        ),
                        link(
                          t('Saved plan dobara kholo', 'Reload saved plan'),
                          () => reloadApp(),
                        ),
                      ])
                    else if (!saved)
                      panel([
                        Text(
                          t(
                            'Data save nahi ho saka. Is session ki tabdeeliyan refresh par kho sakti hain.',
                            'Storage is unavailable. Session changes may be lost on refresh.',
                          ),
                        ),
                      ]),
                    if (legacyChanged)
                      panel([
                        Text(
                          t(
                            'Purani CareerOS storage mein alag plan mila. Current plan khula hai. Purani copy Settings se export kar sakte ho agar available ho.',
                            'Earlier CareerOS storage differs. The current plan is open. You can export the earlier copy in Settings if it is readable.',
                          ),
                        ),
                      ]),
                    ...content,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab < 4 ? tab : 0,
              onDestinationSelected: go,
              destinations: [
                for (var i = 0; i < 4; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: tabs[i]),
              ],
            ),
    );
  }

  List<Widget> daily() {
    final list = plan.today(today);
    final followUps = plan.followUps(today);
    final deadlines = deadlineReminders(plan, today);
    return [
      eyebrow('PKT  /  ' + today),
      const SizedBox(height: 8),
      heading(t('Aaj ka focus', 'Today’s focus')),
      const SizedBox(height: 18),
      if (plan.exam(today))
        panel([
          eyebrow('Exam Mode'),
          Text(
            t(
              'Aaj sirf ek mission. Growth tasks pause hain.',
              'One mission today. Growth tasks are paused.',
            ),
          ),
        ]),
      ...gmailCards(),
      if (deadlines.isNotEmpty) deadlineReminderPanel(deadlines),
      if (followUps.isNotEmpty)
        panel([
          eyebrow(t('Application follow-ups', 'Application follow-ups')),
          Text(
            t(
              '${followUps.length} follow-ups ki tareekh aa gayi hai. Ye sirf app ke andar reminders hain.',
              '${followUps.length} follow-ups are due. These reminders appear inside the app only.',
            ),
          ),
          for (final m in followUps.take(plan.exam(today) ? 1 : 3)) ...[
            titleText(word(m.label)),
            Text(
              '${word(applicationStages[m.applicationStage]!)} · ${m.followUp} PKT',
            ),
            Wrap(
              children: [
                button(
                  t('Application badlo', 'Update application'),
                  () => applicationEditor(m),
                ),
                if (CalendarKind.followUp.dateFor(m) != null)
                  calendarLink(m, CalendarKind.followUp),
                link(
                  t('Follow-up kal', 'Follow up tomorrow'),
                  () => change(
                    () => m.followUp = dayAt(
                      DateTime.now().add(const Duration(days: 1)),
                    ),
                  ),
                ),
              ],
            ),
          ],
          link(t('Saara record dekho', 'View all records'), () => go(3)),
        ]),
      if (list.isEmpty)
        panel([
          eyebrow(t('Agla kaam', 'Next action')),
          titleText(t('Apna pehla kaam chuno', 'Choose your next task')),
          Text(
            t(
              'Apni listing lao ya demo ke saath pehla step try karo.',
              'Bring your own listing or try the first step with a demo.',
            ),
          ),
          button(t('Mauqay dekho', 'Explore opportunities'), () => go(1)),
        ], accent: true),
      for (final (i, m) in list.indexed)
        panel([
          eyebrow(
            (m.demo ? 'DEMO   /   ' : '') +
                (i == 0
                    ? t('Agla kaam', 'Next action')
                    : t('Aaj ka mission', 'Today’s mission')),
          ),
          titleText(word(m.label)),
          if (m.campus.isNotEmpty) universitySource(m),
          if (m.canTrackApplication && validDay(m.deadline))
            applicationDeadlineText(m),
          if (m.eligibility.isNotEmpty) applicationEligibilityText(m),
          if (m.canTrackApplication)
            link(
              m.tracked
                  ? t('Application badlo', 'Update application')
                  : t('Application track karo', 'Track application'),
              () => applicationEditor(m),
            ),
          Text((m.campus.isEmpty ? '15 min   ·   ' : '') + stateName(m)),
          Wrap(
            spacing: 6,
            children: [
              button(
                t('Mere saath karo', 'Do it with me'),
                () => change(() {
                  m.state = 'running';
                  focus = m.id;
                }),
              ),
              link(
                t('Kal karo', 'Postpone'),
                () => change(() {
                  m.day = dayAt(DateTime.now().add(const Duration(days: 1)));
                  m.state = 'planned';
                }),
              ),
              link(
                t('Skip karo', 'Skip'),
                () => change(() => m.state = 'skipped'),
              ),
            ],
          ),
        ], accent: i == 0),
      ExpansionTile(
        title: Text(
          t(
            'Notice khud add karo (optional)',
            'Add a notice manually (optional)',
          ),
        ),
        children: [
          panel([
            eyebrow('FAST'),
            titleText(
              t(
                'University ki email se kaam save karo',
                'Save an action from university email',
              ),
            ),
            Text(
              t(
                'Email ka subject aur apna agla kaam likho. Agar deadline di hai toh woh bhi save karo.',
                'Enter the subject and the action you need to take. Add the deadline if the notice gives one.',
              ),
            ),
            link(
              t('FAST notice add karo', 'Add FAST notice'),
              () => universityNotice(),
            ),
          ]),
        ],
      ),
      if (saved)
        Text(
          savedEditCount == planEditCount
              ? t('Is device par save hai.', 'Saved on this device.')
              : t('Is device par save ho raha hai…', 'Saving to this device…'),
          style: const TextStyle(color: Colors.white60),
        ),
    ];
  }

  List<Widget> opps() => [
    eyebrow(t('Talash', 'Discover')),
    const SizedBox(height: 8),
    heading(tabs[1]),
    const SizedBox(height: 18),
    ...discoveryCards(),
    panel([
      titleText(t('Apna mauqa add karo', 'Bring your own opportunity')),
      Text(
        t(
          'Asli listing ka link save karo. Pehla mission eligibility check karna hoga.',
          'Save an original listing. Your first mission is to verify eligibility.',
        ),
      ),
      button(t('Listing add karo', 'Add listing'), () => edit()),
    ], accent: true),
    panel([
      eyebrow(t('Manual source coverage', 'Manual source coverage')),
      titleText(
        t('Scholarships aur fellowships', 'Scholarships and fellowships'),
      ),
      Text(
        t(
          'In portals ko khol kar official listing khud verify karo. Ye sources automatically scan nahi hote aur eligibility/deadline infer nahi ki jati.',
          'Open these portals and verify each official listing yourself. They are not scanned automatically; eligibility and deadlines are not inferred.',
        ),
      ),
      link(
        t('HEC Scholarships', 'HEC Scholarships'),
        () => openSource(
          'https://www.hec.gov.pk/english/scholarshipsgrants/Pages/default.aspx'
              .toJS,
          '_blank'.toJS,
          'noopener,noreferrer'.toJS,
        ),
      ),
      link(
        t('USEFP Pakistan programmes', 'USEFP Pakistan programmes'),
        () => openSource(
          'https://www.usefp.org/scholarships/'.toJS,
          '_blank'.toJS,
          'noopener,noreferrer'.toJS,
        ),
      ),
      link(
        t('Erasmus Mundus programmes', 'Erasmus Mundus programmes'),
        () => openSource(
          'https://erasmus-plus.ec.europa.eu/opportunities/individuals/students/erasmus-mundus-joint-masters'
              .toJS,
          '_blank'.toJS,
          'noopener,noreferrer'.toJS,
        ),
      ),
    ]),
    for (final (i, o) in opportunities.indexed)
      panel([
        eyebrow('Demo'),
        titleText(word(o.$1)),
        Text(
          t(
            'Practice listing • eligibility aur deadline maloom nahi.',
            'Practice listing • eligibility and deadline unknown.',
          ),
        ),
        Text(word(o.$2)),
        if (plan.find('demo' + i.toString()) == null)
          button(
            t('Mission banao', 'Create mission'),
            () => add(Mission('demo' + i.toString(), today)),
          )
        else
          link(t('Progress dekho', 'View progress'), () => go(3)),
      ]),
  ];
  Future<void> refreshPublishedFeed() async {
    try {
      final options =
          {
                'signal': requestTimeout(12000),
                'credentials': 'omit',
                'cache': 'no-store',
              }.jsify()
              as JSObject;
      final response = await fetchBoard(
        'public-opportunities.json'.toJS,
        options,
      ).toDart;
      if (!response.ok) throw const FormatException();
      final text = (await response.text().toDart).toDart;
      if (text.length > 4 * 1024 * 1024) throw const FormatException();
      final incoming = readPublicFeed(
        jsonDecode(text) as Map,
        DateTime.now().toUtc(),
      );
      if (!mounted) return;
      setState(() {
        mergePublicFeed(feed, failedBoards, incoming);
        publicChecked = incoming.generated;
        publicStatus = 'loaded';
      });
      try {
        writeStore(
          'careeros.boards.v1'.toJS,
          jsonEncode(feed.map((k, v) => MapEntry(k, v.toJson()))).toJS,
        );
      } catch (_) {
        /* Current results remain usable without storage. */
      }
    } catch (_) {
      if (mounted) setState(() => publicStatus = 'unavailable');
    }
  }

  Future<void> refreshBoards() async {
    if (searching) return;
    final now = DateTime.now().toUtc();
    if (lastAttempt != null &&
        now.difference(lastAttempt!) < const Duration(minutes: 1)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'Dobara check karne se pehle ek minute ruk jao.',
              'Wait one minute before checking again.',
            ),
          ),
        ),
      );
      return;
    }
    setState(() {
      searching = true;
      lastAttempt = now;
    });
    final errors = <String>{};
    await Future.wait(
      boards.keys.map((key) async {
        try {
          final json = await fetchBoardData(key, (uri) async {
            final options =
                {
                      'signal': requestTimeout(12000),
                      'credentials': 'omit',
                      'cache': 'no-store',
                      'referrerPolicy': 'no-referrer',
                    }.jsify()
                    as JSObject;
            final response = await fetchBoard(
              uri.toString().toJS,
              options,
            ).toDart;
            if (!response.ok) throw const FormatException('Source unavailable');
            final text = (await response.text().toDart).toDart;
            if (text.length > 4 * 1024 * 1024)
              throw const FormatException('Source too large');
            return jsonDecode(text) as Map;
          });
          final listings = parseBoard(key, json);
          feed[key] = BoardSnapshot(DateTime.now().toUtc(), listings);
        } catch (_) {
          errors.add(key);
        }
      }),
    );
    try {
      writeStore(
        'careeros.boards.v1'.toJS,
        jsonEncode(feed.map((k, v) => MapEntry(k, v.toJson()))).toJS,
      );
    } catch (_) {
      /* In-memory results remain usable. */
    }
    if (mounted)
      setState(() {
        searching = false;
        failedBoards
          ..clear()
          ..addAll(errors);
        limit = 5;
      });
  }

  List<Widget> discoveryCards() {
    final now = DateTime.now().toUtc();
    final matches = <Listing>[
      for (final snapshot in feed.values)
        if (!snapshot.expired(now))
          for (final job in snapshot.listings)
            if (job.source != ukFundingSource &&
                (!pkOnly || job.pakistan) &&
                ('${job.title} ${job.location} ${boards[job.source]}')
                    .toLowerCase()
                    .contains(query.trim().toLowerCase()))
              job,
    ];
    int rank(Listing job) => job.pakistan
        ? 0
        : job.broadLocation
        ? 1
        : 2;
    matches.sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : a.title.compareTo(b.title);
    });
    return [
      panel([
        eyebrow(t('Public discovery sources', 'Public discovery sources')),
        titleText(
          t(
            'Internships, research aur hackathons',
            'Internships, research and hackathons',
          ),
        ),
        Text(boards.values.join('  ·  ')),
        Text(
          t(
            'Paanch employer boards ki technical internships/co-ops, CERN Summer Student programmes aur Hackalendar ke student hackathons check hote hain. UK funding announcements ka alag section neeche hai.',
            'Coverage includes technical internships and co-ops from five employer boards, CERN Summer Student programmes and Hackalendar events tagged for students. UK funding announcements have a separate section below.',
          ),
        ),
        if (hosted)
          Semantics(
            container: true,
            child: Text(
              publicStatus == 'loading'
                  ? t(
                      'Public snapshot load ho raha hai…',
                      'Loading public snapshot…',
                    )
                  : publicStatus == 'unavailable'
                  ? t(
                      'Scheduled snapshot nahi mila. Saved results ya Abhi check karo use karo.',
                      'Scheduled snapshot unavailable. Use saved results or Check now.',
                    )
                  : t(
                          'Public snapshot tayyar hua: ',
                          'Public snapshot generated: ',
                        ) +
                        pkt(publicChecked!) +
                        t(
                          ' PKT. Har source ka check waqt neeche hai.',
                          ' PKT. Each source has its own check time below.',
                        ),
            ),
          ),
        if (hosted)
          Text(
            t(
              'Public refresh roz do baar schedule hai; delay ya miss ho sakta hai. Ye Gmail ya personal data sync nahi hai.',
              'Public refresh is scheduled twice daily and may be delayed or missed. This does not sync Gmail or personal data.',
            ),
          ),
        link(
          t('Sources ki coverage', 'Source coverage'),
          () => setState(() => showCoverage = !showCoverage),
        ),
        if (showCoverage)
          for (final entry in boards.entries)
            sourceCoverage(entry.key, entry.value, now),
        FilledButton.icon(
          onPressed: searching ? null : refreshBoards,
          icon: const Icon(Icons.search),
          label: Text(
            searching
                ? t('Check ho raha hai…', 'Checking…')
                : t('Abhi check karo', 'Check now'),
          ),
        ),
        if (failedBoards.isNotEmpty)
          Text(
            t('In boards ka naya data nahi mil saka: ', 'Could not refresh: ') +
                failedBoards.map((k) => boards[k]).join(', '),
          ),
        if (feed.isNotEmpty) ...[
          TextField(
            onChanged: (v) => setState(() {
              query = v;
              limit = 5;
            }),
            controller: searchInput,
            decoration: InputDecoration(
              labelText: t(
                'Role, company ya jagah',
                'Role, company or location',
              ),
              prefixIcon: const Icon(Icons.manage_search),
            ),
          ),
          FilterChip(
            label: Text(
              t('Sirf Pakistan locations', 'Pakistan locations only'),
            ),
            selected: pkOnly,
            onSelected: (v) => setState(() {
              pkOnly = v;
              limit = 5;
            }),
          ),
          Semantics(
            container: true,
            child: Text(
              t('Matches: ', 'Matches: ') +
                  matches.length.toString() +
                  '   ·   ' +
                  t(
                    'Sab se naya successful board check (PKT): ',
                    'Most recent successful board check (PKT): ',
                  ) +
                  pkt(
                    feed.values
                        .map((s) => s.checked)
                        .reduce((a, b) => a.isAfter(b) ? a : b),
                  ),
            ),
          ),
          if (matches.isEmpty)
            Text(
              t(
                'In boards aur filters se koi current match nahi mila.',
                'No current matches on these boards with these filters.',
              ),
            ),
        ],
      ], accent: true),
      fundingAnnouncements(now),
      for (final job in matches.take(limit)) listingCard(job, now),
      if (matches.length > limit)
        link(
          t('Aur results dekho', 'Show more results'),
          () => setState(() => limit += 5),
        ),
    ];
  }

  Widget fundingAnnouncements(DateTime now) {
    final snapshot = feed[ukFundingSource];
    final cutoff = now.subtract(const Duration(days: 180));
    final stories = <(Listing, DateTime)>[
      if (snapshot != null && !snapshot.expired(now))
        for (final item in snapshot.listings)
          if (DateTime.tryParse(item.sourceUpdatedAt ?? '') case final date?
              when !date.isBefore(cutoff) && !date.isAfter(now))
            (item, date),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return ExpansionTile(
      title: Text(
        t(
          'Pakistan ke liye UK funding announcements',
          'UK funding announcements for Pakistan',
        ),
      ),
      children: [
        panel([
          Text(
            t(
              'GOV.UK ki scholarship aur fellowship khabrein. Applications ab open hain ya nahi, eligibility aur deadline programme ke page par check karo.',
              'GOV.UK publishes scholarship and fellowship news. Check the programme page for current application status, eligibility and deadlines.',
            ),
          ),
          if (snapshot != null && !snapshot.expired(now))
            Text(
              (snapshot.stale(now) || failedBoards.contains(ukFundingSource)
                      ? t('Saved source check: ', 'Cached source check: ')
                      : t('Source check kiya: ', 'Source checked: ')) +
                  pkt(snapshot.checked) +
                  ' PKT',
            ),
          if (stories.isEmpty)
            Text(
              t(
                'Pichlay 180 din ki koi cached announcement nazar nahi aa rahi. Upar Abhi check karo use karo.',
                'No saved announcements from the past 180 days are available. Use Check now above.',
              ),
            ),
          for (final (item, updated) in stories.take(6)) ...[
            const Divider(),
            titleText(item.title),
            Text(
              t('Source ki tareekh: ', 'Source publication or update: ') +
                  pkt(updated) +
                  ' PKT',
            ),
            link(
              t('GOV.UK announcement kholo', 'Open GOV.UK announcement'),
              () => openSource(
                item.url.toJS,
                '_blank'.toJS,
                'noopener,noreferrer'.toJS,
              ),
            ),
          ],
          if (stories.isNotEmpty)
            Text(
              t(
                'Source: GOV.UK, Open Government Licence v3.0',
                'Source: GOV.UK, Open Government Licence v3.0',
              ),
            ),
        ]),
      ],
    );
  }

  Widget sourceCoverage(String key, String name, DateTime now) {
    final snapshot = feed[key];
    final failed = failedBoards.contains(key);
    final status = snapshot == null
        ? (failed
              ? t('Check nahi ho saka', 'Check failed')
              : t('Abhi check nahi hua', 'Not checked yet'))
        : snapshot.expired(now)
        ? t(
            '7 din purana: results chhupaye gaye',
            'At least 7 days old: results hidden',
          )
        : failed || snapshot.stale(now)
        ? t('Cached: dobara check zaroori hai', 'Cached: needs a new check')
        : t('24 ghanton ke andar check hua', 'Checked within 24 hours');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name + ' — ' + status),
            if (snapshot != null) ...[
              Text(
                t('Aakhri successful check: ', 'Last successful check: ') +
                    pkt(snapshot.checked) +
                    ' PKT',
              ),
              Text(
                (key == ukFundingSource
                        ? t(
                            'Us check mein announcements: ',
                            'Announcements found at that check: ',
                          )
                        : t(
                            'Us check mein mauqay: ',
                            'Listings found at that check: ',
                          )) +
                    snapshot.listings.length.toString(),
              ),
              if (failed)
                Text(
                  t(
                    'Naya check fail hua; purana waqt aur results hi dikh rahe hain.',
                    'The latest attempt failed; the earlier timestamp and results are retained.',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  final searchInput = TextEditingController();
  String pkt(DateTime utc) => utc
      .toUtc()
      .add(const Duration(hours: 5))
      .toIso8601String()
      .substring(0, 16)
      .replaceFirst('T', ' ');
  Widget listingCard(Listing job, DateTime now) {
    final board = feed[job.source]!;
    final saved = plan.missions.any(
      (m) => m.id == job.id || (!m.isGrowth && m.url == job.url),
    );
    final old = board.stale(now) || failedBoards.contains(job.source);
    return panel([
      eyebrow(boards[job.source]!),
      titleText(job.title),
      Text(
        job.location.isEmpty
            ? t('Location maloom nahi', 'Location unspecified')
            : job.location,
      ),
      if (job.source == 'cern')
        Text(
          t(
            'Summer research programme hai; eligibility confirm nahi. Asli listing mein completed semesters, enrolment, pehla CERN experience aur travel/funding ki shartein check karo. Baqi CERN jobs is feed mein shamil nahi.',
            'Summer research programme; eligibility unconfirmed. Check completed semesters, enrolment, prior CERN experience and travel/funding conditions in the original listing. Other CERN jobs are outside this feed.',
          ),
        )
      else if (job.source == 'hackathons') ...[
        Text(
          t(
            'Hackalendar ka student tag sirf discovery signal hai, eligibility ka saboot nahi. Organizer ke rules, Pakistan participation, team requirements, fee aur registration deadline khud confirm karo.',
            'Hackalendar’s student tag is only a discovery signal, not proof of eligibility. Confirm organizer rules, participation from Pakistan, team requirements, fees and the registration deadline yourself.',
          ),
        ),
        if (job.startsAt != null)
          Text(
            t(
                  'Event shuru hone ki tareekh (source-reported): ',
                  'Event start (source-reported): ',
                ) +
                job.startsAt!,
          ),
      ] else
        Text(
          job.pakistan
              ? t(
                  'Employer ne Pakistan ki location di hai. Degree aur doosri shartein listing mein check karo.',
                  'The employer lists a Pakistan location. Check degree and other requirements in the listing.',
                )
              : t(
                  'Pakistan se apply karne ki ijazat confirm nahi hai. Location aur work authorization listing mein check karo.',
                  'Eligibility from Pakistan is unconfirmed. Check location and work authorization in the listing.',
                ),
        ),
      Text(
        (job.registrationDeadline == null
                ? t('Deadline: maloom nahi', 'Deadline: unknown')
                : t(
                        'Organizer deadline (source-reported): ',
                        'Organizer deadline (source-reported): ',
                      ) +
                      job.registrationDeadline!) +
            '   ·   ' +
            (old
                ? t('Purana result', 'Cached result')
                : t('Check kiya', 'Checked')) +
            ' ' +
            pkt(board.checked) +
            ' PKT',
      ),
      Wrap(
        spacing: 6,
        children: [
          link(
            t('Asli listing kholo', 'Open original listing'),
            () => openSource(
              job.url.toJS,
              '_blank'.toJS,
              'noopener,noreferrer'.toJS,
            ),
          ),
          if (job.registrationUrl != null)
            link(
              t(
                'Organizer ka registration page',
                'Organizer registration page',
              ),
              () => openSource(
                job.registrationUrl!.toJS,
                '_blank'.toJS,
                'noopener,noreferrer'.toJS,
              ),
            ),
          if (saved)
            link(t('Progress dekho', 'View progress'), () => go(3))
          else if (!old)
            button(
              t('Mission banao', 'Create mission'),
              () => add(Mission(job.id, today, title: job.title, url: job.url)),
            ),
        ],
      ),
    ]);
  }

  List<Widget> growth() => [
    eyebrow('GitHub / LinkedIn'),
    const SizedBox(height: 8),
    heading(tabs[2]),
    const SizedBox(height: 18),
    Text(
      t(
        'Guided steps aur drafts isi device par save hote hain. Ye AI-generated nahi hain; CareerOS koi post ya PR publish nahi karta.',
        'Guided steps and drafts save on this device. These are not AI-generated; CareerOS does not publish posts or PRs.',
      ),
    ),
    if (plan.exam(today))
      Text(
        t(
          'Exam Mode mein Growth Aaj ki list se pause hai. Yahan se khud khol sakte ho.',
          'Exam Mode pauses Growth in Today. You can still open it here.',
        ),
      ),
    for (final entry in growthWorkflows.entries)
      growthCard(entry.key, entry.value),
  ];
  Widget growthCard(String key, GrowthWorkflow workflow) {
    final active = plan.missions
        .where((m) => m.workflowKey == key && m.active)
        .firstOrNull;
    final previous = plan.missions
        .where((m) => m.workflowKey == key)
        .lastOrNull;
    return panel([
      titleText(word(workflow.label)),
      Text(word(workflow.steps.first)),
      if (active != null)
        button(
          t('Draft jaari rakho', 'Continue draft'),
          () => openGrowth(active),
        )
      else
        button(t('Naya draft shuru karo', 'Start new draft'), () {
          var id = 'growth-${DateTime.now().microsecondsSinceEpoch}';
          while (plan.find(id) != null) {
            id += '-new';
          }
          final mission = Mission(id, today, workflow: key);
          change(() {
            plan.missions.add(mission);
            mission.state = 'running';
            focus = mission.id;
          });
        }),
      if (previous != null && previous != active)
        link(
          t('Pichla draft kholo', 'Open previous draft'),
          () => openGrowth(previous),
        ),
    ]);
  }

  void openGrowth(Mission mission) => change(() {
    focus = mission.id;
    if (mission.active) mission.state = 'running';
  });
  Future<void> showStepHelp(Mission mission) async {
    final help = helpFor(mission);
    final sections = [
      (t('Kya', 'What'), help.what),
      (t('Kyun', 'Why'), help.why),
      (t('Kaise', 'How'), help.how),
      (t('Kya seekho', 'Learn'), help.learn),
      (t('Agla qadam', 'Next'), help.next),
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Is step mein madad', 'Help with this step')),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t(
                'Offline rehnumai • Tayyar rules, AI nahi. Notes kahin send nahi hote.',
                'Offline guidance • Written rules, not AI. Your notes are not sent anywhere.',
              ),
            ),
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  container: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.$1,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(word(section.$2)),
                    ],
                  ),
                ),
              ),
            if (!hosted)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  t(
                    'Optional local AI ko sirf kaam ki category, step aur zabaan milti hai.',
                    'Optional local AI receives only the task category, step and language.',
                  ),
                ),
              ),
          ],
        ),
        actions: [
          if (!hosted)
            TextButton(
              onPressed: () => showLocalCoach(mission),
              child: Text(t('Local AI try karo', 'Try local AI')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Wapas', 'Back')),
          ),
        ],
      ),
    );
  }

  Future<void> showLocalCoach(Mission mission) async {
    final suggestion = requestLocalCoach(mission);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('Local AI ki tajweez', 'Local AI suggestion')),
        scrollable: true,
        content: FutureBuilder<String?>(
          future: suggestion,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Text(
                t(
                  'Laptop par model ka intezar ho raha hai…',
                  'Waiting for the model on this laptop…',
                ),
              );
            }
            if (snapshot.hasError) {
              return Text(
                t(
                  'Local model se jawab nahi mila. Step ki rehnumai abhi available hai.',
                  'The local model did not return a suggestion. The step guide is still available.',
                ),
              );
            }
            if (snapshot.data case final text?) {
              return Text(
                t(
                      'Tajweez ko asli source se check kar lo.',
                      'Check this suggestion against the original source.',
                    ) +
                    '\n\n' +
                    text,
              );
            }
            return Text(
              t(
                'Local AI band hai. Laptop setup README mein hai.',
                'Local AI is off. See the README for laptop setup.',
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(t('Step par wapas', 'Back to step guide')),
          ),
        ],
      ),
    );
  }

  Future<String?> requestLocalCoach(Mission mission) async {
    final category = mission.campus.isNotEmpty
        ? 'notice'
        : switch (mission.id) {
            'demo0' => 'cv',
            'demo1' => 'research',
            _ =>
              growthWorkflows.containsKey(mission.workflowKey)
                  ? mission.workflowKey
                  : 'listing',
          };
    final options =
        {
              'method': 'POST',
              'credentials': 'omit',
              'redirect': 'error',
              'signal': requestTimeout(28000),
              'headers': {
                'Content-Type': 'application/json',
                'X-CareerOS-Local-Coach': '1',
              },
              'body': jsonEncode({
                'category': category,
                'step': mission.step,
                'language': plan.english ? 'en' : 'ur-Latn',
              }),
            }.jsify()
            as JSObject;
    final response = await fetchBoard('/api/local-coach'.toJS, options).toDart;
    final body = (await response.text().toDart).toDart;
    if (body.length > 4096) throw const FormatException();
    final data = jsonDecode(body);
    if (data is! Map) throw const FormatException();
    if (!response.ok && data['error'] == 'disabled') return null;
    final text = data['suggestion'];
    if (!response.ok || text is! String || text.trim().isEmpty) {
      throw const FormatException();
    }
    return text;
  }

  List<Widget> guide(Mission m) => [
    Align(
      alignment: Alignment.centerLeft,
      child: link(t('Wapas', 'Back'), () => go(0)),
    ),
    eyebrow((m.demo ? 'DEMO   /   ' : '') + t('Focus mode', 'Focus mode')),
    heading(word(m.label)),
    if (m.campus.isNotEmpty) universitySource(m),
    if (m.suggestedDeadline.isNotEmpty && m.deadline != m.suggestedDeadline)
      panel([
        Text(
          t(
            'Email se mumkin deadline mili hai. Asli email dekh kar tasdeeq karo.',
            'A possible deadline was found in the email. Confirm it against the original message.',
          ),
        ),
        Text(m.suggestedDeadline),
        Text(m.deadlineEvidence),
        button(
          t('Tareekh confirm karo', 'Confirm date'),
          () => change(() => m.deadline = m.suggestedDeadline),
        ),
      ]),
    const SizedBox(height: 18),
    panel([
      eyebrow(t('Step', 'Step') + ' ${m.step + 1} / ${m.steps.length}'),
      LinearProgressIndicator(value: m.step / m.steps.length),
      titleText(word(m.steps[m.step])),
      link(
        t('Is step mein madad', 'Help with this step'),
        () => showStepHelp(m),
      ),
      if (m.isGrowth && validHttpsLink(m.url))
        growthResultLink(m)
      else if (!m.isGrowth && m.url.isNotEmpty)
        link(
          m.campus.isEmpty
              ? t('Asli listing kholo', 'Open original listing')
              : t('Asli email kholo', 'Open original email'),
          () =>
              openSource(m.url.toJS, '_blank'.toJS, 'noopener,noreferrer'.toJS),
        ),
      TextFormField(
        key: ValueKey((m.id, draftRevision)),
        initialValue: m.note,
        maxLines: m.isGrowth ? 8 : 3,
        maxLength: m.isGrowth ? 100000 : null,
        decoration: InputDecoration(
          labelText: m.isGrowth
              ? t('Mera local draft', 'My local draft')
              : t('Mere notes', 'My notes'),
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) => change(() => m.note = v),
      ),
      if (m.isGrowth && m.note.isEmpty)
        link(
          t('Draft ka khaka dalo', 'Insert draft outline'),
          () => change(() {
            m.note = word(growthWorkflows[m.workflowKey]!.template);
            draftRevision++;
          }),
        ),
      if (m.isGrowth && m.note.isNotEmpty)
        link(t('Draft copy karo', 'Copy draft'), () async {
          try {
            await Clipboard.setData(ClipboardData(text: m.note));
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  t(
                    'Draft copy ho gaya. Publish se pehle review karo.',
                    'Draft copied. Review it before publishing.',
                  ),
                ),
              ),
            );
          } catch (_) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  t(
                    'Copy nahi hua. Draft ka text select karke copy karo.',
                    'Copy unavailable. Select the draft text and copy it manually.',
                  ),
                ),
              ),
            );
          }
        }),
      Wrap(
        spacing: 8,
        children: [
          button(
            m.isGrowth && m.state == 'done'
                ? t('Draft band karo', 'Close draft')
                : m.step == m.steps.length - 1
                ? t('Complete mark karo', 'Mark complete')
                : t('Step ho gaya', 'Finish step'),
            () => change(() {
              if (m.isGrowth && m.state == 'done') {
                focus = null;
                tab = 3;
              } else if (m.step < m.steps.length - 1) {
                m.step++;
              } else {
                m.markComplete(today);
                focus = null;
                tab = 3;
              }
            }),
          ),
          if (m.state != 'done')
            link(
              t('Pause karo', 'Pause'),
              () => change(() {
                m.state = 'planned';
                focus = null;
              }),
            ),
        ],
      ),
    ], accent: true),
  ];
  Iterable<Mission> get progressMissions => progressStage.isEmpty
      ? plan.missions.reversed
      : plan.missions.reversed.where(
          (m) => m.canTrackApplication && m.applicationStage == progressStage,
        );

  List<Widget> progress() => [
    eyebrow(t('Mera record', 'My record')),
    const SizedBox(height: 8),
    heading('Progress'),
    const SizedBox(height: 18),
    weeklyReview(),
    weeklyReflection(),
    panel([
      eyebrow(t('Mukammal missions', 'Completed missions')),
      heading(
        '${plan.missions.where((m) => m.state == 'done' && !m.demo).length}',
      ),
      Text(
        t(
          'Demo missions alag record hote hain.',
          'Practice missions are recorded separately.',
        ),
      ),
    ], accent: true),
    if (plan.missions.any((m) => m.tracked))
      panel([
        eyebrow(t('Applications ka record', 'Application records')),
        Text(
          t(
            'Ye tumhara apna update hai. Mission complete karne se application submit nahi hoti.',
            'These are your own updates. Completing a mission does not submit an application.',
          ),
        ),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            for (final stage in applicationStages.entries)
              if (plan.missions.any((m) => m.applicationStage == stage.key))
                Text(
                  '${word(stage.value)}: ${plan.missions.where((m) => m.applicationStage == stage.key).length}',
                ),
          ],
        ),
        DropdownButtonFormField<String>(
          initialValue: progressStage,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: t(
              'Application stage se filter karo',
              'Filter by application stage',
            ),
          ),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(t('Saare missions', 'All missions')),
            ),
            for (final stage in applicationStages.entries)
              DropdownMenuItem(
                value: stage.key,
                child: Text(word(stage.value)),
              ),
          ],
          onChanged: (stage) => setState(() => progressStage = stage ?? ''),
        ),
      ]),
    if (plan.missions.isEmpty)
      Text(
        t(
          'Pehla mission banane par yahan nazar aayega.',
          'Your first mission will appear here.',
        ),
      )
    else if (progressMissions.isEmpty)
      Text(
        t(
          'Is stage mein koi application nahi hai.',
          'No applications in this stage.',
        ),
      ),
    for (final m in progressMissions)
      panel([
        eyebrow((m.demo ? 'DEMO   /   ' : '') + stateName(m)),
        titleText(word(m.label)),
        if (m.campus.isNotEmpty) universitySource(m),
        if (m.canTrackApplication && validDay(m.deadline))
          applicationDeadlineText(m),
        Text(t('Plan ki tareekh: ', 'Planned for: ') + m.day + ' PKT'),
        if (m.state == 'done')
          Text(
            m.completedOn.isEmpty
                ? t(
                    'Completion ki tareekh record nahi hui.',
                    'Completion date was not recorded.',
                  )
                : t('Complete mark kiya: ', 'Marked complete: ') +
                      m.completedOn +
                      ' PKT',
          ),
        if (m.reflection.isNotEmpty)
          SelectableText(
            t('Meri seekh / agla qadam: ', 'My reflection / next step: ') +
                m.reflection,
          ),
        if (m.note.isNotEmpty) SelectableText(m.note),
        if (m.tracked) ...[
          Text(
            t('Application: ', 'Application: ') +
                word(applicationStages[m.applicationStage]!),
          ),
          if (m.eligibility.isNotEmpty) applicationEligibilityText(m),
          if (m.applicationUpdated.isNotEmpty)
            Text(
              t('Record update: ', 'Record updated: ') +
                  '${m.applicationUpdated} PKT',
            ),
          if (m.appliedOn.isNotEmpty)
            Text(
              t('Pehli baar Applied mark kiya: ', 'First marked Applied: ') +
                  '${m.appliedOn} PKT',
            ),
          if (m.followUp.isNotEmpty) Text('Follow-up: ${m.followUp} PKT'),
          if (m.applicationNote.isNotEmpty) Text(m.applicationNote),
        ],
        Wrap(
          children: [
            if (m.state == 'done')
              link(
                t('Seekh likho', 'Add reflection'),
                () => reflectionEditor(m),
              ),
            if (m.isGrowth) ...[
              link(t('Draft kholo', 'Open draft'), () => openGrowth(m)),
              if (m.state == 'done') ...[
                if (validHttpsLink(m.url)) growthResultLink(m),
                link(
                  m.url.isEmpty
                      ? t('Result ka link add karo', 'Add result link')
                      : t('Result ka link badlo', 'Edit result link'),
                  () => growthResultEditor(m),
                ),
              ],
            ],
            if (m.canTrackApplication) ...[
              link(
                m.tracked
                    ? t('Application badlo', 'Update application')
                    : t('Application track karo', 'Track application'),
                () => applicationEditor(m),
              ),
              link(
                t('Apply ki tareekh badlo', 'Edit application deadline'),
                () => listingDeadlineEditor(m),
              ),
            ],
            if (m.campus.isNotEmpty)
              link(t('Notice badlo', 'Edit notice'), () => universityNotice(m))
            else
              link(t('Naam badlo', 'Rename'), () => edit(m)),
            for (final kind in CalendarKind.values)
              if (kind.dateFor(m) != null) calendarLink(m, kind),
            if (m.active)
              link(
                t('Plan ki tareekh badlo', 'Change planned date'),
                () => editMissionDay(m),
              ),
            if (m.state != 'done' &&
                (m.state == 'skipped' || m.day.compareTo(today) > 0))
              link(
                t('Aaj ke liye rakho', 'Plan for today'),
                () => change(() {
                  m.day = today;
                  m.state = 'planned';
                  progressStage = '';
                  tab = 0;
                }),
              ),
          ],
        ),
      ]),
  ];

  Widget growthResultLink(Mission mission) => link(
    t('Result ka link kholo', 'Open result link'),
    () =>
        openSource(mission.url.toJS, '_blank'.toJS, 'noopener,noreferrer'.toJS),
  );

  Future<void> growthResultEditor(Mission mission) async {
    final original = mission.url;
    final form = GlobalKey<FormState>();
    var draft = original;
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          t('Apna record kiya hua result link', 'Result link (self-reported)'),
        ),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text(
                t(
                  'Jis kaam ka record rakhna hai us ka link dalo, jaise apni PR ya post ka link.',
                  'Add a link to the work you want to record, such as a pull request or post.',
                ),
              ),
              TextFormField(
                initialValue: original,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: t('Result ka HTTPS link', 'HTTPS result URL'),
                  errorMaxLines: 2,
                ),
                onChanged: (value) => draft = value.trim(),
                validator: (value) {
                  final entered = (value ?? '').trim();
                  if (entered.isEmpty ||
                      (entered.length <= 8192 && validHttpsLink(entered))) {
                    return null;
                  }
                  return t(
                    'Sahi HTTPS link likho. Link mein login details mat dalo.',
                    'Enter a valid HTTPS link without login details.',
                  );
                },
              ),
              if (original.isNotEmpty)
                Text(
                  t(
                    'Link hatane ke liye field khaali karke save karo.',
                    'To remove the link, clear the field and save.',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx)),
          button(t('Link save karo', 'Save link'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, draft);
          }),
        ],
      ),
    );
    if (url == null || !mounted || url == original) return;
    if (identical(plan.find(mission.id), mission) &&
        mission.isGrowth &&
        mission.state == 'done' &&
        mission.url == original) {
      await change(() => mission.url = url);
    }
  }

  Future<void> editMissionDay(Mission mission) async {
    final original = mission.day;
    final date = await choosePlanDate(
      original,
      dialogTitle: ('Mission ki tareekh', 'Mission planned date'),
      fieldLabel: ('Plan ki tareekh', 'Planned date'),
    );
    if (date == null || !mounted || date == original) return;
    if (identical(plan.find(mission.id), mission) &&
        mission.active &&
        mission.day == original) {
      await change(() => mission.day = date);
    }
  }

  Widget applicationDeadlineText(Mission mission) => Text(
    t('Apply karne ki aakhri tareekh: ', 'Application deadline: ') +
        mission.deadline +
        ' PKT',
  );

  Widget applicationEligibilityText(Mission mission) => Text(
    t('Apni eligibility ka record: ', 'Your eligibility check: ') +
        word(applicationEligibilityOptions[mission.eligibility]!),
  );

  bool listingRecordIsCurrent(Mission mission) =>
      identical(plan.find(mission.id), mission) && mission.canTrackApplication;

  Future<void> listingDeadlineEditor(Mission mission) async {
    final form = GlobalKey<FormState>();
    final original = mission.deadline;
    final originalUrl = mission.url;
    final source = Uri.tryParse(originalUrl);
    var value = original;
    final date = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(t('Apply karne ki aakhri tareekh', 'Application deadline')),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                t(
                  'Asli listing se deadline check karo. Pakistan ki tareekh likho. Deadline hatane ke liye field khaali rakho.',
                  'Check the deadline in the original listing. Enter the Pakistan calendar date. Leave the field blank to clear it.',
                ),
              ),
              if (source != null &&
                  source.scheme == 'https' &&
                  source.host.isNotEmpty &&
                  source.userInfo.isEmpty)
                link(
                  t('Asli listing kholo', 'Open original listing'),
                  () => openSource(
                    originalUrl.toJS,
                    '_blank'.toJS,
                    'noopener,noreferrer'.toJS,
                  ),
                ),
              TextFormField(
                initialValue: value,
                decoration: InputDecoration(
                  labelText: t(
                    'Deadline ki tareekh (optional)',
                    'Deadline date (optional)',
                  ),
                  helperText: 'YYYY-MM-DD · PKT',
                ),
                onChanged: (text) => value = text.trim(),
                validator: (text) =>
                    validDay((text ?? '').trim(), optional: true)
                    ? null
                    : t(
                        'Sahi tareekh YYYY-MM-DD mein likho.',
                        'Enter a valid date as YYYY-MM-DD.',
                      ),
              ),
            ],
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx)),
          button(t('Deadline save karo', 'Save deadline'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, value);
          }),
        ],
      ),
    );
    if (date == null || !mounted || date == original) return;
    final current =
        mission.deadline == original &&
        mission.url == originalUrl &&
        listingRecordIsCurrent(mission);
    final applied = current && await change(() => mission.deadline = date);
    if (!applied && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'Deadline save nahi hui. App dobara kholo aur phir try karo.',
              'Could not save the deadline. Reopen the app and try again.',
            ),
          ),
        ),
      );
    }
  }

  Widget deadlineReminderPanel(
    List<({Mission mission, CalendarKind kind, String date})> items,
  ) {
    final dueToday = items.where((item) => item.date == today).length;
    final upcoming = items
        .where((item) => item.date.compareTo(today) > 0)
        .length;
    final past = items.length - dueToday - upcoming;
    String timing(String date) => date == today
        ? t('Aaj due hai', 'Due today')
        : date.compareTo(today) > 0
        ? t('Kal due hai', 'Due tomorrow')
        : t('Tareekh guzar gayi', 'Date passed');
    final limit = plan.exam(today) ? 1 : 3;
    return ExpansionTile(
      title: Text(t('Deadlines ki yaad-dihani', 'Deadline reminders')),
      subtitle: Text(
        [
          if (dueToday > 0) t('$dueToday aaj due', '$dueToday due today'),
          if (upcoming > 0) t('$upcoming kal due', '$upcoming due tomorrow'),
          if (past > 0) t('$past tareekhein guzar gayin', '$past dates passed'),
        ].join(' · '),
      ),
      children: [
        panel([
          for (final (index, item) in items.take(limit).indexed) ...[
            if (index > 0) const Divider(),
            titleText(word(item.mission.label)),
            Text(
              timing(item.date) +
                  ' · ${item.date} PKT · ' +
                  (item.kind == CalendarKind.deadline
                      ? 'FAST'
                      : t('Application', 'Application')),
            ),
            calendarLink(item.mission, item.kind),
          ],
          if (items.length > limit)
            link(t('Saara record dekho', 'View all records'), () => go(3)),
        ]),
      ],
    );
  }

  Widget calendarLink(Mission mission, CalendarKind kind) => link(
    kind == CalendarKind.applicationDeadline
        ? t('Deadline calendar file', 'Deadline calendar file')
        : t('Calendar file', 'Calendar file'),
    () => calendarDialog(mission, kind),
  );

  Future<void> calendarDialog(Mission mission, CalendarKind kind) async {
    final date = kind.dateFor(mission);
    if (date == null) return;
    final english = plan.english;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(word(kind.summary)),
        content: Text(
          t(
            '$date · Poore din ka event\n\nFile download karke calendar mein import karo. Alert apne calendar mein lagao. CareerOS mein date badle to calendar ka event bhi khud badlo.',
            '$date · All-day event\n\nDownload the file and import it into your calendar. Set any alert there. If the date changes in CareerOS, update the calendar event yourself.',
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx)),
          button(t('.ics download karo', 'Download .ics'), () {
            try {
              downloadCalendar(
                kind.eventFile(date, DateTime.now(), english: english).toJS,
              );
              Navigator.pop(ctx);
            } catch (_) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    t(
                      'Calendar file nahi bani.',
                      'Could not create the calendar file.',
                    ),
                  ),
                ),
              );
            }
          }),
        ],
      ),
    );
  }

  Widget weeklyReview() {
    final recent = plan.recentCompletions(today);
    final applications = plan.recentApplicationCount(today);
    final unknown = plan.missions
        .where((m) => !m.demo && m.state == 'done' && m.completedOn.isEmpty)
        .length;
    return panel([
      eyebrow(t('Pichlay 7 din · PKT', 'Last 7 days · PKT')),
      titleText(
        recent.length.toString() +
            t(' missions complete mark kiye', ' missions marked complete'),
      ),
      Text(
        t(
          'Pehli baar Applied mark ki gayi applications ($applications)',
          'Applications first marked Applied ($applications)',
        ),
      ),
      Text(
        t(
          'Ye tumhara apna record hai; application submission ya result ka saboot nahi.',
          'This is your own record, not proof of an application submission or outcome.',
        ),
      ),
      if (unknown > 0)
        Text(
          unknown.toString() +
              t(
                ' purane completed missions ki tareekh nahi hai; woh is count mein shamil nahi.',
                ' older completed missions have no recorded date and are excluded from this count.',
              ),
        ),
      if (recent.isEmpty)
        Text(
          t(
            'Ek chhota pending qadam chuno. Exam Mode mein workload kam rakhna theek hai.',
            'Choose one small pending step. It is fine to keep the workload lighter in Exam Mode.',
          ),
        ),
      Text(
        plan.followUps(today).length.toString() +
            t(' follow-ups due hain.', ' follow-ups are due.'),
      ),
      link(t('Aaj ka plan kholo', 'Open today'), () => go(0)),
    ]);
  }

  Widget weeklyReflection() {
    final week = reviewWeekStart(today);
    final note = plan.weeklyReflections[week];
    final history =
        plan.weeklyReflections.keys.where((day) => day != week).toList()
          ..sort((a, b) => b.compareTo(a));
    return panel([
      titleText(t('Hafte ki reflection', 'Weekly reflection')),
      Text(weekRange(week)),
      if (note != null) SelectableText(note),
      link(
        note == null
            ? t('Reflection likho', 'Add reflection')
            : t('Reflection badlo', 'Edit reflection'),
        () => weeklyReflectionEditor(week),
      ),
      if (history.isNotEmpty)
        ExpansionTile(
          title: Text(t('Pichlay haftay', 'Past weeks')),
          children: [
            for (final day in history)
              ListTile(
                title: Text(t('$day ka hafta', 'Week of $day')),
                onTap: () => weeklyReflectionEditor(day),
              ),
          ],
        ),
    ]);
  }

  String weekRange(String monday) {
    final sunday = dayAt(
      DateTime.parse('${monday}T00:00:00Z').add(const Duration(days: 6)),
    );
    return '$monday – $sunday PKT';
  }

  Future<void> weeklyReflectionEditor(String week) async {
    final editingPlan = plan;
    final original = editingPlan.weeklyReflections[week];
    final form = GlobalKey<FormState>();
    var draft = original ?? '';
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(t('Hafte ki reflection', 'Weekly reflection')),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text(weekRange(week)),
              Text(
                t(
                  'Kya acha raha? Kahan atkay? Agle hafte kya badlogay?',
                  'What worked? What blocked you? What will you change next week?',
                ),
              ),
              TextFormField(
                initialValue: draft,
                maxLines: 5,
                maxLength: maxWeeklyReflectionLength,
                decoration: const InputDecoration(labelText: 'Reflection'),
                onChanged: (value) => draft = value,
                validator: (value) =>
                    (value ?? '').length > maxWeeklyReflectionLength
                    ? t('Note chhota karo.', 'Shorten this note.')
                    : null,
              ),
              if (original != null)
                Text(
                  t(
                    'Is haftay ki reflection hatane ke liye field khaali karke save karo.',
                    'To remove this week’s reflection, clear the field and save.',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx)),
          button(t('Reflection save karo', 'Save reflection'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, draft);
          }),
        ],
      ),
    );
    if (entered == null || !mounted || !identical(plan, editingPlan)) return;
    final value = entered.trim().isEmpty ? null : entered;
    if (value == original || plan.weeklyReflections[week] != original) return;
    await change(() {
      if (value == null) {
        plan.weeklyReflections.remove(week);
      } else {
        plan.weeklyReflections[week] = value;
      }
    });
  }

  Future<void> reflectionEditor(Mission mission) async {
    final form = GlobalKey<FormState>();
    var value = mission.reflection;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(t('Meri seekh', 'My reflection')),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: value,
            maxLines: 5,
            maxLength: 8192,
            decoration: InputDecoration(
              labelText: t(
                'Kya hua, kya seekha, agla chhota qadam? (optional)',
                'What happened, what did you learn, what is the next small step? (optional)',
              ),
            ),
            onChanged: (v) => value = v,
            validator: (v) => (v ?? '').length > 8192
                ? t('Note chhota karo.', 'Shorten this note.')
                : null,
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx, false)),
          button(t('Save karo', 'Save reflection'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, true);
          }),
        ],
      ),
    );
    if (ok == true && mounted && value.length <= 8192)
      change(() => mission.reflection = value);
  }

  Future<void> applicationEditor(Mission mission) async {
    final form = GlobalKey<FormState>();
    final original = jsonEncode(mission.toJson());
    final source = Uri.tryParse(mission.url);
    var eligibility = mission.eligibility;
    var stage = mission.applicationStage.isEmpty
        ? 'saved'
        : mission.applicationStage;
    var followUp = mission.followUp, note = mission.applicationNote;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text(t('Application ka record', 'Application record')),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(word(mission.label)),
                const SizedBox(height: 12),
                Text(
                  t(
                    'Sirf record save hoga. Koi application ya message send nahi hoga.',
                    'This saves your record only. It does not submit an application or send a message.',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: stage,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: t('Application ka stage', 'Application stage'),
                  ),
                  items: applicationStages.entries
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.key,
                          child: Text(word(s.value)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => update(() => stage = v!),
                ),
                const SizedBox(height: 12),
                Text(
                  t(
                    'Apni eligibility record karne se pehle asli listing check karo.',
                    'Check the original listing before recording your eligibility.',
                  ),
                ),
                if (source != null &&
                    source.scheme == 'https' &&
                    source.host.isNotEmpty &&
                    source.userInfo.isEmpty)
                  link(
                    t('Asli listing kholo', 'Open original listing'),
                    () => openSource(
                      source.toString().toJS,
                      '_blank'.toJS,
                      'noopener,noreferrer'.toJS,
                    ),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: eligibility,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: t(
                      'Apni eligibility ka record',
                      'Your eligibility check',
                    ),
                  ),
                  items: applicationEligibilityOptions.entries
                      .map(
                        (option) => DropdownMenuItem(
                          value: option.key,
                          child: Text(word(option.value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => eligibility = value!,
                ),
                TextFormField(
                  initialValue: followUp,
                  enabled: stage != 'closed',
                  decoration: InputDecoration(
                    labelText: t(
                      'Follow-up ki tareekh (optional)',
                      'Follow-up date (optional)',
                    ),
                    helperText: 'YYYY-MM-DD · PKT',
                  ),
                  onChanged: (v) => followUp = v.trim(),
                  validator: (v) =>
                      stage == 'closed' ||
                          validDay((v ?? '').trim(), optional: true)
                      ? null
                      : t(
                          'Sahi tareekh YYYY-MM-DD mein likho.',
                          'Enter a valid date as YYYY-MM-DD.',
                        ),
                ),
                if (stage == 'closed')
                  Text(
                    t(
                      'Closed karne se follow-up reminder hat jayega.',
                      'Closing clears the follow-up reminder.',
                    ),
                  ),
                TextFormField(
                  initialValue: note,
                  maxLines: 3,
                  maxLength: 8192,
                  decoration: InputDecoration(
                    labelText: t('Application ke notes', 'Application notes'),
                  ),
                  onChanged: (v) => note = v,
                  validator: (v) => (v ?? '').length > 8192
                      ? t('Note chhota karo.', 'Shorten this note.')
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx, false)),
            button(t('Record save karo', 'Save record'), () {
              if (form.currentState!.validate()) Navigator.pop(ctx, true);
            }),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final current =
        jsonEncode(mission.toJson()) == original &&
        listingRecordIsCurrent(mission);
    final applied =
        current &&
        await change(
          () => mission.recordApplication(
            stage,
            dayAt(DateTime.now()),
            followUp,
            note,
            eligibility: eligibility,
          ),
        );
    if (!applied && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'Application record save nahi hua. App dobara kholo aur phir try karo.',
              'Could not save the application record. Reopen the app and try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> refreshGmail() async {
    if (hosted) return;
    if (gmailLoading) return;
    gmailLoading = true;
    try {
      final options =
          {
                'headers': {'X-CareerOS': '1'},
                'cache': 'no-store',
                'signal': requestTimeout(10000),
              }.jsify()
              as JSObject;
      final response = await fetchBoard('/api/gmail'.toJS, options).toDart;
      if (!response.ok) throw const FormatException();
      final data =
          jsonDecode((await response.text().toDart).toDart)
              as Map<String, dynamic>;
      if (mounted)
        setState(() {
          gmail = data;
          gmailOffline = false;
        });
    } catch (_) {
      if (mounted) setState(() => gmailOffline = true);
    } finally {
      gmailLoading = false;
    }
  }

  String gmailState(String value) => switch (value) {
    'connected' => t('Connected', 'Connected'),
    'reconnect_required' => t(
      'Dobara Google sign-in karo',
      'Google sign-in needed',
    ),
    'sync_failed' => t('Aakhri scan fail hua', 'Last scan failed'),
    'partial' => t(
      'Purani emails ka scan jaari hai',
      'Catching up on older emails',
    ),
    _ => t('Connect karna baqi hai', 'Not connected'),
  };
  void openGmailSetup() => openSource(
    ('http://127.0.0.1:4173/gmail/setup?lang=' + (plan.english ? 'en' : 'ur'))
        .toJS,
    '_blank'.toJS,
    'noopener,noreferrer'.toJS,
  );
  List<Widget> gmailSettings() => [
    if (hosted)
      panel([
        eyebrow('FAST Gmail'),
        Text(
          t(
            'Automatic Gmail filhaal Windows CareerOS par chalta hai. Is phone/web version mein inbox sync nahi hai. Laptop ke missions bhi yahan khud nahi aate.',
            'Automatic Gmail currently runs in Windows CareerOS. This phone/web version has no inbox sync, and laptop missions do not transfer automatically.',
          ),
        ),
      ])
    else
      panel([
        eyebrow('FAST Gmail'),
        Text(
          t(
            'Independent email sync har 15 minute. Laptop aur CareerOS service chalni chahiye.',
            'Independent email sync every 15 minutes. Keep this laptop and the CareerOS service running.',
          ),
        ),
        if (gmailOffline)
          Text(
            t(
              'Local Gmail service se rabta nahi ho saka. CareerOS launcher dobara kholo.',
              'Cannot reach the local Gmail service. Restart the CareerOS launcher.',
            ),
          ),
        if (gmail?['storageError'] == true)
          Text(
            t(
              'Encrypted storage nahi khul saka. Sync ruka hua hai.',
              'Encrypted storage is unavailable. Sync is paused.',
            ),
          ),
        if (gmail?['scanning'] == true)
          Text(t('Email check ho rahi hai…', 'Checking email…')),
        for (final account in (gmail?['accounts'] as List? ?? []))
          Text(
            'FAST ${account['campus']} · ${gmailState(account['status'])}' +
                (account['email'] == '' ? '' : '\n${account['email']}') +
                (account['lastSuccess'] == ''
                    ? ''
                    : '\n' +
                          t('Aakhri check ', 'Last checked ') +
                          pkt(DateTime.parse(account['lastSuccess'])) +
                          ' PKT'),
          ),
        button(t('Gmail setup kholo', 'Open Gmail setup'), openGmailSetup),
      ]),
  ];
  List<Widget> gmailCards() {
    if (hosted) return [];
    if (gmail == null || gmail?['ready'] != true)
      return [
        panel([
          eyebrow('FAST Gmail'),
          Text(
            t(
              'Google connect karne ke baad university updates yahan khud aayengi.',
              'University updates will appear here automatically after you connect Google.',
            ),
          ),
          link(t('Gmail connect karo', 'Connect Gmail'), openGmailSetup),
        ]),
      ];
    final source = (gmail?['notices'] as List? ?? []);
    final fingerprints = <String>{}, threads = <String>{};
    final notices = <Map>[];
    for (final item in source.whereType<Map>()) {
      final thread = '${item['campus']}/${item['threadId']}';
      if (threads.contains(thread) ||
          fingerprints.contains(item['fingerprint']))
        continue;
      threads.add(thread);
      fingerprints.add(item['fingerprint']);
      notices.add(item);
    }
    return [
      ExpansionTile(
        initiallyExpanded: notices.isNotEmpty,
        title: Text(t('FAST ki automatic updates', 'Automatic FAST updates')),
        subtitle: Text(
          gmailOffline
              ? t(
                  'Service offline · purana data',
                  'Service offline · cached data',
                )
              : t(
                  '${notices.length} notices · har 15 min sync',
                  '${notices.length} notices · sync every 15 min',
                ),
        ),
        children: [
          if (notices.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                t(
                  'Settings mein campus connection aur last scan dekho.',
                  'Check the campus connection and last scan in Settings.',
                ),
              ),
            ),
          for (final notice in notices.take(20))
            panel([
              eyebrow('FAST ${notice['campus']}'),
              titleText(notice['subject']),
              Text(notice['excerpt']),
              Text(pkt(DateTime.parse(notice['received'])) + ' PKT'),
              if (notice['deadline'] != '')
                Text(
                  t(
                        'Mumkin deadline (verify karo) ',
                        'Possible deadline (verify) ',
                      ) +
                      notice['deadline'],
                ),
              Wrap(
                children: [
                  link(
                    t('Asli email kholo', 'Open original email'),
                    () => openSource(
                      (notice['url'] as String).toJS,
                      '_blank'.toJS,
                      'noopener,noreferrer'.toJS,
                    ),
                  ),
                  if (plan.noticeMission(notice['id'], notice['fingerprint']) ==
                      null)
                    button(t('Mere saath karo', 'Do it with me'), () {
                      final m = Mission(
                        notice['id'],
                        today,
                        title: notice['subject'],
                        subject: notice['subject'],
                        campus: notice['campus'],
                        url: notice['url'],
                        suggestedDeadline: notice['deadline'],
                        deadlineEvidence: notice['deadlineEvidence'],
                        noticeFingerprint: notice['fingerprint'],
                        note: notice['excerpt'],
                      );
                      add(m, start: true);
                    })
                  else
                    link(t('Progress dekho', 'View progress'), () => go(3)),
                ],
              ),
            ]),
        ],
      ),
    ];
  }

  Widget universitySource(Mission m) => Text(
    'FAST ${m.campus}   ·   ${m.subject}\n' +
        (m.deadline.isEmpty
            ? t('Deadline confirm nahi hai', 'Deadline not confirmed')
            : 'Deadline: ${m.deadline} (PKT)'),
  );

  Future<void> universityNotice([Mission? previous]) async {
    final form = GlobalKey<FormState>();
    var campus = previous?.campus ?? 'Karachi',
        subject = previous?.subject ?? '',
        action = previous?.title ?? '',
        due = previous?.deadline ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: Text(t('FAST ka notice', 'FAST notice')),
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t('Kaunsi campus email?', 'Which campus inbox?')),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'Karachi', label: Text('Karachi')),
                    ButtonSegment(value: 'Lahore', label: Text('Lahore')),
                  ],
                  selected: {campus},
                  onSelectionChanged: (v) => update(() => campus = v.first),
                ),
                TextFormField(
                  initialValue: subject,
                  decoration: InputDecoration(
                    labelText: t('Email ka subject', 'Email subject'),
                  ),
                  onChanged: (v) => subject = v.trim(),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? t('Subject likho', 'Enter the subject')
                      : null,
                ),
                TextFormField(
                  initialValue: action,
                  decoration: InputDecoration(
                    labelText: t('Kya karna hai?', 'Required action'),
                  ),
                  onChanged: (v) => action = v.trim(),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? t('Kaam likho', 'Enter the action')
                      : null,
                ),
                TextFormField(
                  initialValue: due,
                  decoration: InputDecoration(
                    labelText: t(
                      'Deadline (agar di hai)',
                      'Deadline (optional)',
                    ),
                    helperText: 'YYYY-MM-DD · PKT',
                  ),
                  onChanged: (v) => due = v.trim(),
                  validator: (v) {
                    final value = (v ?? '').trim();
                    if (value.isEmpty) return null;
                    final date = DateTime.tryParse('${value}T00:00:00Z');
                    if (date == null ||
                        date.toIso8601String().split('T').first != value)
                      return t(
                        'Sahi tareekh YYYY-MM-DD mein likho',
                        'Enter a valid date as YYYY-MM-DD',
                      );
                    return null;
                  },
                ),
              ],
            ),
          ),
          actions: [
            link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx, false)),
            button(t('Save karo', 'Save'), () {
              if (form.currentState!.validate()) Navigator.pop(ctx, true);
            }),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final duplicate = plan.missions.any(
      (m) =>
          m != previous &&
          m.campus == campus &&
          m.subject.toLowerCase() == subject.toLowerCase() &&
          m.title.toLowerCase() == action.toLowerCase() &&
          m.deadline == due,
    );
    if (duplicate) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'Ye notice pehle se Progress mein hai.',
              'This notice is already in Progress.',
            ),
          ),
        ),
      );
      return;
    }
    if (previous != null) {
      change(() {
        previous.campus = campus;
        previous.subject = subject;
        previous.title = action;
        previous.deadline = due;
      });
      return;
    }
    add(
      Mission(
        'fast-${DateTime.now().microsecondsSinceEpoch}',
        today,
        title: action,
        campus: campus,
        subject: subject,
        deadline: due,
      ),
    );
  }

  Future<String?> backupPassword(bool exporting) async {
    final form = GlobalKey<FormState>();
    var password = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          exporting
              ? t('Backup ka password', 'Backup password')
              : t('Backup kholo', 'Unlock backup'),
        ),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                t(
                  'Kam az kam 12 characters. Password bhoolne par backup recover nahi ho sakta.',
                  'Use at least 12 characters. A forgotten password cannot be recovered.',
                ),
              ),
              TextFormField(
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: t('Password', 'Password'),
                ),
                onChanged: (v) => password = v,
                validator: (v) =>
                    (v ?? '').length < 12 || (v ?? '').length > 256
                    ? t(
                        '12 se 256 characters likho.',
                        'Enter 12–256 characters.',
                      )
                    : null,
              ),
              if (exporting)
                TextFormField(
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: t('Password dobara', 'Repeat password'),
                  ),
                  validator: (v) => v != password
                      ? t(
                          'Passwords ek jaise nahi hain.',
                          'Passwords do not match.',
                        )
                      : null,
                ),
            ],
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx)),
          button(t('Aage', 'Continue'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, password);
          }),
        ],
      ),
    );
  }

  Future<void> exportMissions([Plan? earlier]) async {
    if (backupBusy) return;
    setState(() {
      backupBusy = true;
      preparedBackup = '';
      backupMessage = '';
    });
    try {
      if (unreadable) throw const FormatException();
      final password = await backupPassword(true);
      if (password == null || !mounted) return;
      final encrypted = (await encryptBackup(
        writeBackup(earlier ?? plan).toJS,
        password.toJS,
      ).toDart).toDart;
      if (mounted)
        setState(() {
          preparedBackup = encrypted;
          backupMessage = t(
            'Encrypted file tayyar hai. Neeche se download karo.',
            'Encrypted file ready. Download it below.',
          );
        });
    } catch (_) {
      if (mounted)
        setState(
          () => backupMessage = t(
            'Backup nahi ban saka. Existing data mehfooz hai.',
            'Could not create the backup. Existing data is unchanged.',
          ),
        );
    } finally {
      if (mounted) setState(() => backupBusy = false);
    }
  }

  Future<void> importMissions() async {
    if (backupBusy) return;
    setState(() {
      backupBusy = true;
      backupMessage = '';
    });
    try {
      if (unreadable || !saved) throw const FormatException();
      final encrypted = (await pickBackup().toDart).toDart;
      if (encrypted.isEmpty || !mounted) return;
      final password = await backupPassword(false);
      if (password == null || !mounted) return;
      final incoming = readBackup(
        (await decryptBackup(encrypted.toJS, password.toJS).toDart).toDart,
      );
      await planWrites;
      if (!mounted) return;
      final before = storageRevision;
      final beforeEdits = planEditCount;
      if (!saved || before == null || planConflict)
        throw const FormatException();
      final merge = mergeBackup(plan, incoming);
      final hasReflections = merge.reflectionsAdded + merge.reflectionsKept > 0;
      if (!mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text(t('Import ka jaiza', 'Review import')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(
                t(
                  '${merge.added} naye missions add honge. ${merge.kept} duplicates skip honge. Existing missions aur is device ki settings ko tarjeeh milegi.',
                  '${merge.added} new missions will be added. ${merge.kept} duplicates will be skipped. This device’s preferences and existing missions take priority.',
                ),
              ),
              if (hasReflections)
                Text(
                  t(
                    '${merge.reflectionsAdded} hafton ki reflections add hongi. ${merge.reflectionsKept} hafton ki is device wali reflection rakhi jayegi.',
                    '${merge.reflectionsAdded} weekly reflections will be added. This device’s reflections take priority for ${merge.reflectionsKept} matching weeks.',
                  ),
                ),
            ],
          ),
          actions: [
            link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx, false)),
            button(
              hasReflections
                  ? t('Records import karo', 'Import records')
                  : t('Missions add karo', 'Add missions'),
              () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
      await planWrites;
      if (!mounted) return;
      if (!saved ||
          planConflict ||
          storageRevision != before ||
          planEditCount != beforeEdits)
        throw const FormatException();
      importSaving = true;
      final next = await commitPlan(before, jsonEncode(merge.plan.toJson()));
      if (!mounted) return;
      if (next == null) {
        setState(() {
          planConflict = true;
          saved = false;
        });
        throw const FormatException();
      }
      setState(() {
        storageRevision = next;
        plan = merge.plan;
        preparedBackup = '';
        backupMessage = [
          t(
            '${merge.added} missions import ho gaye.',
            '${merge.added} missions imported.',
          ),
          if (hasReflections)
            t(
              'Haftay ki reflections import ho gayin (${merge.reflectionsAdded}).',
              'Weekly reflections imported (${merge.reflectionsAdded}).',
            ),
        ].join(' ');
      });
    } catch (_) {
      if (mounted)
        setState(
          () => backupMessage = t(
            'Import nahi hua. File/password, storage ya doosre tab ki changes check karo. Existing data nahi badla.',
            'Nothing imported. Check the file/password, storage, or changes in another tab. Existing data is unchanged.',
          ),
        );
    } finally {
      importSaving = false;
      if (mounted) setState(() => backupBusy = false);
    }
  }

  Widget appAccess() {
    final mode = installState().toDart;
    final offlineLabel = switch (shellStatus.toDart) {
      'ready' => t(
        'Offline app tayyar hai. Missions aur notes yahan offline bhi khul sakte hain.',
        'The offline app is ready. Missions and notes can open offline here.',
      ),
      'unavailable' => t(
        'Offline app save nahi ho saki. Online dobara kholo aur status check karo.',
        'The offline app could not be saved. Reopen it online and check the status.',
      ),
      _ => t(
        'Offline app save ho rahi hai. Internet on rakho.',
        'Saving the offline app. Stay online.',
      ),
    };
    return panel([
      titleText(t('App aur offline access', 'App and offline access')),
      Semantics(liveRegion: true, child: Text(offlineLabel)),
      if (mode == 'standalone')
        Text(
          t(
            'CareerOS apni app window mein khuli hai.',
            'CareerOS is open in its own app window.',
          ),
        )
      else ...[
        if (mode == 'available')
          button(
            t('CareerOS install karo', 'Install CareerOS'),
            () => installApp(),
          ),
        if (hosted) ...[
          Text(
            t(
              'iPhone Safari: Share → Add to Home Screen. Open as Web App aaye to on karo.',
              'iPhone Safari: Share → Add to Home Screen. Turn on Open as Web App if offered.',
            ),
          ),
          Text(
            t(
              'Android Chrome: menu mein Install app ya Add to Home screen kholo.',
              'Android Chrome: open Install app or Add to Home screen in the menu.',
            ),
          ),
        ],
        Text(
          t(
            'Laptop par browser ki install option use karo. Install ke baad app online khol kar yahan offline status check karo.',
            'On a laptop, use the browser’s install option if offered. Open the installed app online and check its offline status here.',
          ),
        ),
      ],
      ...appUpdateControls(),
      Text(
        t(
          'Email aur naye mauqay check karne ke liye internet chahiye.',
          'Checking email and new opportunities needs internet.',
        ),
      ),
    ]);
  }

  List<Widget> appUpdateControls() {
    final state = updateState().toDart;
    final label = switch (state) {
      'checking' => t(
        'App update check ho rahi hai…',
        'Checking for app update…',
      ),
      'downloading' => t(
        'App update download ho rahi hai…',
        'Downloading app update…',
      ),
      'waiting' => t(
        'Update tayyar hai. Apni edits save karo, phir CareerOS ke saare tabs aur app windows band karo. Update use karne ke liye CareerOS dobara kholo.',
        'Update ready. Save any open edits, then close every CareerOS tab and app window. Reopen CareerOS to use the update.',
      ),
      'current' => t(
        'App ka naya version nahi mila.',
        'No newer app version found.',
      ),
      'failed' => t(
        'App update check nahi ho saki. Online ho kar dobara koshish karo.',
        'App update check failed. Try again when online.',
      ),
      _ => '',
    };
    return [
      if (label.isNotEmpty) Semantics(liveRegion: true, child: Text(label)),
      if (state == 'idle' || state == 'current' || state == 'failed')
        link(
          t('App update check karo', 'Check for app update'),
          () => checkUpdate(),
        ),
    ];
  }

  Future<void> editExamEnd() async {
    final original = plan.examUntil;
    final date = await choosePlanDate(
      original,
      dialogTitle: ('Exam Mode ka aakhri din', 'Exam Mode end date'),
      fieldLabel: ('Aakhri din', 'End date'),
    );
    if (date == null || !mounted || date == original) return;
    if (plan.examUntil == original) {
      await change(() => plan.examUntil = date);
    }
  }

  Future<String?> choosePlanDate(
    String original, {
    required Words dialogTitle,
    required Words fieldLabel,
  }) {
    final form = GlobalKey<FormState>();
    var value = original;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(word(dialogTitle)),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: original,
            decoration: InputDecoration(
              labelText: word(fieldLabel),
              helperText: 'YYYY-MM-DD · PKT',
            ),
            onChanged: (text) => value = text.trim(),
            validator: (text) {
              final date = (text ?? '').trim();
              if (!validDay(date)) {
                return t(
                  'Sahi tareekh YYYY-MM-DD mein likho.',
                  'Enter a valid date as YYYY-MM-DD.',
                );
              }
              if (date.compareTo(dayAt(DateTime.now())) < 0) {
                return t(
                  'Aaj ya us ke baad ki tareekh chuno.',
                  'Choose today or a later date.',
                );
              }
              return null;
            },
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx)),
          button(t('Save karo', 'Save'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, value);
          }),
        ],
      ),
    );
  }

  List<Widget> settings() => [
    eyebrow('CareerOS'),
    heading('Settings'),
    const SizedBox(height: 18),
    appAccess(),
    ...gmailSettings(),
    panel([
      titleText(t('Zabaan', 'Language')),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Roman Urdu')),
          ButtonSegment(value: true, label: Text('English')),
        ],
        selected: {plan.english},
        onSelectionChanged: (v) => change(() => plan.english = v.first),
      ),
    ]),
    panel([
      titleText(t('Roz ke missions ki had', 'Daily mission limit')),
      SegmentedButton<int>(
        segments: [
          for (final limit in dailyMissionLimits)
            ButtonSegment(value: limit, label: Text('$limit missions')),
        ],
        selected: {plan.dailyMissionLimit},
        onSelectionChanged: (v) =>
            change(() => plan.dailyMissionLimit = v.first),
      ),
      Text(
        t(
          'Aaj mein itne missions tak dikhenge. Baqi missions Progress mein milenge. Exam Mode mein ek mission dikhega.',
          'Today shows up to this many missions. Extra missions stay in Progress. Exam Mode shows one mission.',
        ),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Exam Mode'),
        subtitle: Text(
          t(
            'Saat din ke liye workload kam karo. Aakhri din badal sakte ho.',
            'Reduce workload for seven days. You can change the end date.',
          ),
        ),
        value: plan.exam(today),
        onChanged: (v) => change(
          () => plan.examUntil = v
              ? dayAt(DateTime.now().add(const Duration(days: 6)))
              : '',
        ),
      ),
      if (plan.exam(today)) ...[
        Text(t('Aakhri din: ', 'Last day: ') + plan.examUntil + ' PKT'),
        link(t('Aakhri din badlo', 'Edit end date'), editExamEnd),
      ],
    ]),
    panel([
      titleText(t('Is device ka workspace', 'Device workspace')),
      Text(
        t(
          'Missions aur notes sirf is browser mein save hain. Browser data clear karne se record mit sakta hai. Devices ke darmiyan automatic sync abhi nahi hai.',
          'Missions and notes are saved only in this browser. Clearing browser data can erase the record. Automatic sync between devices is not available yet.',
        ),
      ),
      Text(
        t(
          'Encrypted backup apne paas save karo aur doosre device par import karo. Is mein missions, notes aur haftay ki reflections hain. Gmail login aur scan cache alag save hote hain.',
          'Save an encrypted backup and import it on another device. It contains missions, their notes and weekly reflections. CareerOS stores the Gmail connection and scan cache separately.',
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          FilledButton(
            onPressed: backupBusy ? null : exportMissions,
            child: Text(t('Backup banao', 'Create backup')),
          ),
          TextButton(
            onPressed: backupBusy ? null : importMissions,
            child: Text(t('Backup import karo', 'Import backup')),
          ),
          if (preparedBackup.isNotEmpty)
            TextButton(
              onPressed: () => downloadBackup(preparedBackup.toJS),
              child: Text(
                t('Encrypted file download karo', 'Download encrypted file'),
              ),
            ),
        ],
      ),
      if (!backupBusy && legacyRecovery != null)
        link(
          t('Purani plan copy export karo', 'Export earlier recovery copy'),
          () => exportMissions(legacyRecovery),
        ),
      if (backupBusy) Text(t('Kaam ho raha hai…', 'Working…')),
      if (backupMessage.isNotEmpty) Text(backupMessage),
    ]),
  ];

  Future<void> edit([Mission? m]) async {
    final form = GlobalKey<FormState>();
    String name = m == null ? '' : word(m.label), url = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          m == null
              ? t('Listing add karo', 'Add listing')
              : t('Naam badlo', 'Rename mission'),
        ),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: name,
                autofocus: true,
                decoration: InputDecoration(labelText: t('Naam', 'Title')),
                onChanged: (v) => name = v.trim(),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? t('Naam likho', 'Enter a title')
                    : null,
              ),
              if (m == null)
                TextFormField(
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: t(
                      'Asli listing ka HTTPS link',
                      'Original HTTPS listing URL',
                    ),
                  ),
                  onChanged: (v) => url = v.trim(),
                  validator: (v) {
                    final u = Uri.tryParse((v ?? '').trim());
                    return u != null &&
                            u.scheme == 'https' &&
                            u.host.isNotEmpty &&
                            u.userInfo.isEmpty
                        ? null
                        : t('HTTPS link likho', 'Enter an HTTPS URL');
                  },
                ),
            ],
          ),
        ),
        actions: [
          link(t('Wapas', 'Cancel'), () => Navigator.pop(ctx, false)),
          button(t('Save karo', 'Save'), () {
            if (form.currentState!.validate()) Navigator.pop(ctx, true);
          }),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (m != null) {
      change(() => m.title = name);
      return;
    }
    final existing = plan.missions
        .where((x) => !x.isGrowth && x.url == url)
        .firstOrNull;
    if (existing != null) {
      go(3);
      return;
    }
    add(
      Mission(
        'listing-${DateTime.now().microsecondsSinceEpoch}',
        today,
        title: name,
        url: url,
      ),
    );
  }
}
