-- LoopAir accounts made by the administrator. Run after 02_hardening.sql.
-- Safe to run again.
--
-- The app first uses these database functions to create, change and delete
-- accounts, and only falls back to the `admin-users` edge function when they
-- are missing. Everything here checks that the caller is an administrator.

begin;

create extension if not exists pgcrypto with schema extensions;

do $$ begin
  if to_regprocedure('loopair_private.is_admin()') is null then
    raise exception 'Run 02_hardening.sql first, then this file. Nothing was changed.';
  end if;
end $$;

create or replace function loopair_private.must_be_admin() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not loopair_private.is_admin() then
    raise exception 'Only an administrator can manage accounts' using errcode = '42501';
  end if;
end $$;

create or replace function loopair_private.check_password(p text) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if p is null or length(p) < 8 or p !~ '[A-Z]' or p !~ '[a-z]' or p !~ '[0-9]' then
    raise exception 'The password needs 8 characters, an upper and a lower case letter and a number';
  end if;
end $$;

-- Writes the profile row, whatever types the columns have.
create or replace function loopair_private.put_profile(
  p_id uuid, p_name text, p_email text, p_role text, p_reg_no text,
  p_department text, p_society text, p_active boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p_role not in ('student', 'faculty', 'society', 'admin') then raise exception 'Unknown account type'; end if;
  if p_society is not null and not exists (select 1 from public.societies s where s.id::text = p_society) then
    raise exception 'That society does not exist';
  end if;
  execute format(
    'insert into public.profiles (id, name, email, role, reg_no, department, society_id, active)
     values (%L, %L, %L, %L, %L, %L, %L, %L)
     on conflict (id) do update set name = excluded.name, email = excluded.email, role = excluded.role,
       reg_no = excluded.reg_no, department = excluded.department, society_id = excluded.society_id,
       active = excluded.active',
    p_id, p_name, p_email, p_role, nullif(trim(coalesce(p_reg_no, '')), ''),
    coalesce(p_department, ''), p_society, coalesce(p_active, true));
end $$;

-- --------------------------------------------------------------- create
create or replace function public.admin_create_account(
  p_email text, p_password text, p_name text, p_role text,
  p_reg_no text default null, p_department text default '', p_society text default null,
  p_active boolean default true) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  uid uuid := gen_random_uuid();
  em text := lower(trim(coalesce(p_email, '')));
  cols text := ''; vals text := ''; c text;
begin
  perform loopair_private.must_be_admin();
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter a name'; end if;
  perform loopair_private.check_password(p_password);
  if exists (select 1 from auth.users u where lower(u.email) = em) then
    raise exception 'A user with this email address has already been registered' using errcode = '23505';
  end if;

  -- Supabase Auth reads these as text and fails on null, so fill the ones this
  -- version of Auth has.
  for c in select column_name from information_schema.columns
           where table_schema = 'auth' and table_name = 'users' and data_type in ('character varying', 'text')
             and column_name in ('confirmation_token', 'recovery_token', 'email_change_token_new',
                                 'email_change_token_current', 'email_change', 'phone_change',
                                 'phone_change_token', 'reauthentication_token') loop
    cols := cols || ', ' || quote_ident(c);
    vals := vals || ', ''''';
  end loop;
  execute format(
    'insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at%s)
     values (%L, %L, ''authenticated'', ''authenticated'', %L, extensions.crypt(%L, extensions.gen_salt(''bf'')), now(),
       %L, %L, now(), now()%s)',
    cols, '00000000-0000-0000-0000-000000000000', uid, em, p_password,
    -- role in app metadata (which only the server sets): the sign-up trigger then
    -- makes the right profile and skips its rule that self sign-ups use @au.edu.pk
    jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'), 'role', p_role)
      || case when p_society is null then '{}'::jsonb else jsonb_build_object('society_id', p_society) end,
    jsonb_build_object('name', trim(p_name)), vals);
  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (gen_random_uuid(), uid, uid::text,
            jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true),
            'email', now(), now(), now());

  -- the sign-up trigger may already have made a student profile: this replaces it
  perform set_config('loopair.claim', '1', true);
  perform loopair_private.put_profile(uid, trim(p_name), em, p_role, p_reg_no, p_department, p_society, p_active);
  perform set_config('loopair.claim', '', true);
  return jsonb_build_object('id', uid);
end $$;

-- --------------------------------------------------------------- change
create or replace function public.admin_update_account(
  p_id uuid, p_email text, p_name text, p_role text,
  p_reg_no text default null, p_department text default '', p_society text default null,
  p_active boolean default true, p_password text default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare em text := lower(trim(coalesce(p_email, '')));
begin
  perform loopair_private.must_be_admin();
  if not exists (select 1 from auth.users u where u.id = p_id) then raise exception 'This account no longer exists'; end if;
  if p_id = auth.uid() and (p_role <> 'admin' or not coalesce(p_active, true)) then
    raise exception 'You cannot take away your own administrator access';
  end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email address'; end if;
  if exists (select 1 from auth.users u where lower(u.email) = em and u.id <> p_id) then
    raise exception 'That email is already in use' using errcode = '23505';
  end if;
  update auth.users set email = em, updated_at = now() where id = p_id and lower(email) <> em;
  update auth.identities set identity_data = identity_data || jsonb_build_object('email', em)
    where user_id = p_id and provider = 'email';
  if nullif(p_password, '') is not null then
    perform loopair_private.check_password(p_password);
    update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
      updated_at = now() where id = p_id;
  end if;
  perform loopair_private.put_profile(p_id, trim(p_name), em, p_role, p_reg_no, p_department, p_society, p_active);
  return jsonb_build_object('id', p_id);
end $$;

-- --------------------------------------------------------------- delete
create or replace function public.admin_delete_account(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform loopair_private.must_be_admin();
  if p_id = auth.uid() then raise exception 'You cannot delete your own account here'; end if;
  update public.societies set focal_faculty_id = null where focal_faculty_id::text = p_id::text;
  update public.societies set account_user_id = null where account_user_id::text = p_id::text;
  delete from public.profiles where id = p_id;
  delete from auth.users where id = p_id;
  return jsonb_build_object('id', p_id);
end $$;

-- The `admin-users` and `delete-own-account` edge functions use the service
-- role. On this project it had lost its table rights ("permission denied for
-- table profiles"), so every account change failed. The service role only
-- exists on the server and is meant to have these rights.
grant usage on schema public to service_role;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;

revoke all on function loopair_private.must_be_admin(), loopair_private.check_password(text),
  loopair_private.put_profile(uuid, text, text, text, text, text, text, boolean) from public, anon, authenticated;
revoke all on function
  public.admin_create_account(text, text, text, text, text, text, text, boolean),
  public.admin_update_account(uuid, text, text, text, text, text, text, boolean, text),
  public.admin_delete_account(uuid) from public, anon;
grant execute on function
  public.admin_create_account(text, text, text, text, text, text, text, boolean),
  public.admin_update_account(uuid, text, text, text, text, text, text, boolean, text),
  public.admin_delete_account(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
