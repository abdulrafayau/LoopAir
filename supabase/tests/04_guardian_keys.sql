-- LoopAir guardian keys. Run after 02_hardening.sql. Safe to run again.
--
-- Every society has two posts: its faculty focal person and its society account.
-- A free post has one key. It works once, for 24 hours, then a new one replaces it.
--   focal person key:    the society account and the administrator can see it
--   society account key: only the administrator can see it
-- Administrators are never made with a key.

begin;

do $$ begin
  if to_regprocedure('loopair_private.guard_profile()') is null
     or pg_get_functiondef(to_regprocedure('loopair_private.guard_profile()')) not like '%loopair.claim%' then
    raise exception 'Run the current 02_hardening.sql first, then this file. Nothing was changed.';
  end if;
end $$;

create table if not exists loopair_private.guardian_keys (
  society_id text not null,
  kind       text not null check (kind in ('faculty', 'society')),
  code       text not null unique,
  expires_at timestamptz not null,
  primary key (society_id, kind)
);
revoke all on loopair_private.guardian_keys from public, anon, authenticated;

-- 8 characters, without the ones people mix up (0/O, 1/I/L)
create or replace function loopair_private.new_guardian_code() returns text
language plpgsql volatile set search_path = '' as $$
declare
  a constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  b bytea := decode(md5(gen_random_uuid()::text || gen_random_uuid()::text), 'hex');
  r text := '';
begin
  for i in 0..7 loop
    r := r || substr(a, 1 + get_byte(b, i) % length(a), 1);
  end loop;
  return r;
end $$;

create or replace function loopair_private.clean_code(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(upper(coalesce(p, '')), '[^A-Z0-9]', '', 'g')
$$;

-- who holds the post now (null when it is free)
create or replace function loopair_private.post_holder(p_society text, p_kind text) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select p.name from public.societies s join public.profiles p
       on p.id::text = case p_kind when 'faculty' then s.focal_faculty_id::text else s.account_user_id::text end
     where s.id::text = p_society),
    (select p.name from public.profiles p
     where p.society_id::text = p_society and p.role::text = p_kind and coalesce(p.active, true) limit 1))
$$;

-- ------------------------------------------------------------ today's key
create or replace function public.guardian_key(p_society text, p_kind text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare k loopair_private.guardian_keys; holder text;
begin
  if p_kind is null or p_kind not in ('faculty', 'society') then raise exception 'Unknown key type'; end if;
  if not (loopair_private.is_admin()
          or (p_kind = 'faculty' and coalesce(loopair_private.my_role() = 'society', false)
              and loopair_private.manages(p_society))) then
    raise exception 'You do not have permission to do that' using errcode = '42501';
  end if;
  perform 1 from public.societies s where s.id::text = p_society for update;
  if not found then raise exception 'This society no longer exists'; end if;

  holder := loopair_private.post_holder(p_society, p_kind);
  if holder is not null then
    delete from loopair_private.guardian_keys g where g.society_id = p_society and g.kind = p_kind;
    return jsonb_build_object('holder', holder);
  end if;

  select * into k from loopair_private.guardian_keys g
    where g.society_id = p_society and g.kind = p_kind and g.expires_at > now();
  if not found then
    insert into loopair_private.guardian_keys
      values (p_society, p_kind, loopair_private.new_guardian_code(), now() + interval '24 hours')
      on conflict (society_id, kind) do update set code = excluded.code, expires_at = excluded.expires_at
      returning * into k;
  end if;
  return jsonb_build_object('code', k.code, 'expires_at', k.expires_at);
end $$;

-- ------------------------------------------- what a key is for (before sign-up)
create or replace function public.check_guardian_key(p_code text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('society', s.name, 'kind', g.kind)
  from loopair_private.guardian_keys g join public.societies s on s.id::text = g.society_id
  where g.code = loopair_private.clean_code(p_code) and g.expires_at > now()
    and loopair_private.post_holder(g.society_id, g.kind) is null
$$;

-- ------------------------------------------------------------------ use a key
create or replace function public.claim_guardian_key(p_code text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  me text := auth.uid()::text;
  k loopair_private.guardian_keys;
  who text; soc text; r record;
begin
  if loopair_private.my_role() is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;
  -- A fresh student account, or a focal person / society account that the
  -- admin made without linking it to a society yet.
  if not (
       (loopair_private.my_role() = 'student'
        and not exists (select 1 from public.attendance_records a where a.user_id::text = me))
    or (loopair_private.my_role() in ('faculty', 'society')
        and exists (select 1 from public.profiles p where p.id::text = me and p.society_id is null))) then
    raise exception 'This account is already in use. Create a new account for the key.';
  end if;
  select * into k from loopair_private.guardian_keys g
    where g.code = loopair_private.clean_code(p_code) and g.expires_at > now();
  if not found then raise exception 'This key is wrong, used or expired. Ask for a new one.'; end if;
  if loopair_private.my_role() <> 'student' and loopair_private.my_role() <> k.kind then
    raise exception 'This key is for a % account, not this one.',
      case k.kind when 'faculty' then 'focal person' else 'society' end;
  end if;

  -- Two people with the same key: the second waits here, then finds it gone.
  select s.name into soc from public.societies s where s.id::text = k.society_id for update;
  if not exists (select 1 from loopair_private.guardian_keys g where g.code = k.code)
     or loopair_private.post_holder(k.society_id, k.kind) is not null then
    raise exception 'This key was already used.';
  end if;
  delete from loopair_private.guardian_keys g where g.code = k.code;

  perform set_config('loopair.claim', '1', true);      -- lets the guards pass this one change
  execute format('update public.profiles set role = %L, society_id = %L where id::text = %L',
                 k.kind, k.society_id, me);
  execute format('update public.societies set %I = %L where id::text = %L',
                 case k.kind when 'faculty' then 'focal_faculty_id' else 'account_user_id' end, me, k.society_id);
  perform set_config('loopair.claim', '', true);

  select p.name into who from public.profiles p where p.id::text = me;
  execute format('insert into public.audit_entries (at, actor_id, action) values (now(), %L, %L)', me,
    format('%s became the %s of %s with a guardian key', who,
           case k.kind when 'faculty' then 'focal person' else 'society account' end, soc));
  -- Tell the administrators. Not worth failing the sign-up over.
  begin
    for r in select p.id::text as id from public.profiles p where p.role::text = 'admin' loop
      execute format('insert into public.notifications (id, user_id, kind, title, body, created_at, read)
                      values (%L, %L, ''system'', %L, %L, now(), false)', gen_random_uuid()::text, r.id,
        case k.kind when 'faculty' then 'New focal person' else 'New society account' end,
        format('%s joined %s with a guardian key. Remove the account under Accounts if this is wrong.', who, soc));
    end loop;
  exception when others then null;
  end;
  return jsonb_build_object('society', soc, 'kind', k.kind);
end $$;

-- ------------------------------------------------- 6 and 7 digit roll numbers
-- Only acts if the table has a rule that accepts exactly six digits.
do $$
declare r record;
begin
  for r in select conname from pg_constraint
           where conrelid = 'public.profiles'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) ~ 'reg_no' and pg_get_constraintdef(oid) ~ '(\{6\}|= 6)' loop
    execute format('alter table public.profiles drop constraint %I', r.conname);
    execute 'alter table public.profiles add constraint loopair_reg_no check (reg_no is null or reg_no ~ ''^[0-9]{6,7}$'') not valid';
  end loop;
end $$;

revoke all on function loopair_private.new_guardian_code(), loopair_private.clean_code(text),
  loopair_private.post_holder(text, text) from public, anon, authenticated;
revoke all on function public.guardian_key(text, text), public.claim_guardian_key(text),
  public.check_guardian_key(text) from public, anon, authenticated;
grant execute on function public.guardian_key(text, text), public.claim_guardian_key(text) to authenticated;
grant execute on function public.check_guardian_key(text) to anon, authenticated;

notify pgrst, 'reload schema';
commit;
