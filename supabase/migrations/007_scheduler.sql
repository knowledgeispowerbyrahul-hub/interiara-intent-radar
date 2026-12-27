-- Scheduler is opt-in and limited to hourly external metadata discovery. No comment collection or approval.
create table public.radar_scheduler_settings (
  owner_id uuid primary key references auth.users(id) on delete cascade,
  key_hash bytea not null check(octet_length(key_hash)=32),
  enabled boolean not null default false,
  include_demo boolean not null default false,
  last_heartbeat timestamptz, last_status text,
  blocked_connection_at timestamptz
);
alter table public.radar_scheduler_settings enable row level security;
revoke all on public.radar_scheduler_settings from public,anon,authenticated;
alter table public.radar_external_runs add column scheduled boolean not null default false;

create or replace function public.refresh_external_report_internal(run uuid, administrator uuid) returns void language plpgsql security definer set search_path=public as $$
declare r public.radar_external_runs%rowtype; d date;
begin
 select * into r from public.radar_external_runs where id=run and owner_id=administrator; if not found then raise exception 'Run not found';end if;
 d:=(r.created_at at time zone 'Asia/Dubai')::date;
 insert into public.radar_external_daily_reports(owner_id,test_only,report_day,category_id,emirate,profiles_attempted,profiles_verified,reels_discovered,reels_reviewed,comments_reviewed,candidates_found,approved_leads,updated_at)
 select administrator,(r.test_business_id is not null),d,r.category_id,r.emirate,
 (select coalesce(sum(profile_count),0) from public.radar_external_runs x where x.owner_id=administrator and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select coalesce(sum(profiles_checked),0) from public.radar_external_runs x where x.owner_id=administrator and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(distinct e.reel_url) from public.radar_external_reels e join public.radar_external_runs x on x.id=e.run_id where e.owner_id=administrator and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(distinct e.reel_url) from public.radar_external_reels e join public.radar_external_runs x on x.id=e.run_id where e.owner_id=administrator and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d and e.reviewed_at is not null),
 (select coalesce(sum(e.comments_reviewed),0) from public.radar_external_reels e join public.radar_external_runs x on x.id=e.run_id where e.owner_id=administrator and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(*) from public.radar_external_candidates c join public.radar_external_reels e on e.id=c.reel_id join public.radar_external_runs x on x.id=e.run_id where c.owner_id=administrator and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(*) from public.radar_external_candidates c join public.radar_external_reels e on e.id=c.reel_id join public.radar_external_runs x on x.id=e.run_id where c.owner_id=administrator and c.review_status='approved' and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),now()
 on conflict(owner_id,test_only,report_day,category_id,emirate) do update set profiles_attempted=excluded.profiles_attempted,profiles_verified=excluded.profiles_verified,reels_discovered=excluded.reels_discovered,reels_reviewed=excluded.reels_reviewed,comments_reviewed=excluded.comments_reviewed,candidates_found=excluded.candidates_found,approved_leads=excluded.approved_leads,updated_at=now();
end;$$;

revoke all on function public.refresh_external_report_internal(uuid,uuid) from public,anon,authenticated;

create or replace function public.radar_scheduler_claim(p_key text) returns jsonb
language plpgsql security definer set search_path=public,pg_temp as $$
declare s radar_scheduler_settings%rowtype; c instagram_connections%rowtype; seg record; run_id uuid; profiles jsonb; d date;
begin
 select * into s from radar_scheduler_settings where enabled and key_hash=sha256(convert_to(coalesce(p_key,''),'UTF8')) for update;
 if not found then raise exception 'Scheduler not authorized'; end if;
 if not exists(select 1 from auth.users u where u.id=s.owner_id and u.raw_app_meta_data->>'role'='admin') then raise exception 'Scheduler owner not authorized'; end if;
 update radar_scheduler_settings set last_heartbeat=now(),last_status='checking' where owner_id=s.owner_id;
 select * into c from instagram_connections where owner_id=s.owner_id and expires_at>now();
 if not found then
  update radar_scheduler_settings set last_status='connection_required' where owner_id=s.owner_id;
  return jsonb_build_object('status','connection_required');
 end if;
 -- Do not repeatedly retry Meta permission errors on an unchanged connection on the same day.
 if s.blocked_connection_at is not null and s.blocked_connection_at > now()-interval '24 hours' then
  update radar_scheduler_settings set last_status='source_access_required' where owner_id=s.owner_id;
  return jsonb_build_object('status','source_access_required');
 end if;
 -- Finalize any abandoned scheduler run after a Worker failure.
 update radar_external_runs set status='failed',error_note='Scheduled metadata run timed out',finished_at=now()
 where owner_id=s.owner_id and scheduled and status='discovering' and created_at<now()-interval '20 minutes';
 d:=(now() at time zone 'Asia/Dubai')::date;
 select q.* into seg from (
 select distinct mc.category_id, e.emirate, null::uuid test_id
 from memberships m join membership_categories mc on mc.user_id=m.user_id cross join lateral unnest(m.target_emirates) e(emirate)
 where m.status='active' and m.payment='confirmed' and m.expires_on>=d
 union all
 select t.category_id,t.emirate,t.id from radar_test_businesses t where t.owner_id=s.owner_id and s.include_demo
 ) q
 where exists(select 1 from radar_discovery_profiles p where p.active and p.category_id=q.category_id and p.emirate=q.emirate and p.username<>c.username)
 and not exists(select 1 from radar_external_runs r where r.owner_id=s.owner_id and r.category_id=q.category_id and r.emirate=q.emirate and r.test_business_id is not distinct from q.test_id and ((r.created_at at time zone 'Asia/Dubai')::date=d or r.status='discovering'))
 order by (q.test_id is not null),q.category_id,q.emirate limit 1;
 if not found then update radar_scheduler_settings set last_status='no_due_segments' where owner_id=s.owner_id;return jsonb_build_object('status','no_due_segments');end if;
 select coalesce(jsonb_agg(p.username),'[]'::jsonb) into profiles from (select username from radar_discovery_profiles where category_id=seg.category_id and emirate=seg.emirate and active and username<>c.username order by verified_at desc limit 12) p;
 insert into radar_external_runs(owner_id,test_business_id,category_id,emirate,target_reels,profile_count,scheduled)
 values(s.owner_id,seg.test_id,seg.category_id,seg.emirate,100,jsonb_array_length(profiles),true) returning id into run_id;
 update radar_scheduler_settings set last_status='discovering' where owner_id=s.owner_id;
 return jsonb_build_object('status','claimed','run_id',run_id,'owner_id',s.owner_id,'profiles',profiles,'instagram_user_id',c.instagram_user_id,'encrypted_token',c.encrypted_token,'configuration_id',c.configuration_id);
end;$$;

create or replace function public.radar_scheduler_finish(p_key text,p_run uuid,p_reels jsonb,p_checked integer,p_errors integer,p_note text,p_permission_block boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare s radar_scheduler_settings%rowtype;r radar_external_runs%rowtype;n integer;
begin
 select * into s from radar_scheduler_settings where enabled and key_hash=sha256(convert_to(coalesce(p_key,''),'UTF8')) for update;
 if not found then raise exception 'Scheduler not authorized'; end if;
 select * into r from radar_external_runs where id=p_run and owner_id=s.owner_id and scheduled and status='discovering' for update;
 if not found then raise exception 'Run unavailable'; end if;
 if jsonb_typeof(p_reels)<>'array' or jsonb_array_length(p_reels)>100 or p_checked<0 or p_errors<0 or p_checked+p_errors>r.profile_count then raise exception 'Invalid scan result';end if;
 insert into radar_external_reels(owner_id,run_id,username,reel_url,published_at,api_comment_count,source_method)
 select s.owner_id,r.id,j.username,j.reel_url,j.published_at,j.api_comment_count,'meta_business_discovery'
 from jsonb_to_recordset(p_reels) as j(username text,reel_url text,published_at timestamptz,api_comment_count integer)
 where j.reel_url ~ '^https://www\.instagram\.com/reel/[A-Za-z0-9_-]+/$' and exists(select 1 from radar_discovery_profiles p where p.active and p.username=j.username and p.category_id=r.category_id and p.emirate=r.emirate)
 on conflict(run_id,reel_url) do nothing;
 get diagnostics n=row_count;
 update radar_external_runs set profiles_checked=p_checked,metadata_errors=p_errors,status=case when n>0 then 'awaiting_review' else 'source_access_required' end,error_note=left(p_note,300),finished_at=now() where id=r.id;
 perform public.refresh_external_report_internal(r.id,s.owner_id);
 update radar_scheduler_settings set last_status=case when n>0 then 'awaiting_review' else 'source_access_required' end,blocked_connection_at=case when p_permission_block then now() else null end where owner_id=s.owner_id;
end;$$;
revoke all on function public.radar_scheduler_claim(text) from public,anon,authenticated;
revoke all on function public.radar_scheduler_finish(text,uuid,jsonb,integer,integer,text,boolean) from public,anon,authenticated;
grant execute on function public.radar_scheduler_claim(text) to anon;
grant execute on function public.radar_scheduler_finish(text,uuid,jsonb,integer,integer,text,boolean) to anon;
-- Own-account diagnostics must never publish leads.
revoke execute on function public.approve_instagram_candidate(uuid,text,text,text,text,smallint,text) from authenticated;
