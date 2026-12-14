# CareerOS

**Work in progress.** The local planner and public internship search have been tested. Independent Gmail OAuth and scanning have automated regression coverage, including Windows credential encryption. Real Google authorization and mailbox scanning still need verification with the user's configured client. A separate static phone preview is built by GitHub Actions; physical-phone installation and device sync remain unverified.

Personal Flutter Web career planner. The first milestone runs entirely on your device. It needs no sign-in, API key, billing account or hosted service.

## Open the Windows preview

Double-click **Start CareerOS.cmd** in the project folder. It starts CareerOS and opens **http://127.0.0.1:4173/** in your default browser. Keep the launcher window open and use the same browser profile and address to see your saved data. If you opened `web/index.html` directly, go back to the project folder and use the launcher. [Online preview](https://salmanflash.github.io/CareerOS/)

Select **Mauqay → Listing add karo**, enter a title and original HTTPS listing link, then choose **Mere saath karo** on Aaj. Work through the steps, save a note, and mark the mission complete. The Progress tab records your result. Two practice listings are marked DEMO and tracked separately. Completing a mission records your self-report. It does not submit an application.

Settings at the top right lets you switch between Roman Urdu and English and choose two or three missions for Today. Two is the default. Extra missions stay in Progress. Exam Mode shows one mission and pauses Growth on Today. It starts with seven days by default. In Settings, use **Edit end date** to set the last Pakistan calendar day, or switch Exam Mode off to return to normal immediately. Missions can be renamed, paused, resumed, postponed to the next Pakistan calendar day or skipped. In Progress, choose **Change planned date** on an active mission to schedule work for today or a future Pakistan calendar day and resume from your saved step when ready. Application deadlines and follow-ups have their own controls. Local browser storage retains notes, preferences and checkpoints. Clearing site data removes that record. After the first online load finishes caching, this address can reopen offline in the same browser profile.

In **Aaj → FAST notice add karo**, choose the Karachi or Lahore inbox, enter the email subject and required action, and optionally enter the stated deadline as YYYY-MM-DD (Pakistan time). This manual workflow stores those fields in your browser. Active notices due by tomorrow take priority over routine tasks, including in Exam Mode. Use Progress → Edit notice to correct a date or action. Postponing changes the planned day while preserving the original deadline.

## Application tracking and follow-ups

For a real listing mission, choose **Track application** on Today or Progress. Record Saved, Preparing, Applied, Interview, Offer or Closed, an optional follow-up date in Pakistan time, and separate application notes. These are self-reported records: finishing a guided mission never submits an application or changes its application stage. Demo and university-notice missions are not application records.

In the application editor, use **Open original listing** to check the requirements, then record **Your eligibility check**. Choose Unclear, Requirements met, Requirements not met, or Unchecked to clear your assessment. CareerOS keeps your assessment with the application record and in encrypted backups. CareerOS records your eligibility assessment separately from the application stage and deadline. Update CareerOS on the receiving device before importing a backup that includes an eligibility check.

In Progress, use **Edit application deadline** after checking the original listing. Save the Pakistan calendar date, or save a blank field to clear it. Today gives pending applications due today or tomorrow priority after urgent FAST notices. Progress keeps the date as part of the application history. **Deadline calendar file** downloads a private, generic all-day event for a pending application. The separate follow-up date still tracks your next action.

Expand **Deadline reminders** on Today for confirmed FAST deadlines and pending application dates due today, tomorrow, or in the previous seven Pakistan calendar days. A listing can still appear after preparation is completed or postponed. Today shows up to three entries, or one in Exam Mode, with an optional calendar download. Application follow-ups have their own reminders. These notices appear while using CareerOS.

Due and overdue follow-ups appear on Today, including when the preparation mission is already completed or skipped. Use **Follow up tomorrow** to postpone the reminder, or edit its date. Closing an application clears its follow-up. These are in-app reminders, not background notifications, and no messages are sent. Exam Mode shows at most one due follow-up card while keeping all records in Progress.

Progress separates completed missions from application stage counts and shows when a record was updated and first marked Applied. Use **Filter by application stage** to find tracked applications, or choose **All missions** to see the full history. That date is the day you recorded the status, not independent proof of submission. Application stages, dates and notes persist offline and are included in encrypted backups; existing records still win import conflicts.

## Guided GitHub and LinkedIn drafts

Growth offers four local workflows: test a project README, prepare a GitHub contribution/PR description, draft a LinkedIn profile, and draft a project post. Each has three review steps and an optional outline. Add your own evidence and actual results; the app does not invent experience or metrics. These are deterministic guides, not AI-generated advice or connected GitHub/LinkedIn accounts.

Draft edits and checkpoints save on this device. Use **Continue draft** to resume, **Copy draft** for manual use elsewhere, and **Open draft** in Progress to edit an older draft. Completing a workflow lets you start another while preserving previous drafts. Completion records your review; it does not publish a post, open a PR or change a repository. Exam Mode keeps these workflows out of Today while leaving them accessible from Growth. For a completed draft, use **Add result link** in Progress to record your PR, commit, post, or other supporting link. CareerOS saves the link you provide and opens it when you choose **Open result link**. Encrypted backups preserve the draft type, text, checkpoint and result link.

## Back up or transfer missions

In Settings → Device workspace, choose **Create backup**, enter and repeat a password of at least 12 characters, then choose **Download encrypted file**. Keep the password separately; there is no password recovery. This local encrypted file contains missions, notes, checkpoints and weekly reflections, including email excerpts already saved as missions. It excludes Gmail credentials and the scanner's inbox cache. The app does not upload the file anywhere.

CareerOS saves plans in IndexedDB on this browser profile and app address. When an older window tries to save after another window has committed a newer plan, CareerOS keeps the newer saved version. Export any unsaved edits from the older window in Settings before selecting **Reload saved plan**. On upgrade, CareerOS keeps the previous browser storage as a recovery copy. If an older version changes that copy, Settings offers **Export earlier recovery copy** when it is readable. Use encrypted backups for transfer between devices. [IndexedDB transaction scheduling](https://w3c.github.io/IndexedDB/#transaction-scheduling)

On another device, choose **Import backup**, select the `.careeros` file and enter its password. Review new and duplicate records before approving the import. The receiving device's existing missions, weekly reflections and preferences take priority. Update the receiving app before importing a backup that contains weekly reflections. Re-importing the same file does not duplicate tasks. Imports with invalid content, a wrong password, insufficient storage or concurrent edits fail without replacing the existing record. Backups and imports also work after the app is cached offline.

This is a manual, encrypted transfer, not automatic synchronization. Verify the imported records before clearing browser data on the source device. File downloads and picker behavior on a physical phone still require verification.

## Independent Gmail connection

Open **Settings → Open Gmail setup** in Edge or Chrome on Windows. Follow the linked Google guide to enable Gmail API, add both university addresses as test users and download a Desktop app OAuth client JSON. Select that file on the local setup page and authorize Karachi and Lahore individually. Google Workspace policy can prevent access, and testing-mode consent may require reconnecting.

The local service checks connected accounts on startup and every 15 minutes while it is running. It requests read-only Gmail permission and filters university and Classroom messages. It stores short excerpts, source links and possible deadlines in Windows DPAPI-encrypted storage under the current user's LocalAppData CareerOS folder. Private messages are processed locally. Candidate deadlines require confirmation against the original email. The browser displays the latest result every 30 seconds.

Stopping the laptop or local service stops scanning. OAuth credentials remain in the Windows account's encrypted store. The Google setup page and Gmail API routes are loopback-only. This backend must stay private to the laptop. Disconnecting a campus removes its credentials and cached notices from the service. Previously created missions remain in the browser.

## Rebuild

Use Flutter 3.38.1 (Dart 3.10) or a compatible version, plus Node.js 20 or newer.

```sh
flutter pub get
flutter analyze
flutter test
node --test test/gmail.test.mjs
node --test test/offline.test.mjs
node --test test/backup.test.mjs
flutter build web --release --no-web-resources-cdn --pwa-strategy none
node tool/offline.mjs
node tool/serve.mjs
```

The offline packaging step versions the cache from the compiled files and includes the Flutter renderer. Serve the default contents of build/web at the root of the site. Updates take effect after the previous windows close. Settings reports when the offline shell is available.

The November 10 local audit passed 15 Gmail regression tests, including actual Windows DPAPI encryption, ten Dart tests, and an offline-routing/packaging regression. The rebuilt app was checked in isolated Chrome at phone and desktop viewport sizes, including bilingual setup, OAuth route bypass of the service worker, offline reload, and a synthetic-notice deadline/mission flow. Google responses in scanner tests are fixtures; these checks do not establish real mailbox access or installation on a phone.

## Installation and scope

In CareerOS Settings, use **Install CareerOS** when the browser offers it. On Windows, Edge and Chrome can also offer installation in the address bar or browser menu. On a phone, open the [online preview](https://salmanflash.github.io/CareerOS/). In Android Chrome, find **Install app** or **Add to Home screen** in the menu. In iPhone Safari, use **Share → Add to Home Screen** and turn on **Open as Web App** if shown. Launch the installed app online and wait for Settings to say the offline app is ready. Phone installation and push notifications still need real-device verification. [Android instructions](https://support.google.com/chrome/answer/9658361?co=GENIE.Platform%3DAndroid) · [iPhone instructions](https://support.apple.com/guide/iphone/open-as-web-app-iphea86e5236/ios)

Use **Settings → Check for app update** while online. When an update is ready, save any open edits, close all CareerOS tabs and app windows, then reopen CareerOS. This lets the browser activate the downloaded version. [Service worker updates](https://web.dev/learn/pwa/service-workers#update-a-service-worker)

The hosted preview uses `--base-href /CareerOS/ --dart-define=CAREEROS_HOSTED=true`. It contains no Node server, OAuth client, tokens or user data, and does not call Gmail endpoints. Gmail automation is available only in the Windows local service. Missions, language and notes are saved separately in each browser/device; there is no automatic transfer between the localhost and hosted previews. The PWA was exercised at a phone viewport with a real offline reload and mission completion, which is not a physical-phone installation test.

Under **Mauqay → Abhi check karo** (Opportunities → Check now), the browser reads published roles from the Greenhouse boards for Careem, Motive, Canonical, Cloudflare and Databricks. Results cover technical internships and co-ops identified by title, plus CERN Summer Student programmes from its public SmartRecruiters feed and upcoming student-tagged hackathons from Hackalendar's free, human-curated public API. Hackalendar is a discovery index, not an organizer: its student tag is not eligibility proof. Review the original event and organizer registration pages for Pakistan participation, team rules, fees and current deadline. Only display a registration deadline explicitly reported by that source. Search by role, event, source or location, or turn on the Pakistan location filter. A location match is not eligibility confirmation.

Each successful check replaces that board's local snapshot, removing listings that have disappeared. A failed check keeps previous results with their original timestamp. Results older than 24 hours are marked cached, and those older than seven days are hidden. The app limits refreshes to once per minute per session. Missions you already created remain in Progress.

Also included are personal listing intake, two demo listings, guided GitHub/LinkedIn drafts, bilingual mission tracking, Exam Mode and device-local persistence. Actual independent Gmail authorization remains unverified. Automatic sync and push notifications are later milestones. User-entered notes, drafts and titles stay in their original language.

Use **Source coverage** in Opportunities to see each source separately: never checked, recent, cached or hidden after seven days, with its last successful check and matching count. A failed refresh retains its earlier timestamp. The overall timestamp is explicitly the most recent successful source check, not proof that all sources succeeded. Direct checks include the employer boards, CERN Summer Student programmes, Hackalendar events tagged for students and the GOV.UK funding announcements described below. HEC, USEFP and Erasmus Mundus remain manual research portals. Any original programme listing can be added manually.

Progress includes a rolling **Last 7 days** review in Pakistan time. The application count uses the first day you marked each record Applied, including records that moved to a later stage. New completions record the day you marked them complete; demos and older completions with no recorded date are excluded from this count. Older records remain intact, with their date shown as unknown. Completed missions support an optional reflection/next step, which stays local and is included in encrypted backups. Editing a completed draft does not change its completion date. This is self-reported activity, not evidence of an application submission or outcome.

Use **Weekly reflection** in Progress to record what worked, what blocked you and what you want to change. Each note belongs to one Monday–Sunday week in Pakistan time. Open **Past weeks** to revisit older notes. Reflections save locally and transfer with encrypted backups.

The hosted preview loads a public-only opportunity snapshot on startup. The existing public Pages workflow refreshes it twice daily at 04:17 and 16:17 UTC (09:17 and 21:17 PKT), and on source deployments. Scheduling is best-effort: runs may be delayed, missed or disabled after repository inactivity. Check each source timestamp; snapshot generation time does not mean every source succeeded. Failed boards retain their earlier successful data and dates. A newer direct check on your device wins over an older published snapshot. **Check now** remains available; local Windows discovery still uses that direct check. No personal missions, Gmail data or credentials are uploaded by this workflow.

CERN summer research discovery uses the public SmartRecruiters Posting API. Only CERN Summer Student and OPENLAB Summer Student programme families are included; other CERN jobs and programmes are excluded because their eligibility differs. The app does not confirm your eligibility or infer an application deadline from a posting removal date. Review the original listing for study semesters, enrolment, previous CERN experience and funding/travel conditions. The feed requests only public postings, with up to five pages/500 postings; incomplete, changing or repeated pages fail the refresh and retain the previous successful snapshot. Both manual discovery and the scheduled public snapshot use this same parser.

Hackathon discovery uses Hackalendar's documented no-key CORS JSON API, filtered to its `student` theme. It loads at most five pages/500 events and keeps only published, non-cancelled records with safe HTTPS links. This third-party human-curated index is not an eligibility decision; each result links to the event listing and, when supplied, the organizer's registration page. No registration deadline is inferred from the event date. Missing deadlines remain unknown. Failed, partial, duplicate or unstable pages retain prior data. References: [Hackalendar API and its pagination, freshness and registration-link contract](https://hackalendar.com/api), [HEC Scholarships](https://www.hec.gov.pk/english/scholarshipsgrants/Pages/default.aspx), [USEFP](https://www.usefp.org/scholarships/), [Erasmus Mundus Joint Masters](https://erasmus-plus.ec.europa.eu/opportunities/individuals/students/erasmus-mundus-joint-masters).

**UK funding announcements for Pakistan** appears in Opportunities. It shows up to six GOV.UK scholarship and fellowship headlines published or updated within the past 180 days, drawn from a fixed query for news tagged Pakistan. Check the original programme page for the current cycle, eligibility and deadline. Opening a headline links to its official GOV.UK announcement. The section has its own source check time under **Source coverage**. It stays outside listing search and mission creation. HEC, USEFP and Erasmus Mundus remain separate manual sources. Contains public sector information licensed under the Open Government Licence v3.0. [GOV.UK Search API](https://docs.publishing.service.gov.uk/repos/search-api/using-the-search-api.html) · [GOV.UK reuse terms](https://www.gov.uk/help/terms-conditions) · [Open Government Licence v3.0](https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/)

Every guided mission has **Help with this step** (Roman Urdu: **Is step mein madad**). It explains What, Why, How, Learn and Next for the current step, including listing checks, university notices, practice missions and each GitHub/LinkedIn workflow. This is explicitly labeled offline, rules-based guidance, not AI generation. It sends no requests and does not change your notes, checkpoint, application status or completion record. The guide works offline with no local model setup.

### Optional local AI on Windows

The laptop's step guide offers **Try local AI**. The existing guide stays available while a separate dialog asks the model for one short suggestion. CareerOS sends only a built-in category, step number and language. The suggestion is displayed as text and stays out of missions and backups.

To enable it, use an existing Ollama installation on 127.0.0.1:11434 with the local GGUF model `qwen3:1.7b` already downloaded and Ollama cloud features disabled. Ollama supports `OLLAMA_NO_CLOUD=1` in the runtime environment after restart. CareerOS confirms the local-only status and model metadata before generating a suggestion. The model download listed by Ollama is about 1.4 GB. [Ollama local-only setup](https://docs.ollama.com/faq#how-do-i-disable-ollamas-cloud-features) · [Qwen3 1.7B](https://ollama.com/library/qwen3:1.7b)

Launch CareerOS from a PowerShell window in this folder with the setting below. Close any existing CareerOS launcher first so the new process picks up the setting.

```powershell
$env:CAREEROS_LOCAL_COACH = '1'
& '.\Start CareerOS.cmd'
```

The default launcher uses the rules-based guide. If the runtime is missing, does not report cloud disabled, or times out, close the suggestion dialog to return to the guide. This option is available on the loopback Windows build. The hosted app provides the rules-based guide. The model API path can be tested with fixtures, and real inference still needs verification on a prepared laptop. [Ollama generate API](https://docs.ollama.com/api/generate)

In **Progress**, choose **Calendar file** on an active FAST notice with a confirmed deadline or an open application with a follow-up date. Due follow-ups offer the same action in **Today**. The `.ics` download contains one all-day event on the saved date with a generic title. Import it once in your preferred calendar and set any alert there. If the date changes, edit the imported event in that calendar. The file can be created offline and contains no notice subject, application title, notes or links. For Google Calendar, use **Settings → Import & export** on a computer. [Google Calendar import instructions](https://support.google.com/calendar/answer/37118?hl=en)
