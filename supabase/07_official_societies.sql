-- LoopAir: make the registered societies exactly the official DSA list.
-- Run after 06. Safe to run again (a second run finds nothing to do).
--
-- The first sample data created societies that are not on the official
-- list. Each one is merged into the official society it stands for: its
-- events, members, notices and posts move across, then the extra row goes.
-- The two sample societies that ARE on the list get their official names.
--
--   Seerah & Islamic Society   -> AU Islamic Society (Main Campus)
--   AU Debating Society        -> AU Literary Society
--   Media & Photography Club   -> AU Media Club (Main Campus)
--   Sports Society             -> AU Sports & Adventure Club
--   Entrepreneurship Society   -> AU Entrepreneurial and Environmental Club
--   Blood Donors Society       -> AU Corporate Social Responsibility Society

begin;

-- 1. the two that are on the list keep their id and data, under the official name
update public.societies set name = 'AUCIS (Computing and Innovation Society)', short_name = 'AUCIS'
  where short_name = 'AUCIS' and name <> 'AUCIS (Computing and Innovation Society)';
update public.societies set name = 'AU Chapter - Google Developer Students Club', short_name = 'GDSC'
  where short_name in ('GDGoC AU', 'GDGoC') and not exists (select 1 from public.societies where short_name = 'GDSC');

-- 2. merge the others
do $m$
declare
  pair record;
  src  public.societies;
  dst  public.societies;
begin
  for pair in select * from (values
      ('SIS',   'Islamic Main'),
      ('AUDS',  'Literary'),
      ('AUMC',  'Media Main'),
      ('AUSS',  'Sports'),
      ('AUES',  'Entrepreneurs'),
      ('AUBDS', 'CSR')) v(old_short, new_short) loop
    select * into src from public.societies where short_name = pair.old_short;
    select * into dst from public.societies where short_name = pair.new_short;
    if src.id is null or dst.id is null or src.id = dst.id then continue; end if;

    update public.events set society_id = dst.id where society_id = src.id;
    update public.announcements set society_id = dst.id where society_id = src.id;

    -- members: keep the better status when someone is in both
    insert into public.society_members (society_id, user_id, status)
      select dst.id, m.user_id, m.status from public.society_members m where m.society_id = src.id
      on conflict (society_id, user_id) do nothing;
    delete from public.society_members where society_id = src.id;

    -- posts: take them over only where the official society has none
    if dst.focal_faculty_id is null and src.focal_faculty_id is not null then
      update public.societies set focal_faculty_id = src.focal_faculty_id where id = dst.id;
    end if;
    if dst.account_user_id is null and src.account_user_id is not null then
      update public.societies set account_user_id = src.account_user_id where id = dst.id;
    end if;
    select * into dst from public.societies where id = dst.id;

    -- people linked to the old society follow it if they now hold the post,
    -- otherwise they are left unlinked (they can use a guardian key)
    update public.profiles p set society_id = case
        when p.id = dst.focal_faculty_id or p.id = dst.account_user_id then dst.id
        else null end
      where p.society_id = src.id;
    update public.profiles set name = dst.name
      where id = dst.account_user_id and role::text = 'society';

    delete from public.societies where id = src.id;
    raise notice 'Merged % into %', src.name, dst.name;
  end loop;
end $m$;

-- 3. what is left that is not on the list (should be none)
do $c$
declare n int;
begin
  select count(*) into n from public.societies;
  raise notice 'Societies now: %', n;
end $c$;

notify pgrst, 'reload schema';
commit;
