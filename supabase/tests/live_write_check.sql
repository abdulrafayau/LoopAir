-- Live check: does the server accept every change the app makes, for each role?
-- Paste into the Supabase SQL editor and run. It always ends with an "error"
-- that carries the report: that error is what undoes every test row.
do $$
declare
  stu uuid; soc uuid; fac uuid; adm uuid; s_soc text; s_fac text; s_free text;
  step record; j jsonb; sql text; cols text; sets text; n int; bad int := 0; good int := 0; report text := ''; res text;
begin
  select id, society_id into soc, s_soc from public.profiles where role='society' and active and society_id is not null limit 1;
  select id, society_id into fac, s_fac from public.profiles where role='faculty' and active and society_id is not null limit 1;
  select id into adm from public.profiles where role='admin' and active limit 1;
  select p.id into stu from public.profiles p where role='student' and active
    and not exists (select 1 from public.attendance_records a where a.user_id=p.id and a.check_out_at is null) limit 1;
  select id into s_free from public.societies s where status='active'
    and not exists (select 1 from public.society_members m where m.society_id=s.id and m.user_id=stu) and id not in (s_soc, s_fac) limit 1;

  for step in
    with ev as (select jsonb_build_object('title','Check','description','d','kind','seminar','mode','checkInOut','venue','Hall',
        'lat',33.7,'lng',73.0,'radius_meters',150,'start_at',now()-interval '10 min','end_at',now()+interval '1 hour',
        'check_in_open',true,'secret','abc123','capacity',0,'status','published','advisor_name',null) e),
    att as (select jsonb_build_object('user_id',stu,'check_in_at',now(),'check_in_loc','{"lat":33.7,"lng":73.0,"accuracy":5}'::jsonb,
        'check_in_method','app','check_out_at',null,'check_out_loc',null,'status','recorded','flags',array[]::text[],
        'reviewed_by',null,'reviewed_at',null,'note',null) a),
    nt as (select jsonb_build_object('kind','event','title','t','body','b','created_at',now(),'read',false,'ref_id',null) x)
    select * from (
      select 1 n, soc who, 'society: create event' label, 'ups' op, 'events' t, e||jsonb_build_object('id','zz1','society_id',s_soc,'created_by',soc) p, 'id' k, true want from ev
      union all select 2, soc, 'society: edit event', 'ups','events', e||jsonb_build_object('id','zz1','society_id',s_soc,'created_by',soc,'title','New'), 'id', true from ev
      union all select 3, fac, 'faculty: create event', 'ups','events', e||jsonb_build_object('id','zz2','society_id',s_fac,'created_by',fac,'mode','facultyVerified'), 'id', true from ev
      union all select 4, soc, 'society: open check-in', 'upd','events', '{"check_in_open":true}', 'id=''zz1''', true
      union all select 5, stu, 'student: register', 'ins','event_registrations', jsonb_build_object('event_id','zz1','user_id',stu), null, true
      union all select 6, stu, 'student: cancel registration', 'del','event_registrations', null, format('event_id=''zz1'' and user_id=%L',stu), true
      union all select 7, stu, 'student: register (1.5.2 app)', 'ups','event_registrations', jsonb_build_object('event_id','zz1','user_id',stu), 'event_id,user_id', true
      union all select 8, stu, 'student: check in by code', 'ins','attendance_records', a||jsonb_build_object('id','zza1','event_id','zz1','slip_code','ZZTEST01','check_in_method','code','check_in_token','CODE'), null, true from att
      union all select 9, stu, 'student: leave event', 'upd','attendance_records', a||jsonb_build_object('id','zza1','event_id','zz1','slip_code','ZZTEST01','check_out_at',now()), 'id=''zza1''', true from att
      union all select 10, stu, 'student: feedback', 'ups','event_feedback', jsonb_build_object('id','zzf','event_id','zz1','user_id',stu,'rating',5,'comment','ok','created_at',now()), 'event_id,user_id', true
      union all select 11, stu, 'student: change feedback', 'ups','event_feedback', jsonb_build_object('id','zzf','event_id','zz1','user_id',stu,'rating',4,'comment','ok','created_at',now()), 'event_id,user_id', true
      union all select 12, stu, 'student: mark at verified event', 'ins','attendance_records', a||jsonb_build_object('id','zza2','event_id','zz2','slip_code','ZZTEST02','check_in_method','marked'), null, true from att
      union all select 13, fac, 'faculty: verify attendance', 'upd','attendance_records', a||jsonb_build_object('id','zza2','event_id','zz2','slip_code','ZZTEST02','status','verified'), 'id=''zza2''', true from att
      union all select 14, adm, 'admin: delete attendance', 'del','attendance_records', null, 'id=''zza2''', true
      union all select 15, fac, 'faculty: add by hand', 'ins','attendance_records', a||jsonb_build_object('id','zza3','event_id','zz2','slip_code','ZZTEST03','check_in_method','manual','status','verified','reviewed_by',fac), null, true from att
      union all select 16, stu, 'student: ask to join', 'ins','society_members', jsonb_build_object('society_id',s_free,'user_id',stu,'status','pending'), null, true
      union all select 17, stu, 'student: withdraw request', 'del','society_members', null, format('society_id=%L and user_id=%L',s_free,stu), true
      union all select 18, adm, 'admin: add member', 'ups','society_members', jsonb_build_object('society_id',s_soc,'user_id',adm,'status','member'), 'society_id,user_id', true
      union all select 19, soc, 'society: accept member', 'upd','society_members', '{"status":"member"}', format('society_id=%L and user_id=%L',s_soc,adm), true
      union all select 20, soc, 'society: remove member', 'del','society_members', null, format('society_id=%L and user_id=%L',s_soc,adm), true
      union all select 21, stu, 'student: save event', 'upd','profiles', '{"saved_event_ids":["zz1"]}', format('id=%L',stu), true
      union all select 22, stu, 'student: edit own profile', 'upd','profiles', '{"name":"Test","department":"CS"}', format('id=%L',stu), true
      union all select 23, stu, 'student: propose society', 'ins','society_requests', jsonb_build_object('id','zzr','name','N','short_name','N','category','c','mission','m','activities','a','president_name','p','president_reg_no','1','proposed_advisor','x','contact_email','x@example.com','founding_members',5,'submitted_by',stu,'submitted_at',now(),'status','pending','admin_note',null,'publish_on_approval',false), null, true
      union all select 24, adm, 'admin: decide proposal', 'upd','society_requests', '{"status":"approved","admin_note":"ok"}', 'id=''zzr''', true
      union all select 25, adm, 'admin: delete proposal', 'del','society_requests', null, 'id=''zzr''', true
      union all select 26, stu, 'student: lost post', 'ups','lost_items', jsonb_build_object('id','zzl','type','lost','title','t','description','d','category','c','location','l','date',now(),'posted_by',stu,'contact','x','status','open','created_at',now()), 'id', true
      union all select 27, stu, 'student: mark found', 'upd','lost_items', '{"status":"resolved"}', 'id=''zzl''', true
      union all select 28, adm, 'admin: delete lost post', 'del','lost_items', null, 'id=''zzl''', true
      union all select 29, soc, 'society: post notice', 'ups','announcements', jsonb_build_object('id','zzn','society_id',s_soc,'event_id','zz1','title','t','body','b','author_id',soc,'created_at',now(),'pinned',false), 'id', true
      union all select 30, soc, 'society: edit notice', 'ups','announcements', jsonb_build_object('id','zzn','society_id',s_soc,'title','t2','body','b','author_id',soc,'created_at',now(),'pinned',true), 'id', true
      union all select 31, soc, 'society: delete notice', 'del','announcements', null, 'id=''zzn''', true
      union all select 32, adm, 'admin: campus notice', 'ups','announcements', jsonb_build_object('id','zzm','society_id',null,'title','t','body','b','author_id',adm,'created_at',now(),'pinned',false), 'id', true
      union all select 33, soc, 'society: notify student', 'ins','notifications', x||jsonb_build_object('id','zzk','user_id',stu), null, true from nt
      union all select 34, stu, 'student: read notification', 'upd','notifications', '{"read":true}', 'id=''zzk''', true
      union all select 35, stu, 'student: delete notification', 'del','notifications', null, 'id=''zzk''', true
      union all select 36, adm, 'admin: create ad', 'ups','ads', jsonb_build_object('id','zzd','title','t','body','','link','','cta','Open','image_url','','audience','everyone','start_at',now(),'end_at',now()+interval '1 day','paused',false,'created_by',adm,'created_at',now()), 'id', true
      union all select 37, adm, 'admin: delete ad', 'del','ads', null, 'id=''zzd''', true
      union all select 38, adm, 'admin: create society', 'ups','societies', jsonb_build_object('id','zzs','name','N','short_name','ZZ','category','c','description','d','logo_asset',null,'color_value',4281685885,'focal_faculty_id',null,'account_user_id',null,'founded_year',2026,'contact_email','','status','active'), 'id', true
      union all select 39, adm, 'admin: suspend society', 'upd','societies', '{"status":"suspended"}', 'id=''zzs''', true
      union all select 40, adm, 'admin: delete society', 'del','societies', null, 'id=''zzs''', true
      union all select 41, stu, 'student: activity log', 'ins','audit_entries', jsonb_build_object('at',now(),'actor_id',stu,'action','check'), null, true
      union all select 42, soc, 'society: cancel event', 'upd','events', '{"status":"cancelled","check_in_open":false}', 'id=''zz1''', true
      union all select 43, soc, 'society: delete event', 'del','events', null, 'id=''zz1''', true
      union all select 50, stu, 'BLOCKED student: make self admin', 'upd','profiles', '{"role":"admin"}', format('id=%L',stu), false
      union all select 51, stu, 'BLOCKED student: register a friend', 'ins','event_registrations', jsonb_build_object('event_id','zz2','user_id',adm), null, false
      union all select 52, stu, 'BLOCKED student: verify attendance', 'upd','attendance_records', '{"status":"verified"}', 'id=''zza3''', false
      union all select 53, stu, 'BLOCKED student: post notice', 'ins','announcements', jsonb_build_object('id','zzx','society_id',s_soc,'title','t','body','b','author_id',stu,'created_at',now(),'pinned',false), null, false
      union all select 54, soc, 'BLOCKED society: edit another society event', 'upd','events', '{"title":"x"}', 'id=''zz2''', s_soc = s_fac
    ) q order by 1
  loop
    j := step.p;
    if step.who is null then report := report || E'\nSKIPPED (no such account) ' || step.label; continue; end if;
    if j->>'check_in_token' = 'CODE' then
      j := j || jsonb_build_object('check_in_token', (select loopair_private.check_in_code('zz1', secret, floor(extract(epoch from now())/20)::bigint)
                                                      from public.event_secrets where event_id='zz1'));
    end if;
    select string_agg(quote_ident(c), ','), string_agg(format('%1$I = %2$s.%1$I', c, case step.op when 'upd' then 'r' else 'excluded' end), ',')
      into cols, sets from jsonb_object_keys(j) c;
    sql := case step.op
      when 'del' then format('delete from public.%I where %s', step.t, step.k)
      when 'upd' then format('update public.%I set %s from (select * from jsonb_populate_record(null::public.%I, $1)) r where %s', step.t, sets, step.t,
                             regexp_replace(step.k, '(^| and )(\w+)=', '\1' || quote_ident(step.t) || '.\2=', 'g'))
      else format('insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1)', step.t, cols, cols, step.t)
           || case when step.op = 'ups' then format(' on conflict (%s) do update set %s', step.k, sets) else '' end end;
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', step.who, 'role', 'authenticated')::text, true);
      perform set_config('request.jwt.claim.sub', step.who::text, true);
      set local role authenticated;
      execute sql using j;
      get diagnostics n = row_count;
      reset role;
      res := case when n > 0 then 'saved' else 'no row' end;
    exception when others then res := sqlstate || ' ' || sqlerrm; end;
    if (res = 'saved') = step.want then good := good + 1;
    else bad := bad + 1; report := report || E'\nWRONG ' || step.label || ': ' || res; end if;
  end loop;
  raise exception 'LIVE CHECK right:% wrong:% (all undone)%', good, bad, report;
end $$;
