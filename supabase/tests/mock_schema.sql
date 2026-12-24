-- A stand-in for the live database: same columns as the app uses, with policies
-- that allow everything, so the tests show what 02_hardening.sql stops by itself.
create role anon; create role authenticated; create role service_role;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('test.uid', true), '')::uuid $$;
grant usage on schema auth, public to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;

create table profiles (id uuid primary key references auth.users, name text not null, email text not null,
  role text not null default 'student', reg_no text, department text default '', society_id text,
  active boolean default true, created_at timestamptz default now(), saved_event_ids text[] default '{}');
create table societies (id text primary key, name text, short_name text, category text, description text,
  logo_asset text, color_value bigint, focal_faculty_id uuid, account_user_id uuid, founded_year int,
  contact_email text, status text default 'active');
create table society_members (society_id text references societies on delete cascade, user_id uuid, status text,
  primary key (society_id, user_id));
create table events (id text primary key, society_id text references societies on delete cascade, title text,
  description text, kind text, mode text, venue text, lat double precision, lng double precision,
  radius_meters int, start_at timestamptz, end_at timestamptz, created_by uuid, check_in_open boolean,
  secret text not null, capacity int, status text, advisor_name text);
create table event_registrations (event_id text references events on delete cascade, user_id uuid,
  primary key (event_id, user_id));
create table attendance_records (id text primary key, event_id text references events on delete cascade,
  user_id uuid, check_in_at timestamptz, check_in_loc jsonb, check_in_method text, check_out_at timestamptz,
  check_out_loc jsonb, status text, flags text[] default '{}', reviewed_by uuid, reviewed_at timestamptz,
  note text, slip_code text, unique (event_id, user_id));
create table society_requests (id text primary key, name text, short_name text, category text, mission text,
  activities text, president_name text, president_reg_no text, proposed_advisor text, contact_email text,
  founding_members int, submitted_by uuid, submitted_at timestamptz default now(), status text,
  admin_note text, publish_on_approval boolean);
create table lost_items (id text primary key, type text, title text, description text, category text,
  location text, date timestamptz, posted_by uuid, contact text, status text, created_at timestamptz default now());
create table announcements (id text primary key, society_id text, title text, body text, author_id uuid,
  created_at timestamptz default now(), pinned boolean);
create table event_feedback (id text primary key, event_id text, user_id uuid, rating int, comment text,
  created_at timestamptz default now(), unique (event_id, user_id));
create table notifications (id text primary key, user_id uuid, kind text, title text, body text,
  created_at timestamptz default now(), read boolean default false, ref_id text);
create table audit_entries (id bigserial primary key, at timestamptz, actor_id uuid, action text);
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy open on %I for all to authenticated using (true) with check (true)', t);
    execute format('grant all on %I to authenticated', t);
  end loop; end $$;
grant usage on all sequences in schema public to authenticated;

insert into auth.users select ('00000000-0000-0000-0000-00000000000' || n)::uuid, n || '@au.edu.pk' from generate_series(1,7) n;
insert into societies (id, name, short_name) values ('s1','One','ONE'), ('s2','Two','TWO');
insert into profiles (id, name, email, role, society_id, active) values
 ('00000000-0000-0000-0000-000000000001','Ali','1@au.edu.pk','student',null,true),
 ('00000000-0000-0000-0000-000000000002','Sara','2@au.edu.pk','student',null,true),
 ('00000000-0000-0000-0000-000000000003','Focal','3@au.edu.pk','faculty','s1',true),
 ('00000000-0000-0000-0000-000000000004','Other','4@au.edu.pk','faculty','s2',true),
 ('00000000-0000-0000-0000-000000000005','SocAcc','5@au.edu.pk','society','s1',true),
 ('00000000-0000-0000-0000-000000000006','Admin','6@au.edu.pk','admin',null,true),
 ('00000000-0000-0000-0000-000000000007','Gone','7@au.edu.pk','student',null,false);
insert into events select id, 's1', id, 'd', 'seminar', mode, 'Hall', 33.7, 73.0, 150, now() + a, now() + b, null, open, 'oldsecret', cap, 'published', null
 from (values ('live','checkInOut',interval '-1 hour',interval '1 hour',true,0), ('closed','checkInOut',interval '3 hours',interval '4 hours',false,1),
  ('meet','facultyVerified',interval '-1 hour',interval '1 hour',true,0), ('live2','checkInOut',interval '-1 hour',interval '1 hour',true,0)) v(id,mode,a,b,open,cap);
