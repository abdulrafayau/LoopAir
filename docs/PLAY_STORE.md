# Publishing LoopAir on Google Play

## Before you upload

1. Run the three scripts in `supabase/` (see README) and fix every `FIX` row of the report.
2. Put your contact email in `privacy-policy.html` and `delete-account.html`, then host both pages. GitHub Pages is free. You need both links below.
3. Get written permission from Air University, AUCIS and GDGoC to use their names and logos. Google removes apps that use an institution's brand without it.
4. Back up `android/loopair-upload.jks` and `android/key.properties`.
5. In Supabase > Authentication > URL Configuration, add `loopair://reset` to the redirect URLs. Password-reset links need it.

## Upload

1. Open a developer account at play.google.com/console (one-time fee).
2. Create app: name **LoopAir**, English, App, Free.
3. Upload `app-release.aab` to a testing track first. A new personal account must run a closed test for a while before Google allows production. The console shows the current number of testers and days.
4. Accept Play App Signing.

## Store listing

**Short description** (80 characters at most)

> Event check-in, verified attendance and societies for Air University.

**Full description**

> LoopAir replaces paper sign-in sheets at campus events.
>
> Scan the QR at the gate and your arrival is recorded with the time and place. Tap Leave on your way out and you get an attendance slip your instructor can check with a short code.
>
> For students
> • Browse events and societies, register and save your favourites
> • Check in by QR, by code or from the app
> • Attendance history, activity hours, badges and PDF export
> • Reminders before events you registered for
> • Lost & found and notices
>
> For societies and faculty
> • Live check-in screen with a QR that changes every 20 seconds
> • Verify meeting attendance, see flagged check-ins
> • Export attendance as PDF or CSV
>
> You need an Air University email address to create an account.

**Category**: Education. **Graphics**: see `docs/store/`.

## App content answers

| Question | Answer |
|---|---|
| Privacy policy | link to your hosted `privacy-policy.html` |
| Ads | No |
| App access | Restricted. Create a test student account and give Google its email and password |
| Target age | 18 and over, or 16 and over if you enrol younger students |
| Content rating | No violence, sexual content, gambling or drugs. Users can post text (notices, lost & found): answer Yes to user interaction |
| Account deletion link | link to your hosted `delete-account.html` |

### Data safety

Data is collected, is encrypted in transit, and users can ask for deletion. Nothing is shared with other companies; Supabase stores it on your behalf.

| Data | Why | Required |
|---|---|---|
| Name, email, user ID, registration number | Account management, app functionality | Yes |
| Precise location | App functionality, fraud prevention. Only at check-in and leave | Optional |
| Other user content (feedback, posts, proposals) | App functionality | Optional |
| App activity (registrations, attendance) | App functionality | Yes |

The camera reads QR codes on the device and nothing is stored, so photos are not collected.
