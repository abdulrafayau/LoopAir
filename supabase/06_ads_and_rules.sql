-- LoopAir 1.4: ads, event updates, and members-only meetings.
-- Run after 02, 04 and 05. Safe to run again.
--
--  * public.ads: the admin's ads. Everyone signed in reads the running ads
--    meant for their role; only an admin writes them.
--  * announcements.event_id: a notice about one event.
--  * A society's meetings (facultyVerified) are for its members: other
--    students can neither register for them nor mark attendance.
--  * Joining: a student only asks; the society account (or an admin)
--    accepts, and is notified of each new request.

begin;

-- ------------------------------------------------------- event announcements
alter table public.announcements add column if not exists event_id text;

-- ----------------------------------------------------------------------- ads
create table if not exists public.ads (
  id          text primary key,
  title       text not null,
  body        text not null default '',
  link        text not null default '',
  cta         text not null default 'Open',
  image_url   text not null default '',
  audience    text not null default 'everyone',
  start_at    timestamptz not null,
  end_at      timestamptz not null,
  paused      boolean not null default false,
  created_by  uuid references auth.users on delete set null,
  created_at  timestamptz not null default now()
);

alter table public.ads drop constraint if exists loopair_ads_sane;
alter table public.ads add constraint loopair_ads_sane check (
  length(title) between 1 and 120
  and length(body) <= 1000
  and length(cta) between 1 and 40
  and (link = '' or link ~ '^https://[^\s]+$')
  and (image_url = '' or image_url ~ '^https://[^\s]+$')
  and audience in ('everyone', 'students', 'staff')
  and end_at > start_at
  and end_at - start_at <= interval '366 days'
);

alter table public.ads enable row level security;
revoke all on public.ads from anon;
grant select, insert, update, delete on public.ads to authenticated;
grant select, insert, update, delete on public.ads to service_role;

drop policy if exists loopair_ads_read on public.ads;
create policy loopair_ads_read on public.ads for select to authenticated using (
  loopair_private.is_admin()
  or (not paused and now() < end_at and (
        audience = 'everyone'
     or (audience = 'students' and loopair_private.my_role() = 'student')
     or (audience = 'staff' and loopair_private.my_role() in ('faculty', 'society')))));

drop policy if exists loopair_ads_write on public.ads;
create policy loopair_ads_write on public.ads for all to authenticated
  using (loopair_private.is_admin()) with check (loopair_private.is_admin());

-- ---------------------------------------------------- members-only meetings
create or replace function loopair_private.guard_meeting_member() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  m   text;
  sid text;
begin
  if auth.uid() is null or loopair_private.manages_event(new.event_id::text) then return new; end if;
  select x.mode::text, x.society_id::text into m, sid
    from public.events x where x.id::text = new.event_id::text;
  if m = 'facultyVerified' and not exists (
       select 1 from public.society_members s
       where s.society_id::text = sid and s.user_id::text = auth.uid()::text
         and s.status::text = 'member') then
    raise exception 'Only members of this society can take part in its meetings. Join the society first.'
      using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists loopair_guard_meeting_member on public.attendance_records;
create trigger loopair_guard_meeting_member before insert on public.attendance_records
  for each row execute function loopair_private.guard_meeting_member();

drop trigger if exists loopair_guard_meeting_member on public.event_registrations;
create trigger loopair_guard_meeting_member before insert on public.event_registrations
  for each row execute function loopair_private.guard_meeting_member();

revoke all on function loopair_private.guard_meeting_member() from public, anon;

-- --------------------------------------------------------- joining a society
-- A student only asks; the society's own account (or an admin) accepts.
drop policy if exists loopair_limit_accept_insert on public.society_members;
create policy loopair_limit_accept_insert on public.society_members as restrictive for insert
  to anon, authenticated with check (
    status::text = 'pending' or loopair_private.is_admin()
    or (loopair_private.my_role() = 'society' and loopair_private.manages(society_id::text)));
drop policy if exists loopair_limit_accept_update on public.society_members;
create policy loopair_limit_accept_update on public.society_members as restrictive for update
  to anon, authenticated using (true) with check (
    status::text = 'pending' or loopair_private.is_admin()
    or (loopair_private.my_role() = 'society' and loopair_private.manages(society_id::text)));

-- Tell the society account about a new request (the admins if it has none).
create or replace function loopair_private.notify_join_request() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  who text;
  soc text;
  acc text;
  r   record;
begin
  if new.status::text <> 'pending' then return new; end if;
  select p.name into who from public.profiles p where p.id::text = new.user_id::text;
  select s.short_name, s.account_user_id::text into soc, acc from public.societies s
    where s.id::text = new.society_id::text;
  if acc is not null and not exists (select 1 from public.profiles p
       where p.id::text = acc and coalesce(p.active, true)) then
    acc := null;
  end if;
  -- a missed notice must never block the request itself
  begin
  for r in select p.id::text as id from public.profiles p
           where (acc is not null and p.id::text = acc)
              or (acc is null and p.role::text = 'admin' and coalesce(p.active, true)) loop
    execute format('insert into public.notifications (id, user_id, kind, title, body, ref_id) '
                   'values (%L, %L, %L, %L, %L, %L)',
      'nt_join_' || md5(new.society_id::text || new.user_id::text || clock_timestamp()::text || r.id),
      r.id, 'membership', 'New join request',
      coalesce(who, 'A student') || ' wants to join ' || coalesce(soc, 'your society') || '.',
      new.society_id::text);
  end loop;
  exception when others then null;
  end;
  return new;
end $$;
revoke all on function loopair_private.notify_join_request() from public, anon;
drop trigger if exists loopair_notify_join_request on public.society_members;
create trigger loopair_notify_join_request after insert on public.society_members
  for each row execute function loopair_private.notify_join_request();

notify pgrst, 'reload schema';
commit;
