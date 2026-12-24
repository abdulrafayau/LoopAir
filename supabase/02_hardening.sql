-- LoopAir server-side rules. Run in the Supabase SQL editor, after 01_report.sql.
-- Safe to run again. It only adds limits: no table, row or existing policy is removed.
--
-- Why: the app already checks these rules, but anyone with an account can skip
-- the app and call the API directly. After this, the database checks them too.

begin;

create schema if not exists loopair_private;
grant usage on schema loopair_private to authenticated;

-- ------------------------------------------------------------- who is asking
-- null when signed out, deactivated or deleted
create or replace function loopair_private.my_role() returns text
language sql stable security definer set search_path = '' as $$
  select p.role::text from public.profiles p
  where p.id::text = auth.uid()::text and coalesce(p.active, true)
$$;

create or replace function loopair_private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(loopair_private.my_role() = 'admin', false)
$$;

create or replace function loopair_private.is_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(loopair_private.my_role() in ('admin', 'faculty', 'society'), false)
$$;

-- admin, or the faculty member / society account of that society
create or replace function loopair_private.manages(p_society text) returns boolean
language sql stable security definer set search_path = '' as $$
  select loopair_private.is_admin() or exists (
    select 1 from public.profiles p
    where p.id::text = auth.uid()::text and coalesce(p.active, true)
      and p.role::text in ('faculty', 'society')
      and p.society_id::text = p_society)
$$;

create or replace function loopair_private.manages_event(p_event text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select loopair_private.manages(e.society_id::text)
                   from public.events e where e.id::text = p_event), false)
$$;

-- only the focal person (or admin) decides attendance, not the society account
create or replace function loopair_private.verifies_event(p_event text) returns boolean
language sql stable security definer set search_path = '' as $$
  select loopair_private.manages_event(p_event)
     and coalesce(loopair_private.my_role() in ('admin', 'faculty'), false)
$$;

create or replace function loopair_private.attended(p_event text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.attendance_records a
                 where a.event_id::text = p_event and a.user_id::text = auth.uid()::text)
$$;

-- -------------------------------------------------- check-in secrets (QR codes)
create table if not exists public.event_secrets (
  event_id text primary key,
  secret   text not null
);
alter table public.event_secrets enable row level security;
revoke all on public.event_secrets from anon, authenticated;
grant select on public.event_secrets to authenticated;
drop policy if exists loopair_secret_read on public.event_secrets;
create policy loopair_secret_read on public.event_secrets for select to authenticated
  using (loopair_private.manages_event(event_id));

-- events.secret stays as an empty column; the real value moves to event_secrets
create or replace function loopair_private.hide_event_secret() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(new.secret, '') <> '' then
    insert into public.event_secrets values (new.id::text, new.secret)
      on conflict (event_id) do update set secret = excluded.secret;
  else
    insert into public.event_secrets
      values (new.id::text, replace(gen_random_uuid()::text, '-', ''))
      on conflict (event_id) do nothing;
  end if;
  new.secret := '';
  return new;
end $$;
drop trigger if exists loopair_hide_secret on public.events;
create trigger loopair_hide_secret before insert or update on public.events
  for each row execute function loopair_private.hide_event_secret();

create or replace function loopair_private.drop_event_secret() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.event_secrets where event_id = old.id::text;
  return null;
end $$;
drop trigger if exists loopair_drop_secret on public.events;
create trigger loopair_drop_secret after delete on public.events
  for each row execute function loopair_private.drop_event_secret();

-- Every secret so far was readable by students, so replace them all.
update public.events set secret = replace(gen_random_uuid()::text, '-', '')
  where coalesce(secret, '') <> '';
update public.events e set secret = ''
  where not exists (select 1 from public.event_secrets s where s.event_id = e.id::text);

-- Same 6-digit code as CheckInToken.code in lib/services/location_service.dart
create or replace function loopair_private.check_in_code(p_event text, p_secret text, p_window bigint)
returns text language plpgsql immutable set search_path = '' as $$
declare
  h bigint := 2166136261;
  s text := p_secret || ':' || p_event || ':' || p_window::text;
begin
  for i in 1..length(s) loop
    h := ((h # ascii(substr(s, i, 1))) * 16777619) % 4294967296;
  end loop;
  return lpad((h % 1000000)::text, 6, '0');
end $$;

-- ------------------------------------------------------------------ attendance
alter table public.attendance_records add column if not exists check_in_token text;

create or replace function loopair_private.location_flags(e public.events, loc jsonb)
returns text[] language plpgsql stable set search_path = '' as $$
declare
  d double precision;
  la double precision := (loc->>'lat')::double precision;
  lo double precision := (loc->>'lng')::double precision;
begin
  if la is null or lo is null then return array['No location']; end if;
  if coalesce((loc->>'mocked')::boolean, false) then return array['Fake GPS app detected']; end if;
  d := 2 * 6371000 * asin(least(1, sqrt(
         sin(radians(la - e.lat) / 2) ^ 2
         + cos(radians(e.lat)) * cos(radians(la)) * sin(radians(lo - e.lng) / 2) ^ 2)));
  if d > coalesce(e.radius_meters, 150) then
    return array['Outside venue (' || case when d >= 1000
      then round((d / 1000)::numeric, 1)::text || ' km' else round(d)::text || ' m' end || ' away)'];
  end if;
  return array[]::text[];
end $$;

create or replace function loopair_private.guard_attendance() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  me     text := auth.uid()::text;
  e      public.events;
  code   text;
  w      bigint;
  late   interval;
  found_flags text[];
begin
  if me is null then return new; end if;            -- SQL editor, edge functions

  if tg_op = 'INSERT' then
    select * into e from public.events x where x.id::text = new.event_id::text;
    if e is null then raise exception 'This event was removed'; end if;

    if loopair_private.verifies_event(new.event_id::text) then
      new.reviewed_by := auth.uid();
      new.reviewed_at := now();
      new.check_in_token := null;
      return new;
    end if;
    if new.user_id::text is distinct from me
       or loopair_private.my_role() is distinct from 'student' then
      raise exception 'You can only check yourself in' using errcode = '42501';
    end if;

    late := now() - new.check_in_at;
    if late < interval '-1 minute' then
      new.check_in_at := now();
      late := interval '0';
    end if;
    if late > interval '12 hours' then raise exception 'This check-in is too old to accept'; end if;
    if e.status::text <> 'published' then raise exception 'This event was cancelled'; end if;
    -- a late one was made offline; the organiser may have closed check-in since
    if not coalesce(e.check_in_open, false) and late <= interval '1 minute' then
      raise exception 'Check-in is not open';
    end if;
    if new.check_in_at not between e.start_at - interval '30 minutes' and e.end_at + interval '30 minutes' then
      raise exception 'Check-in is only available during the event window';
    end if;
    if exists (select 1 from public.attendance_records a join public.events x on x.id = a.event_id
               where a.user_id::text = me and a.event_id::text <> new.event_id::text
                 and a.check_out_at is null and x.mode::text = 'checkInOut'
                 and x.status::text = 'published'
                 and new.check_in_at between x.start_at - interval '30 minutes' and x.end_at + interval '30 minutes') then
      raise exception 'You are still checked in to another event. Leave it first.';
    end if;

    found_flags := loopair_private.location_flags(e, to_jsonb(new.check_in_loc));
    if new.check_in_method::text in ('qr', 'code') then
      select secret into code from public.event_secrets s where s.event_id = e.id::text;
      w := floor(extract(epoch from new.check_in_at) / 20);
      if new.check_in_token is null or code is null or new.check_in_token not in (
           loopair_private.check_in_code(e.id::text, code, w),
           loopair_private.check_in_code(e.id::text, code, w - 1),
           loopair_private.check_in_code(e.id::text, code, w + 1)) then
        raise exception 'This code has expired. Scan the current QR on the screen.';
      end if;
    elsif new.check_in_method::text = 'marked' and e.mode::text <> 'facultyVerified' then
      raise exception 'Use the QR or Check in button for this event';
    elsif new.check_in_method::text not in ('app', 'marked') then
      raise exception 'You cannot add attendance by hand' using errcode = '42501';
    end if;
    if late > interval '1 minute' then
      found_flags := found_flags || ('Sent ' || ceil(extract(epoch from late) / 60)::text || ' min late');
    end if;

    new.status := case
      when e.mode::text = 'facultyVerified' or late > interval '1 minute'
        or (new.check_in_method::text = 'app' and cardinality(found_flags) > 0)
      then 'pending' else 'recorded' end;
    new.flags := to_jsonb(found_flags);
    new.reviewed_by := null;
    new.reviewed_at := null;
    new.note := null;
    new.check_in_token := null;
    new.check_out_at := null;
    new.check_out_loc := null;
    return new;
  end if;

  -- UPDATE ------------------------------------------------------------------
  if loopair_private.is_admin() then
    if new.check_out_at < new.check_in_at then
      raise exception 'Leaving time cannot be before arrival';
    end if;
    return new;
  end if;

  new.id := old.id;
  new.event_id := old.event_id;
  new.user_id := old.user_id;
  new.check_in_at := old.check_in_at;
  new.check_in_loc := old.check_in_loc;
  new.check_in_method := old.check_in_method;
  new.slip_code := old.slip_code;
  new.check_in_token := null;

  if loopair_private.verifies_event(old.event_id::text) then   -- focal person decides
    new.check_out_at := old.check_out_at;
    new.check_out_loc := old.check_out_loc;
    new.flags := old.flags;
    new.reviewed_by := auth.uid();
    new.reviewed_at := now();
    return new;
  end if;

  if old.user_id::text = me then                               -- student leaves
    -- a phone may resend after losing the reply: keep the first departure
    if old.check_out_at is not null then return old; end if;
    if new.check_out_at is null then raise exception 'Nothing to change'; end if;
    if new.check_out_at > now() + interval '1 minute' then new.check_out_at := now(); end if;
    if new.check_out_at < old.check_in_at then
      raise exception 'Leaving time cannot be before arrival';
    end if;
    -- the phone may add flags ("Left early") but never drop one
    select to_jsonb(array_agg(distinct f)) into new.flags from (
      select jsonb_array_elements_text(to_jsonb(old.flags)) f
      union select jsonb_array_elements_text(to_jsonb(new.flags))) t;
    new.flags := coalesce(new.flags, to_jsonb(array[]::text[]));
    new.status := old.status;
    new.reviewed_by := old.reviewed_by;
    new.reviewed_at := old.reviewed_at;
    new.note := old.note;
    return new;
  end if;
  raise exception 'You cannot change this record' using errcode = '42501';
end $$;

-- `flags` and `status` may be text[]/jsonb and text/enum: fit the function to the table.
do $fit$
declare
  src text := pg_get_functiondef('loopair_private.guard_attendance()'::regprocedure);
  fl text; st text;
begin
  select format_type(atttypid, null) into fl from pg_attribute
    where attrelid = 'public.attendance_records'::regclass and attname = 'flags';
  select format_type(atttypid, null) into st from pg_attribute
    where attrelid = 'public.attendance_records'::regclass and attname = 'status';
  if fl = 'text[]' then
    src := replace(src, 'new.flags := to_jsonb(found_flags)', 'new.flags := found_flags');
    src := replace(src, 'select to_jsonb(array_agg(distinct f))', 'select array_agg(distinct f)');
    src := replace(src, 'to_jsonb(array[]::text[])', 'array[]::text[]');
  elsif fl not in ('jsonb') then
    raise exception 'attendance_records.flags has type %, expected text[] or jsonb', fl;
  end if;
  src := replace(src, 'new.status := case', 'new.status := (case');
  src := replace(src, 'then ''pending'' else ''recorded'' end;',
                      'then ''pending'' else ''recorded'' end)::' || st || ';');
  execute src;
end $fit$;

drop trigger if exists loopair_guard_attendance on public.attendance_records;
create trigger loopair_guard_attendance before insert or update on public.attendance_records
  for each row execute function loopair_private.guard_attendance();

-- -------------------------------------------------------------------- profiles
-- Nobody can make themselves admin, change society or reactivate themselves.
create or replace function loopair_private.guard_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or loopair_private.is_admin() then return new; end if;
  -- set only inside claim_guardian_key() in 04_guardian_keys.sql
  if current_setting('loopair.claim', true) = '1' then return new; end if;
  if (new.id, new.role, new.active, new.society_id, new.email, new.reg_no)
     is distinct from (old.id, old.role, old.active, old.society_id, old.email, old.reg_no) then
    raise exception 'Only an administrator can change that' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists loopair_guard_profile on public.profiles;
create trigger loopair_guard_profile before update on public.profiles
  for each row execute function loopair_private.guard_profile();

-- ------------------------------------------------------------------- societies
create or replace function loopair_private.guard_society() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or loopair_private.is_admin() then return new; end if;
  -- set only inside claim_guardian_key() in 04_guardian_keys.sql
  if current_setting('loopair.claim', true) = '1' then return new; end if;
  if (new.id, new.status, new.focal_faculty_id, new.account_user_id)
     is distinct from (old.id, old.status, old.focal_faculty_id, old.account_user_id) then
    raise exception 'Only an administrator can change that' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists loopair_guard_society on public.societies;
create trigger loopair_guard_society before update on public.societies
  for each row execute function loopair_private.guard_society();

-- --------------------------------------------------------------- registrations
-- Seats are counted under a lock, so two people cannot take the last one.
create or replace function loopair_private.guard_registration() returns trigger
language plpgsql security definer set search_path = '' as $$
declare e public.events;
begin
  if auth.uid() is null then return new; end if;
  if exists (select 1 from public.event_registrations r
             where r.event_id = new.event_id and r.user_id = new.user_id) then return new; end if;
  select * into e from public.events x where x.id = new.event_id for update;
  if e.status::text = 'cancelled' then raise exception 'This event was cancelled'; end if;
  if loopair_private.attended(new.event_id::text) then return new; end if;   -- walked in
  if now() > e.end_at + interval '30 minutes' then raise exception 'This event has already ended'; end if;
  if coalesce(e.capacity, 0) > 0 and
     (select count(*) from public.event_registrations r where r.event_id = new.event_id) >= e.capacity then
    raise exception 'This event is full (% seats)', e.capacity;
  end if;
  return new;
end $$;
drop trigger if exists loopair_guard_registration on public.event_registrations;
create trigger loopair_guard_registration before insert on public.event_registrations
  for each row execute function loopair_private.guard_registration();

-- -------------------------------------------------------------------- policies
-- RESTRICTIVE policies are limits on top of the existing ones. They can only
-- take access away, never grant it.
do $p$
declare r record;
begin
  for r in select * from (values
    -- table, command, rule (USING and/or WITH CHECK as the command allows)
    ('profiles','select','id::text = auth.uid()::text or role::text <> ''student'' or loopair_private.is_staff()'),
    ('profiles','insert','loopair_private.is_admin()'),
    ('profiles','update','id::text = auth.uid()::text or loopair_private.is_admin()'),
    ('profiles','delete','loopair_private.is_admin()'),
    ('societies','insert','loopair_private.is_admin()'),
    ('societies','update','loopair_private.manages(id::text)'),
    ('societies','delete','loopair_private.is_admin()'),
    ('society_members','insert','loopair_private.manages(society_id::text) or (user_id::text = auth.uid()::text and status::text = ''pending'')'),
    ('society_members','update','loopair_private.manages(society_id::text) or (user_id::text = auth.uid()::text and status::text = ''pending'')'),
    ('society_members','delete','loopair_private.manages(society_id::text) or user_id::text = auth.uid()::text'),
    ('events','insert','loopair_private.manages(society_id::text)'),
    ('events','update','loopair_private.manages(society_id::text)'),
    ('events','delete','loopair_private.manages(society_id::text)'),
    ('event_registrations','insert','user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text)'),
    ('event_registrations','update','user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text)'),
    ('event_registrations','delete','user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text)'),
    ('attendance_records','select','user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text)'),
    ('attendance_records','insert','user_id::text = auth.uid()::text or loopair_private.verifies_event(event_id::text)'),
    ('attendance_records','update','user_id::text = auth.uid()::text or loopair_private.verifies_event(event_id::text)'),
    ('attendance_records','delete','loopair_private.is_admin()'),
    ('event_feedback','insert','user_id::text = auth.uid()::text and loopair_private.attended(event_id::text)'),
    ('event_feedback','update','user_id::text = auth.uid()::text and loopair_private.attended(event_id::text)'),
    ('event_feedback','delete','user_id::text = auth.uid()::text or loopair_private.is_admin()'),
    ('society_requests','select','submitted_by::text = auth.uid()::text or loopair_private.is_admin()'),
    ('society_requests','insert','submitted_by::text = auth.uid()::text and status::text = ''pending'' and loopair_private.my_role() is not null'),
    ('society_requests','update','loopair_private.is_admin()'),
    ('society_requests','delete','loopair_private.is_admin()'),
    ('lost_items','insert','(posted_by::text = auth.uid()::text and loopair_private.my_role() is not null) or loopair_private.is_admin()'),
    ('lost_items','update','posted_by::text = auth.uid()::text or loopair_private.is_admin()'),
    ('lost_items','delete','posted_by::text = auth.uid()::text or loopair_private.is_admin()'),
    ('announcements','insert','loopair_private.is_admin() or (society_id is not null and loopair_private.manages(society_id::text))'),
    ('announcements','update','loopair_private.is_admin() or (society_id is not null and loopair_private.manages(society_id::text))'),
    ('announcements','delete','loopair_private.is_admin() or (society_id is not null and loopair_private.manages(society_id::text))'),
    ('notifications','select','user_id::text = auth.uid()::text'),
    ('notifications','insert','user_id::text = auth.uid()::text or loopair_private.is_staff()'),
    ('notifications','update','user_id::text = auth.uid()::text'),
    ('notifications','delete','user_id::text = auth.uid()::text'),
    ('audit_entries','select','loopair_private.is_admin()'),
    ('audit_entries','insert','actor_id::text = auth.uid()::text'),
    ('audit_entries','update','false'),
    ('audit_entries','delete','false')
  ) v(tbl, cmd, rule) loop
    execute format('drop policy if exists %I on public.%I', 'loopair_limit_' || r.cmd, r.tbl);
    execute format('create policy %I on public.%I as restrictive for %s to anon, authenticated %s',
      'loopair_limit_' || r.cmd, r.tbl, r.cmd,
      case r.cmd when 'insert' then format('with check (%s)', r.rule)
                 when 'update' then format('using (%s) with check (%s)', r.rule, r.rule)
                 else format('using (%s)', r.rule) end);
  end loop;
end $p$;

-- Oversized or nonsense input (existing rows are not checked)
do $c$
declare r record;
begin
  for r in select * from (values
    ('event_feedback','rating between 1 and 5 and length(coalesce(comment, '''')) <= 2000'),
    ('lost_items','length(title) <= 200 and length(description) <= 4000 and length(contact) <= 200'),
    ('announcements','length(title) <= 200 and length(body) <= 8000'),
    ('society_requests','length(name) <= 200 and length(mission) <= 6000 and length(activities) <= 6000'),
    ('events','length(title) <= 200 and length(description) <= 8000 and end_at > start_at and coalesce(capacity, 0) >= 0')
  ) v(tbl, rule) loop
    execute format('alter table public.%I drop constraint if exists loopair_sane', r.tbl);
    execute format('alter table public.%I add constraint loopair_sane check (%s) not valid', r.tbl, r.rule);
  end loop;
end $c$;

revoke all on all functions in schema loopair_private from public, anon;
grant execute on function
  loopair_private.my_role(), loopair_private.is_admin(), loopair_private.is_staff(),
  loopair_private.manages(text), loopair_private.manages_event(text),
  loopair_private.verifies_event(text), loopair_private.attended(text) to authenticated;

-- Policies only work when row level security is on. Stop here if it is off.
do $r$
declare t text;
begin
  select string_agg(c.relname, ', ') into t from pg_class c
  where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and not c.relrowsecurity
    and c.relname in ('profiles','societies','society_members','events','event_registrations',
      'attendance_records','event_feedback','society_requests','lost_items','announcements',
      'notifications','audit_entries');
  if t is not null then
    raise exception 'Row level security is OFF on: %. Nothing was changed. Send this message to your developer.', t;
  end if;
end $r$;

notify pgrst, 'reload schema';
commit;
