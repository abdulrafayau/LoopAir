# LoopAir

Campus attendance and society management for Air University, built with Flutter (Android, iOS, web).

Current version: **1.5.4**. Created by **Abdul Rafay, Sinan M Shoaib and Abdul Sattar**.

- Project report: [PDF](docs/LoopAir_Project_Report.pdf), [Word](docs/LoopAir_Project_Report.docx)
- Sample logins for the demo build: [docs/DEMO_ACCOUNTS.md](docs/DEMO_ACCOUNTS.md)

## What it solves

| Problem | How LoopAir handles it |
|---|---|
| Manual sign-in sheets at seminars (e.g. the Seerah seminar) | The advisor opens a check-in session that shows a **QR code that changes every 20 s**. Students scan it at the gate, tap **Check in** in the app, or type the 6-digit code. On arrival and on **Leave**, the app saves a **time stamp and a location stamp**. |
| Proxy marks at society meetings | Students tap **Mark present**, then the society's **faculty focal person** verifies each one (Present / Not present, with a reason). |
| "I was at a society event during your class" | Every valid record produces a **slip code** (e.g. `LA-7K3D-92QX`). Instructors check it on the login screen, no account needed. |
| Double-booked venues | Event creation warns about **venue and time clashes**. |
| Bad data nobody notices | **Anomaly detection** flags check-ins outside the venue radius, missing location or check-out, being at two events at once, leaving early, unverified marks, and societies with no focal person. |
| Lost items | A shared **Lost & found** board. |
| Starting a society | A **proposal form**. The admin approves it and chooses to publish it straight away or keep it hidden. |

## Roles

- **Student**: check in and leave, scan the QR, mark meetings, attendance history and activity hours, slips, join societies, lost & found, propose a society, give feedback after events.
- **Faculty focal person**: verification queue (meeting marks, flagged check-ins and forgotten leaves), bulk-verify records that have no flags, add students by hand (for students without phones), export attendance as CSV.
- **Society account**: dashboard with turnout chart and ratings; create, edit and cancel events; live check-in QR screen; member requests; notices.
- **Admin**: KPI dashboard, 7-day check-in chart, data-health gauge, society leaderboard, full create/edit/delete for users, societies, events, attendance records, lost & found and notices, society proposals, ads, an anomaly inbox and an audit log.

## How attendance works

1. The society opens check-in. Its screen shows a QR and a 6-digit code that change every 20 s. The previous code is still accepted, so a forwarded photo works for 40 s at most.
2. The student scans, types the code or taps **Check in**. The app stores the time (from the server's clock) and the location.
3. The student taps **Leave** on the way out.
4. A clean record gives a valid slip at once. A flagged record, a forgotten leave or a society meeting waits for the focal person, and the slip becomes valid when they tap **Present**.

## Light and dark mode

The sun/moon button in each home header switches the mode. Profile > Appearance also offers "follow the phone". The choice is kept after a restart. Colours are tokens in `lib/core/theme.dart` with a light and a dark value, so screens should use `AppColors.*` and not fixed colours. `test/contrast_test.dart` opens 44 screens in both modes and fails if any text or icon is hard to read.

## Ads

Manage > Post an ad. The admin sets the text, audience, start and end. The ad appears as a card on the home screen while it runs, and stays closed for a user who closes it.

## MC Lab UI elements

Controls from the MC Lab handout, built in `lib/core/ui_kit.dart` and used across the app:

- **Side drawer** (menu button on every home screen): navigation, campus pages and web links.
- **Top banner toast** that drops in from the top for every success or error message.
- **Banner carousel** with page dots on the student home (live events, pinned notice, next event).
- **Events**: segmented sort (Soonest / A–Z / Popular), a "Saved only" switch, **double-tap to save**, **long-press action sheet** (view, register, save, copy, delete), and a "Your registrations" bottom sheet with **swipe to cancel**.
- **Notifications**: tap opens the related event, slip or society; **swipe left to delete** with a confirm dialog.
- **Event form**: **live preview card**, capacity stepper, and a "Please fix the highlighted fields" banner.
- **Slide to leave** on the active check-in card (horizontal drag).
- **WebView** for the university site, portal and LMS (opens in a new tab on the web build).

## Backend

Supabase: email sign-in, Postgres, and two edge functions (`admin-users`, `delete-own-account`). The URL and publishable key are in `lib/services/supabase_config.dart`; both are meant to be public, the database rules do the protecting.

- Changes are queued on the phone and sent in order, so check-ins made without signal arrive later. A change the server refuses is undone and explained.
- `supabase/01_report.sql` checks the live database and changes nothing. `supabase/02_hardening.sql` enforces the app's rules on the server. `supabase/03_make_admin.sql` promotes an account to administrator. Run them in that order in the Supabase SQL editor.
- `supabase/05_accounts.sql` lets the app create, change and delete accounts through database functions. Without it the app uses the `admin-users` edge function.
- `supabase/06_ads_and_rules.sql` (1.4.0) adds the admin's ads, event updates on the notice board, and makes society meetings members-only. Run `04_guardian_keys.sql` again first so unlinked focal persons and society accounts can use a guardian key.
- `supabase/07_official_societies.sql` (1.5.0) makes the registered societies exactly the 45 on the official DSA list. The six early sample societies that are not on it are merged into the official one they stand for (events, members, notices and posts move across), and AUCIS and the Google club get their official names. Safe to run twice.
- **Societies and their accounts.** An administrator opens Manage > Set up all societies. It adds the official list (`lib/data/society_catalog.dart`) and makes one login for each society without an account. The passwords are shown once and can be exported as CSV.
- `supabase/08_registrations.sql` (1.5.3) gives students the right to register for events and cancel. Run it if the Register button says "The server did not allow that change".
- `supabase/04_guardian_keys.sql` adds guardian keys. Run it after `02_hardening.sql`. A society without a focal person has one key, visible to its society account and the administrator. A society without an account has another, visible to the administrator only. A key works once and is replaced after 24 hours. The holder enters it under Create an account.
- After `02_hardening.sql`, students' phones never receive an event's check-in secret. The server checks each scanned code.
- Database tests: serve `supabase/` over HTTP with the files of `supabase/tests/` beside the scripts and open `index.html`. They run on a throwaway Postgres in the browser.

## Security

- **Role-based authorisation** in the app (`Perm`, `AppStore._guard`) and again in the database.
- **Check-in codes** change every 20 s and follow the server's clock. Location, fake-GPS and late check-ins are flagged for a human.
- **Sign-in lockout** after 5 wrong passwords. Unknown email and wrong password give the same message.
- Users can delete their own account. The audit log cannot be edited.

## Run

```bash
flutter pub get
flutter run                                        # real backend
flutter run --dart-define=LOOPAIR_DEMO=true        # sample data on the device, no network
flutter test                                       # 102 tests
```

The demo build shows one-tap sample accounts on the login screen. They exist only in that build's local data and are listed in `docs/DEMO_ACCOUNTS.md`. Do not reuse those passwords on the live server.

## Tests

| What | How | Result on 1.5.4 |
|---|---|---|
| App rules, screens, full event day, offline queue, security, contrast | `flutter test` | 102 passed |
| Database rules, by role | open `index.html` as described under Backend | 171 passed |
| Every change the app sends, as each role, on the live database | paste `supabase/tests/live_write_check.sql` in the SQL editor (it undoes itself) | 48 of 48 right |

Camera scanning and indoor GPS can only be checked on real phones.

## Release

```powershell
$env:JAVA_HOME = 'C:\AndroidStudio\jbr'
flutter build apk --release --target-platform android-arm,android-arm64,android-x64
flutter build appbundle --release
```

Signing uses `android/key.properties` and `android/loopair-upload.jks`. Neither is in git. **Back both up**: without them you cannot update the app. If the bundle build ends with "failed to strip debug symbols", check `build/app/outputs/bundle/release/`: the file is normally there and usable. Raise `version:` in `pubspec.yaml` and `appVersion` in `lib/core/theme.dart` for every release.

iPhone: run the *iOS build* workflow on GitHub (`.github/workflows/ios.yml`). It makes an unsigned IPA, which has to be signed with an Apple ID before it installs.

Play Store steps and texts: `docs/PLAY_STORE.md`.

## Project layout

```
lib/
  core/        theme tokens, shared widgets, motion, formatting
  data/        models, demo seed, AppStore (state + rules), CloudSync, achievements
  services/    location + check-in codes, clock, reminders, exports, security
  features/    one folder per area of the app
supabase/      database report, hardening, admin script and their tests
docs/          project report, demo accounts, privacy policy, account deletion page, Play Store guide
test/
```

## Team

| Member | Module |
|---|---|
| Abdul Rafay | Light and dark mode, contrast test, offline sync and server clock, ads, app shell |
| Sinan M Shoaib | Attendance, events, societies, guardian keys, notices |
| Abdul Sattar | Accounts, security, database rules, admin portal, lost & found, search |
