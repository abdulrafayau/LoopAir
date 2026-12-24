-- LoopAir: let students register for events and cancel again.
-- Fixes "The server did not allow that change" on the Register button.
-- Run after 02 and 06. Safe to run twice.
--
-- 02_hardening.sql only limits what other policies allow. If the table never
-- had a policy or privilege for these actions, every one of them is refused.
-- The limits from 02 and the seat and member checks still apply on top of this.
begin;

grant select, insert, update, delete on public.event_registrations to authenticated;

drop policy if exists loopair_registration_read on public.event_registrations;
create policy loopair_registration_read on public.event_registrations for select to authenticated
  using (user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text));

drop policy if exists loopair_registration_insert on public.event_registrations;
create policy loopair_registration_insert on public.event_registrations for insert to authenticated
  with check (user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text));

-- versions up to 1.5.2 send "insert or update", which also needs this
drop policy if exists loopair_registration_update on public.event_registrations;
create policy loopair_registration_update on public.event_registrations for update to authenticated
  using (user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text))
  with check (user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text));

drop policy if exists loopair_registration_delete on public.event_registrations;
create policy loopair_registration_delete on public.event_registrations for delete to authenticated
  using (user_id::text = auth.uid()::text or loopair_private.manages_event(event_id::text));

notify pgrst, 'reload schema';
commit;

-- What the table allows now
select policyname, cmd, permissive, qual, with_check
from pg_policies where schemaname = 'public' and tablename = 'event_registrations'
order by permissive, cmd;
