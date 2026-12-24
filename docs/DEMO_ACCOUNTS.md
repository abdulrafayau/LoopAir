# Demo accounts

These accounts come from `lib/data/seed.dart`. They work only in the **demo build**, which keeps its data on the device and never talks to the server:

```bash
flutter run --dart-define=LOOPAIR_DEMO=true
```

On the login screen you can also tap a role under "Try a demo account" and the form fills itself.

| Role | Name | Email | Password |
|---|---|---|---|
| Admin | Campus Admin | dev@loopair.app | admin123 |
| Student | Hamza Tariq | student@au.edu.pk | student123 |
| Student | Ayesha Siddiqui | ayesha@au.edu.pk | student123 |
| Student | Usman Khalid | usman@au.edu.pk | student123 |
| Student | Fatima Noor | fatima@au.edu.pk | student123 |
| Student | Bilal Ahmed | bilal@au.edu.pk | student123 |
| Student | Zainab Raza | zainab@au.edu.pk | student123 |
| Student | Saad Mehmood | saad@au.edu.pk | student123 |
| Student | Mahnoor Ali | mahnoor@au.edu.pk | student123 |
| Faculty, AUCIS | Dr. Saima Iqbal | faculty@au.edu.pk | faculty123 |
| Faculty, GDSC | Imran Haider | imran.haider@au.edu.pk | faculty123 |
| Faculty, Islamic Main | Dr. Muhammad Farooq | farooq@au.edu.pk | faculty123 |
| Faculty, Literary | Hira Javed | hira.javed@au.edu.pk | faculty123 |
| Society, AUCIS | | aucis@au.edu.pk | society123 |
| Society, GDSC | | gdgoc@au.edu.pk | society123 |
| Society, Islamic Main | | seerah@au.edu.pk | society123 |
| Society, Literary | | debate@au.edu.pk | society123 |

Good set for a demo: `student@`, `farooq@`, `seerah@` and `dev@`. They share one live event, the Seerah-un-Nabi Seminar.

## Accounts on the live server

The release APK uses the real Supabase project, so its accounts are separate. Nobody can read a live password, not even an administrator, because only a hash is stored. To see which accounts are activated, run this in the Supabase SQL editor. It only reads:

```sql
select u.email, p.role, u.email_confirmed_at is not null as activated, u.last_sign_in_at
from auth.users u left join public.profiles p on p.id::text = u.id::text
order by p.role, u.email;
```

If a password is forgotten, use "Forgot password?" on the login screen. For a society or faculty account, the admin can set a new one under Manage > Accounts.

**Do not use the passwords above on the live server.** They are printed here and in the code. If `dev@loopair.app`, `student@au.edu.pk`, `faculty@au.edu.pk` or `seerah@au.edu.pk` exist there, change their passwords or delete them. `supabase/01_report.sql` lists them.
