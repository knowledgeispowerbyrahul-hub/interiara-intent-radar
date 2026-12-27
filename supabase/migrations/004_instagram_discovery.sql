-- Instagram OAuth tokens are encrypted by the application before storage.
create table public.instagram_connections (
 owner_id uuid primary key references auth.users(id) on delete cascade,
 instagram_user_id text not null, username text not null,
 encrypted_token text not null, expires_at timestamptz not null,
 updated_at timestamptz not null default now()
);
create table public.instagram_discovery_runs (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade,
 target_reels int not null check(target_reels between 1 and 100),
 status text not null default 'running' check(status in ('running','complete','partial','failed')),
 media_cursor text, lock_until timestamptz, pages_fetched int not null default 0, reviewed_reels int not null default 0,
 candidate_count int not null default 0, incomplete_comments boolean not null default false,
 error_note text, created_at timestamptz not null default now(), finished_at timestamptz
);
create unique index one_instagram_running_run on public.instagram_discovery_runs(owner_id) where status='running';
create table public.instagram_reviewed_reels (
 run_id uuid not null references public.instagram_discovery_runs(id) on delete cascade,
 owner_id uuid not null references auth.users(id) on delete cascade,
 media_id text not null, reel_url text not null, comments_checked int not null check(comments_checked>=0),
 partial boolean not null default false, reviewed_at timestamptz not null default now(), primary key(run_id,media_id)
);
create table public.instagram_lead_candidates (
 id uuid primary key default gen_random_uuid(), run_id uuid not null references public.instagram_discovery_runs(id) on delete cascade,
 owner_id uuid not null references auth.users(id) on delete cascade, media_id text not null,
 comment_id text not null, comment_text text not null, reel_url text not null, comment_url text,
 commented_at timestamptz not null, review_status text not null default 'pending' check(review_status in ('pending','approved','rejected')),
 created_at timestamptz not null default now(), unique(owner_id,comment_id)
);
create table public.instagram_daily_reports (
 owner_id uuid not null references auth.users(id) on delete cascade, report_day date not null,
 reels_reviewed int not null default 0, candidates_found int not null default 0, approved_leads int not null default 0,
 updated_at timestamptz not null default now(), primary key(owner_id,report_day)
);
-- The RLS predicate requires trusted admin app_metadata AND the same logged-in user.
alter table public.instagram_connections enable row level security;
revoke all on table public.instagram_connections from public,anon;
grant select,insert,update,delete on table public.instagram_connections to authenticated;
create policy "admin own records" on public.instagram_connections for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid());
alter table public.instagram_discovery_runs enable row level security;
revoke all on table public.instagram_discovery_runs from public,anon;
grant select,insert,update,delete on table public.instagram_discovery_runs to authenticated;
create policy "admin own records" on public.instagram_discovery_runs for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid());
alter table public.instagram_reviewed_reels enable row level security;
revoke all on table public.instagram_reviewed_reels from public,anon;
grant select,insert,update,delete on table public.instagram_reviewed_reels to authenticated;
create policy "admin own records" on public.instagram_reviewed_reels for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid());
alter table public.instagram_lead_candidates enable row level security;
revoke all on table public.instagram_lead_candidates from public,anon;
grant select,insert,update,delete on table public.instagram_lead_candidates to authenticated;
create policy "admin own records" on public.instagram_lead_candidates for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid());
alter table public.instagram_daily_reports enable row level security;
revoke all on table public.instagram_daily_reports from public,anon;
grant select,insert,update,delete on table public.instagram_daily_reports to authenticated;
create policy "admin own records" on public.instagram_daily_reports for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid());
create or replace function public.refresh_instagram_daily_report(day date) returns void language plpgsql security invoker set search_path=public as $$
begin
 if not public.is_admin() then raise exception 'Admin access required'; end if;
 insert into public.instagram_daily_reports(owner_id,report_day,reels_reviewed,candidates_found,approved_leads,updated_at)
 select auth.uid(),day,
 (select count(distinct media_id) from public.instagram_reviewed_reels where owner_id=auth.uid() and (reviewed_at at time zone 'Asia/Dubai')::date=day),
 (select count(*) from public.instagram_lead_candidates where owner_id=auth.uid() and (created_at at time zone 'Asia/Dubai')::date=day),
 (select count(*) from public.instagram_lead_candidates where owner_id=auth.uid() and review_status='approved' and (created_at at time zone 'Asia/Dubai')::date=day), now()
 on conflict(owner_id,report_day) do update set reels_reviewed=excluded.reels_reviewed,candidates_found=excluded.candidates_found,approved_leads=excluded.approved_leads,updated_at=excluded.updated_at;
end; $$;
revoke all on function public.refresh_instagram_daily_report(date) from public,anon;
grant execute on function public.refresh_instagram_daily_report(date) to authenticated;
create or replace function public.approve_instagram_candidate(candidate_id uuid, category text, title text, location_text text, outreach text, intent_score smallint, verified_comment_url text default null) returns uuid language plpgsql security invoker set search_path=public as $$
declare c public.instagram_lead_candidates%rowtype; opportunity uuid;
begin
 if not public.is_admin() then raise exception 'Admin access required'; end if;
 select * into c from public.instagram_lead_candidates where id=candidate_id and owner_id=auth.uid() for update;
 if not found then raise exception 'Candidate not found'; end if;
 if c.commented_at < now()-interval '360 hours' or c.commented_at > now() then raise exception 'Comment outside freshness window'; end if;
 if verified_comment_url is not null and verified_comment_url !~ '^https://(www\.)?instagram\.com/' then raise exception 'Invalid comment URL'; end if;
 insert into public.opportunities(category_id,comment_text,source_platform,reel_url,comment_url,source_note,published_at,score,project_title,location,outreach_draft,dedupe_key,verified,is_demo)
 values(category,c.comment_text,'instagram',c.reel_url,verified_comment_url,'Connected account comment; reviewed by admin',c.commented_at,intent_score,title,location_text,outreach,'instagram:'||c.comment_id,true,false)
 on conflict(dedupe_key) do nothing returning id into opportunity;
 if opportunity is null then select id into opportunity from public.opportunities where dedupe_key='instagram:'||c.comment_id; end if;
 update public.instagram_lead_candidates set review_status='approved',comment_url=verified_comment_url where id=candidate_id;
 perform public.refresh_instagram_daily_report((c.created_at at time zone 'Asia/Dubai')::date);
 return opportunity;
end; $$;
revoke all on function public.approve_instagram_candidate(uuid,text,text,text,text,smallint,text) from public,anon;
grant execute on function public.approve_instagram_candidate(uuid,text,text,text,text,smallint,text) to authenticated;
