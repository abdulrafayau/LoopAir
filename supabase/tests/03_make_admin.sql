-- Turn an existing account into an administrator.
--
-- 1. Supabase dashboard > Authentication > Users > Add user > Create new user.
--    Enter your email and a strong password that only you know, and tick
--    "Auto Confirm User".
-- 2. Put the same email in the line marked below and run this whole file in the SQL editor.
-- 3. Sign in to LoopAir with that email and password.

do $$
declare
  v_email text := 'PUT-YOUR-EMAIL-HERE';   -- <== change this
  v_id uuid;
begin
  select id into v_id from auth.users where lower(email) = lower(trim(v_email));
  if v_id is null then
    raise exception 'No account with the email %. Do step 1 first.', v_email;
  end if;
  insert into public.profiles (id, name, email, role, department, active)
    values (v_id, 'Administrator', lower(trim(v_email)), 'admin', 'Administration', true)
    on conflict (id) do update set role = 'admin', active = true;
  raise notice '% is now an administrator', v_email;
end $$;

select name, email, role, active from public.profiles where role::text = 'admin';
