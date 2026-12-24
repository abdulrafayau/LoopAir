-- LoopAir: look before you change. This only reads. Run it in the Supabase SQL
-- editor. Every row whose `verdict` starts with FIX needs attention.

with
tables as (
  select c.relname, c.relrowsecurity from pg_class c
  where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'),
signup as (
  select p.proname, pg_get_functiondef(p.oid) src
  from pg_trigger t join pg_proc p on p.oid = t.tgfoid
  where t.tgrelid = 'auth.users'::regclass and not t.tgisinternal)
select 'Row level security: ' || relname as item,
       case when relrowsecurity then 'ok' else 'FIX: anyone signed in can read and change this table' end as verdict,
       null as detail
from tables
union all
select 'Sign-up function: ' || proname,
       -- only flag code that reads the role from what the user sends at sign-up
       case when src ~* 'raw_user_meta_data\s*->>?\s*''role'''
         then 'FIX: check the code. If the role comes from raw_user_meta_data, anyone can sign up as admin'
         else 'ok' end, src
from signup
union all
select 'Demo account: ' || u.email,
       'FIX: its password was printed in the app and README. Delete it or change the password', null
from auth.users u
where u.email in ('dev@loopair.app', 'student@au.edu.pk', 'faculty@au.edu.pk', 'seerah@au.edu.pk')
union all
select 'Administrator: ' || p.email, 'ok if you know this person', p.created_at::text
from public.profiles p where p.role::text = 'admin'
union all
select 'Account deletion: ' || conrelid::regclass || ' / ' || conname,
       case confdeltype when 'c' then 'ok' when 'n' then 'ok (link is cleared)'
         else 'FIX: this can block or survive an account deletion' end,
       pg_get_constraintdef(oid)
from pg_constraint
where contype = 'f' and confrelid in ('public.profiles'::regclass, 'auth.users'::regclass)
  and connamespace = 'public'::regnamespace
union all
select 'Policy ' || tablename || ' / ' || policyname, permissive || ' ' || cmd,
       'using ' || coalesce(qual, '-') || ' | check ' || coalesce(with_check, '-')
from pg_policies where schemaname = 'public'
order by 2, 1;
