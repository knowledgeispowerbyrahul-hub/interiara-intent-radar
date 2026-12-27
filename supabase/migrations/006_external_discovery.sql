begin;
-- UAE geographic targeting; existing businesses retain Dubai until their settings change.
alter table public.memberships add column if not exists target_emirates text[] not null default array['Dubai']::text[];
alter table public.memberships add column if not exists requested_categories text[] not null default array[]::text[];
alter table public.memberships add constraint membership_valid_emirates check(cardinality(target_emirates) between 1 and 7 and target_emirates <@ array['Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah']::text[] and array_position(target_emirates,null) is null);
alter table public.opportunities add column if not exists emirate text not null default 'Dubai' check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah'));
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare chosen text[]; wanted text[];
begin
 select array_agg(distinct e) into chosen from jsonb_array_elements_text(case when jsonb_typeof(new.raw_user_meta_data->'target_emirates')='array' then new.raw_user_meta_data->'target_emirates' else '[]'::jsonb end) e where e in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah');
 select array_agg(distinct c.id) into wanted from public.categories c where c.id in (select jsonb_array_elements_text(case when jsonb_typeof(new.raw_user_meta_data->'requested_categories')='array' then new.raw_user_meta_data->'requested_categories' else '[]'::jsonb end));
 insert into public.memberships(user_id,company,full_name,target_emirates,requested_categories) values(new.id,coalesce(new.raw_user_meta_data->>'company','New company'),coalesce(new.raw_user_meta_data->>'full_name','New member'),coalesce(chosen,array['Dubai']::text[]),coalesce(wanted,array[]::text[]));
 return new;
end;$$;
create or replace function public.admin_update_membership_v2(target uuid,new_status public.account_status,new_payment public.payment_status,new_search_limit integer,new_delivery_limit integer,new_expiry date,category_ids text[],emirates text[]) returns void language plpgsql security invoker set search_path=public as $$
begin
 if not public.is_admin() then raise exception 'Admin access required'; end if;
 if emirates is null or cardinality(emirates) not between 1 and 7 or not (emirates <@ array['Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah']::text[]) or array_position(emirates,null) is not null then raise exception 'Choose at least one valid UAE emirate'; end if;
 perform public.admin_update_membership(target,new_status,new_payment,new_search_limit,new_delivery_limit,new_expiry,category_ids);
 update public.memberships set target_emirates=emirates where user_id=target;
end;$$;
revoke all on function public.admin_update_membership_v2(uuid,public.account_status,public.payment_status,integer,integer,date,text[],text[]) from public,anon;
grant execute on function public.admin_update_membership_v2(uuid,public.account_status,public.payment_status,integer,integer,date,text[],text[]) to authenticated;
-- Business owners may request geographic targeting, never activate membership or change payment/limits.
create or replace function public.set_member_emirates(emirates text[]) returns void language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null then raise exception 'Not authenticated'; end if;
 if emirates is null or cardinality(emirates) not between 1 and 7 or not (emirates <@ array['Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah']::text[]) or array_position(emirates,null) is not null then raise exception 'Choose at least one valid UAE emirate'; end if;
 update public.memberships set target_emirates=emirates where user_id=auth.uid();
end;$$;
revoke all on function public.set_member_emirates(text[]) from public,anon;
grant execute on function public.set_member_emirates(text[]) to authenticated;
create or replace function public.allocate_opportunities(requested text default null) returns setof uuid language plpgsql security definer set search_path=public as $$
declare m memberships%rowtype; day_start timestamptz; used integer; delivered integer; capacity integer;
begin
 if auth.uid() is null then raise exception 'Not authenticated'; end if;
 select * into m from memberships where user_id=auth.uid() for update;
 if not found or not public.is_active_member(auth.uid()) then raise exception 'Inactive membership'; end if;
 if requested is not null and not exists(select 1 from membership_categories mc where mc.user_id=m.user_id and mc.category_id=requested) then raise exception 'Category not assigned'; end if;
 day_start:=date_trunc('day',now() at time zone 'Asia/Dubai') at time zone 'Asia/Dubai';
 select count(*) into used from search_runs where user_id=m.user_id and created_at>=day_start;
 select count(*) into delivered from deliveries where user_id=m.user_id and delivered_at>=day_start;
 if used>=m.search_limit then raise exception 'Daily search limit reached'; end if;
 capacity:=greatest(0,least(2,m.delivery_limit-delivered));
 if capacity=0 then raise exception 'Daily delivery limit reached'; end if;
 insert into search_runs(user_id,requested_category) values(m.user_id,requested);
 return query with candidates as (
 select o.id from opportunities o join membership_categories mc on mc.category_id=o.category_id and mc.user_id=m.user_id
 where o.verified and not o.is_demo and o.published_at>=now()-interval '360 hours' and o.published_at<=now()
 and o.emirate=any(m.target_emirates) and (requested is null or o.category_id=requested)
 and not exists(select 1 from deliveries d where d.user_id=m.user_id and d.opportunity_id=o.id)
 order by o.published_at desc,o.score desc limit capacity)
 insert into deliveries(user_id,opportunity_id) select m.user_id,candidates.id from candidates on conflict do nothing returning opportunity_id;
end;$$;
-- Verified public business directory. Evidence URL identifies the public firm page linking its Instagram account.
create table public.radar_discovery_profiles (
 id uuid primary key default gen_random_uuid(), category_id text not null references public.categories(id),
 emirate text not null check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah')),
 username text not null check(username ~ '^[a-zA-Z0-9_.]{1,30}$'), display_name text not null, evidence_url text not null check(evidence_url like 'https://%'), active boolean not null default true, verified_at timestamptz not null default now(), unique(category_id,emirate,username)
);
create table public.radar_external_runs (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade, customer_id uuid references public.memberships(user_id) on delete set null,
 category_id text not null references public.categories(id), emirate text not null check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah')),
 target_reels integer not null check(target_reels between 1 and 100), profile_count integer not null default 0, profiles_checked integer not null default 0, metadata_errors integer not null default 0, error_note text,
 status text not null default 'discovering' check(status in ('discovering','awaiting_review','source_access_required','complete','failed')), created_at timestamptz not null default now(), finished_at timestamptz
);
create table public.radar_external_reels (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade, run_id uuid not null references public.radar_external_runs(id) on delete cascade,
 username text not null, reel_url text not null check(reel_url ~ '^https://www\.instagram\.com/reel/[A-Za-z0-9_-]+/$'), published_at timestamptz,
 api_comment_count integer check(api_comment_count>=0), source_method text not null check(source_method in ('meta_business_discovery','meta_hashtag','verified_public_link')),
 reviewed_at timestamptz, comments_reviewed integer not null default 0 check(comments_reviewed>=0), unique(run_id,reel_url)
);
create table public.radar_external_candidates (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade, reel_id uuid not null references public.radar_external_reels(id) on delete cascade,
 comment_text text not null check(length(comment_text) between 5 and 2200), commented_at timestamptz not null, comment_url text, location text not null, location_evidence text not null,
 project_title text not null, intent_score smallint not null check(intent_score between 0 and 100), dedupe_key text not null unique,
 review_status text not null default 'pending' check(review_status in ('pending','approved','rejected')), created_at timestamptz not null default now(), reviewed_at timestamptz
);
create table public.radar_external_daily_reports (
 owner_id uuid not null references auth.users(id) on delete cascade, test_only boolean not null default false, report_day date not null, category_id text not null references public.categories(id), emirate text not null,
 profiles_attempted integer not null default 0, profiles_verified integer not null default 0, reels_discovered integer not null default 0, reels_reviewed integer not null default 0, comments_reviewed integer not null default 0, candidates_found integer not null default 0, approved_leads integer not null default 0, updated_at timestamptz not null default now(), primary key(owner_id,test_only,report_day,category_id,emirate)
);
do $$declare t text;begin foreach t in array array['radar_discovery_profiles','radar_external_runs','radar_external_reels','radar_external_candidates','radar_external_daily_reports'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from public,anon,authenticated',t);
 execute format('grant select,insert,update on public.%I to authenticated',t);
 if t='radar_discovery_profiles' then execute format('create policy "verified admin only" on public.%I for all to authenticated using(public.is_admin()) with check(public.is_admin())',t);
 else execute format('create policy "owner admin only" on public.%I for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid())',t); end if;
 end loop;end$$;
-- Explicit isolated demo business: no real paid membership or fake payment.
create table public.radar_test_businesses(id uuid primary key default gen_random_uuid(),owner_id uuid not null references auth.users(id) on delete cascade,name text not null,category_id text not null references public.categories(id),emirate text not null check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah')),created_at timestamptz not null default now(),unique(owner_id,name));
alter table public.radar_test_businesses enable row level security;
revoke all on public.radar_test_businesses from public,anon,authenticated;
grant select,insert,update on public.radar_test_businesses to authenticated;
create policy "owner admin only" on public.radar_test_businesses for all to authenticated using(public.is_admin() and owner_id=auth.uid()) with check(public.is_admin() and owner_id=auth.uid());

alter table public.radar_external_runs add column test_business_id uuid references public.radar_test_businesses(id), add constraint external_one_business check(not(customer_id is not null and test_business_id is not null));

create or replace function public.refresh_external_report(run uuid) returns void language plpgsql security invoker set search_path=public as $$
declare r public.radar_external_runs%rowtype; d date;
begin
 if not public.is_admin() then raise exception 'Admin required'; end if;
 select * into r from public.radar_external_runs where id=run and owner_id=auth.uid(); if not found then raise exception 'Run not found';end if;
 d:=(r.created_at at time zone 'Asia/Dubai')::date;
 insert into public.radar_external_daily_reports(owner_id,test_only,report_day,category_id,emirate,profiles_attempted,profiles_verified,reels_discovered,reels_reviewed,comments_reviewed,candidates_found,approved_leads,updated_at)
 select auth.uid(),(r.test_business_id is not null),d,r.category_id,r.emirate,
 (select coalesce(sum(profile_count),0) from public.radar_external_runs x where x.owner_id=auth.uid() and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select coalesce(sum(profiles_checked),0) from public.radar_external_runs x where x.owner_id=auth.uid() and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(distinct e.reel_url) from public.radar_external_reels e join public.radar_external_runs x on x.id=e.run_id where e.owner_id=auth.uid() and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(distinct e.reel_url) from public.radar_external_reels e join public.radar_external_runs x on x.id=e.run_id where e.owner_id=auth.uid() and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d and e.reviewed_at is not null),
 (select coalesce(sum(e.comments_reviewed),0) from public.radar_external_reels e join public.radar_external_runs x on x.id=e.run_id where e.owner_id=auth.uid() and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(*) from public.radar_external_candidates c join public.radar_external_reels e on e.id=c.reel_id join public.radar_external_runs x on x.id=e.run_id where c.owner_id=auth.uid() and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),
 (select count(*) from public.radar_external_candidates c join public.radar_external_reels e on e.id=c.reel_id join public.radar_external_runs x on x.id=e.run_id where c.owner_id=auth.uid() and c.review_status='approved' and x.category_id=r.category_id and x.emirate=r.emirate and (x.test_business_id is not null)=(r.test_business_id is not null) and (x.created_at at time zone 'Asia/Dubai')::date=d),now()
 on conflict(owner_id,test_only,report_day,category_id,emirate) do update set profiles_attempted=excluded.profiles_attempted,profiles_verified=excluded.profiles_verified,reels_discovered=excluded.reels_discovered,reels_reviewed=excluded.reels_reviewed,comments_reviewed=excluded.comments_reviewed,candidates_found=excluded.candidates_found,approved_leads=excluded.approved_leads,updated_at=now();
end;$$;
revoke all on function public.refresh_external_report(uuid) from public,anon;
grant execute on function public.refresh_external_report(uuid) to authenticated;
-- Approve a manually source-verified candidate and deliver only to active, matching members with remaining daily capacity.
create or replace function public.approve_external_candidate(candidate uuid) returns uuid language plpgsql security definer set search_path=public as $$
declare c public.radar_external_candidates%rowtype;e public.radar_external_reels%rowtype;r public.radar_external_runs%rowtype;m public.memberships%rowtype;opp uuid;delivered integer;day_start timestamptz;
begin
 if not public.is_admin() then raise exception 'Admin required';end if;
 select * into c from public.radar_external_candidates where id=candidate and owner_id=auth.uid() for update;
 if not found or c.review_status<>'pending' or c.commented_at<now()-interval '360 hours' or c.commented_at>now() then raise exception 'Candidate unavailable or stale';end if;
 select * into e from public.radar_external_reels where id=c.reel_id and owner_id=auth.uid();if not found then raise exception 'Reel not found';end if;
 select * into r from public.radar_external_runs where id=e.run_id and owner_id=auth.uid();if not found then raise exception 'Run not found';end if;
 if r.test_business_id is not null then update public.radar_external_candidates set review_status='approved',reviewed_at=now() where id=candidate;perform public.refresh_external_report(r.id);return c.id;end if;
 insert into public.opportunities(category_id,comment_text,source_platform,reel_url,comment_url,source_note,published_at,score,project_title,location,emirate,dedupe_key,verified,is_demo)
 values(r.category_id,c.comment_text,'instagram',e.reel_url,c.comment_url,'External Instagram source; admin verified',c.commented_at,c.intent_score,c.project_title,c.location,r.emirate,'external-ig:'||c.dedupe_key,true,false)
 on conflict(dedupe_key) do nothing returning id into opp;
 if opp is null then select id into opp from public.opportunities where dedupe_key='external-ig:'||c.dedupe_key;end if;
 update public.radar_external_candidates set review_status='approved',reviewed_at=now() where id=candidate;
 day_start:=date_trunc('day',now() at time zone 'Asia/Dubai') at time zone 'Asia/Dubai';
 for m in select ms.* from public.memberships ms join public.membership_categories mc on mc.user_id=ms.user_id and mc.category_id=r.category_id where ms.status='active' and ms.payment='confirmed' and ms.expires_on>=(now() at time zone 'Asia/Dubai')::date and r.emirate=any(ms.target_emirates) order by ms.user_id for update of ms loop
 select count(*) into delivered from public.deliveries where user_id=m.user_id and delivered_at>=day_start;
 if delivered<m.delivery_limit then insert into public.deliveries(user_id,opportunity_id) values(m.user_id,opp) on conflict do nothing;end if;
 end loop;
 perform public.refresh_external_report(r.id);return opp;
end;$$;
revoke all on function public.approve_external_candidate(uuid) from public,anon;
grant execute on function public.approve_external_candidate(uuid) to authenticated;
-- Verified source links from businesses' official websites (not leads and not comment access).
insert into public.radar_discovery_profiles(category_id,emirate,username,display_name,evidence_url) values
('interior','Dubai','designnomad.studio','Design Nomad','https://www.designnomad.studio/'),
('interior','Dubai','a2z.interiordesign','A2Z Interior Design','https://a2zinterior.com/'),
('interior','Dubai','sovadesign.ae','SOVA Design','https://sovadesign.ae/'),
('interior','Dubai','zxiinteriors','ZXI Interiors','https://zxi.ae/'),
('interior','Dubai','studio.vipa','Studio Vipa','https://studiovipa.com/'),
('interior','Dubai','ganggaan_','Ganggaan','https://ganggaan.com/'),
('architecture','Dubai','haoarchitect','HAO Architect','https://hao.ae/contact/'),
('architecture','Dubai','estilo.architects','Estilo Architects','https://estilo-architects.com/about-us/'),
('architecture','Dubai','ahazzdesigns','Ahazz Designs','https://www.ahazzdesigns.com/'),
('architecture','Dubai','ganggaan_','Ganggaan','https://ganggaan.com/'),
('landscape','Dubai','reshapelandscapingdubai','Reshape Landscaping','https://reshapelandscaping.ae/CONTACT-US/'),
('landscape','Dubai','secretgardenslandscaping','Secret Gardens','https://secretgardens.ae/services/'),
('landscape','Dubai','wildbloomlandscaping.llc','Wildbloom Landscaping','https://wildbloom-uae.com/'),
('landscape','Dubai','pklandscaping','PK Landscaping','https://pklandscaping.ae/'),
('fitout','Dubai','zxiinteriors','ZXI Interiors and Contracting','https://zxi.ae/'),
('fitout','Dubai','a2z.interiordesign','A2Z Interior Design','https://a2zinterior.com/'),
('villa','Dubai','estilo.architects','Estilo Architects','https://estilo-architects.com/about-us/'),
('villa','Dubai','sovadesign.ae','SOVA Design','https://sovadesign.ae/'),
('kitchen','Dubai','sovadesign.ae','SOVA Design','https://sovadesign.ae/'),
('joinery','Dubai','sovadesign.ae','SOVA Design','https://sovadesign.ae/'),
('joinery','Dubai','zxiinteriors','ZXI Interiors','https://zxi.ae/'),
('pool','Dubai','reshapelandscapingdubai','Reshape Landscaping','https://reshapelandscaping.ae/CONTACT-US/')
on conflict(category_id,emirate,username) do nothing;
-- Additional sources whose own sites establish their service coverage or local presence.
insert into public.radar_discovery_profiles(category_id,emirate,username,display_name,evidence_url) values
('interior','Abu Dhabi','otilia.interiors','OTILIA Interiors','https://www.otiliainteriors.com/'),
('interior','Abu Dhabi','trinity_designers','Trinity Designers','https://www.trinitydesigners.com/'),
('architecture','Abu Dhabi','designlink.ae','DesignLink Architecture','https://www.designlink.ae/'),
('architecture','Abu Dhabi','ardh.ae','Ardh Architects','https://www.ardh.ae/'),
('architecture','Sharjah','eiskal.architects','EISKAL Architects','https://eiskal.com/'),
('interior','Sharjah','aura_design_s','Aura Designers','https://auradesigners.com/'),
('landscape','Abu Dhabi','greenartlandscape.uae','Green Art Landscape','https://www.greenartuae.ae/'),
('landscape','Abu Dhabi','secretgardenslandscaping','Secret Gardens','https://secretgardens.ae/services/'),
('landscape','Sharjah','secretgardenslandscaping','Secret Gardens','https://secretgardens.ae/services/')
on conflict(category_id,emirate,username) do nothing;
insert into public.radar_discovery_profiles(category_id,emirate,username,display_name,evidence_url)
 select category,emirate,'sovadesign.ae','SOVA Design (UAE service coverage)','https://sovadesign.ae/' from unnest(array['interior','villa','kitchen','joinery','fitout']) category cross join unnest(array['Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah']) emirate on conflict(category_id,emirate,username) do nothing;
insert into public.radar_discovery_profiles(category_id,emirate,username,display_name,evidence_url)
 select 'architecture',emirate,'shaam.architects','Shaam Architects (service coverage)','https://www.shaamarchitects.com/' from unnest(array['Dubai','Abu Dhabi','Sharjah','Ras Al Khaimah','Umm Al Quwain','Fujairah']) emirate on conflict(category_id,emirate,username) do nothing;
insert into public.radar_discovery_profiles(category_id,emirate,username,display_name,evidence_url)
 select 'landscape',emirate,'reshapelandscapingdubai','Reshape Landscaping (UAE service coverage)','https://reshapelandscaping.ae/about-us/' from unnest(array['Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah']) emirate on conflict(category_id,emirate,username) do nothing;
commit;
