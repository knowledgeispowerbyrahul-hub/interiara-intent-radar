begin;
-- First-party, email-verified requests. No Instagram data, no automatic contact messages.
create table public.buyer_requests (
 id uuid primary key default gen_random_uuid(), buyer_id uuid not null references auth.users(id) on delete cascade,
 email text not null, category_id text not null references public.categories(id),
 emirate text not null check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah')),
 project_title text not null check(length(project_title) between 5 and 100),
 details text not null check(length(details) between 20 and 1500),
 budget text not null check(budget in ('Under AED 10,000','AED 10,000–50,000','AED 50,000–150,000','AED 150,000+','Not decided')),
 timeframe text not null check(timeframe in ('Immediately','Within 1 month','Within 3 months','Exploring options')),
 consent_version text not null default 'buyer-match-v1', consent_at timestamptz not null default now(),
 status text not null default 'pending' check(status in ('pending','approved','matched','rejected','withdrawn')),
 test_only boolean not null default false, matched_count integer not null default 0 check(matched_count between 0 and 3),
 opportunity_id uuid unique references public.opportunities(id) on delete set null,
 created_at timestamptz not null default now(), reviewed_at timestamptz, reviewed_by uuid references auth.users(id)
);
alter table public.buyer_requests enable row level security;
revoke all on public.buyer_requests from public,anon,authenticated;
grant select on public.buyer_requests to authenticated;
create policy "buyer or administrator read" on public.buyer_requests for select to authenticated using(buyer_id=auth.uid() or public.is_admin());
create index buyer_queue_idx on public.buyer_requests(status,created_at);
alter table public.opportunities add column buyer_contact_email text;
alter table public.radar_scheduler_settings add column consent_heartbeat timestamptz, add column consent_status text;
-- Create real enquiries only for a confirmed authenticated address. Admin-only test data is isolated.
create or replace function public.submit_buyer_request(p_category text,p_emirate text,p_title text,p_details text,p_budget text,p_timeframe text,p_consent boolean,p_test boolean default false) returns uuid
language plpgsql security definer set search_path=public,pg_temp as $$
declare uid uuid:=auth.uid(); addr text; result uuid;
begin
 if uid is null or p_consent is distinct from true then raise exception 'Verified email and consent required';end if;
 if p_test and not public.is_admin() then raise exception 'Admin test only';end if;
 select email into addr from auth.users where id=uid and email_confirmed_at is not null for update;
 if addr is null then raise exception 'Verify your email first';end if;
 if (select count(*) from buyer_requests where buyer_id=uid and created_at>now()-interval '24 hours')>=3 then raise exception 'Daily request limit reached';end if;
 if exists(select 1 from buyer_requests where buyer_id=uid and category_id=p_category and emirate=p_emirate and lower(project_title)=lower(trim(p_title)) and status not in ('rejected','withdrawn') and created_at>now()-interval '15 days') then raise exception 'Similar request already submitted';end if;
 insert into buyer_requests(buyer_id,email,category_id,emirate,project_title,details,budget,timeframe,test_only)
 values(uid,addr,p_category,p_emirate,trim(p_title),trim(p_details),p_budget,p_timeframe,coalesce(p_test,false)) returning id into result;
 return result;
end;$$;
revoke all on function public.submit_buyer_request(text,text,text,text,text,text,boolean,boolean) from public,anon;
grant execute on function public.submit_buyer_request(text,text,text,text,text,text,boolean,boolean) to authenticated;
create or replace function public.review_buyer_request(p_id uuid,p_approve boolean) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_admin() then raise exception 'Admin required';end if;
 update buyer_requests set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=auth.uid(),reviewed_at=now() where id=p_id and status='pending' and created_at>=now()-interval '15 days';
 if not found then raise exception 'Request unavailable or stale';end if;
end;$$;
revoke all on function public.review_buyer_request(uuid,boolean) from public,anon;
grant execute on function public.review_buyer_request(uuid,boolean) to authenticated;
create or replace function public.withdraw_buyer_request(p_id uuid) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare o uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required';end if;
 update buyer_requests set status='withdrawn',email='',details='Withdrawn by buyer',project_title='Withdrawn request' where id=p_id and buyer_id=auth.uid() and status<>'withdrawn' returning opportunity_id into o;
 if not found then raise exception 'Request unavailable';end if;
 if o is not null then update opportunities set verified=false,buyer_contact_email=null,comment_text='Withdrawn by buyer',project_title='Withdrawn request',outreach_draft=null where id=o;end if;
end;$$;
revoke all on function public.withdraw_buyer_request(uuid) from public,anon;
grant execute on function public.withdraw_buyer_request(uuid) to authenticated;
-- Prevent unrestricted customer pull allocation of first-party requests. The bounded worker owns matching.
do $migration$
declare def text; needle text:='where o.verified and not o.is_demo'; replacement text:='where o.verified and not o.is_demo and o.source_platform <> ''interiara_enquiry''';
begin
 select pg_get_functiondef('public.allocate_opportunities(text)'::regprocedure) into def;
 if position(needle in def)=0 then raise exception 'Allocator changed; review migration';end if;
 execute replace(def,needle,replacement);
end;$migration$;
create or replace function public.process_buyer_queue(p_key text) returns jsonb
language plpgsql security definer set search_path=public,pg_temp as $$
declare s radar_scheduler_settings%rowtype;r buyer_requests%rowtype;m memberships%rowtype;o uuid;n integer; processed integer:=0;delivered integer:=0;tests integer:=0;day_start timestamptz;added integer;
begin
 select * into s from radar_scheduler_settings where enabled and key_hash=sha256(convert_to(coalesce(p_key,''),'UTF8')) for update;
 if not found then raise exception 'Scheduler not authorized';end if;
 if not exists(select 1 from auth.users u where u.id=s.owner_id and u.raw_app_meta_data->>'role'='admin') then raise exception 'Scheduler owner not authorized';end if;
 day_start:=date_trunc('day',now() at time zone 'Asia/Dubai') at time zone 'Asia/Dubai';
 for r in select * from buyer_requests where status in ('approved','matched') and matched_count<3 and created_at>=now()-interval '15 days' and (not test_only or status='approved') order by created_at limit 25 for update skip locked loop
  processed:=processed+1; n:=r.matched_count;
  if r.test_only then
   select least(3,count(*)::integer) into n from radar_test_businesses where owner_id=s.owner_id and category_id=r.category_id and emirate=r.emirate;
   update buyer_requests set matched_count=n,status=case when n>0 then 'matched' else 'approved' end where id=r.id; tests:=tests+n;continue;
  end if;
  o:=r.opportunity_id;
  for m in select ms.* from memberships ms join membership_categories mc on mc.user_id=ms.user_id and mc.category_id=r.category_id where ms.status='active' and ms.payment='confirmed' and ms.expires_on>=(now() at time zone 'Asia/Dubai')::date and r.emirate=any(ms.target_emirates) and ms.user_id<>r.buyer_id order by ms.user_id for update of ms loop
   exit when n>=3;
   if (select count(*) from deliveries d where d.user_id=m.user_id and d.delivered_at>=day_start)>=m.delivery_limit then continue;end if;
   if o is null then
    insert into opportunities(category_id,comment_text,source_platform,source_note,published_at,score,project_title,location,emirate,dedupe_key,verified,is_demo,buyer_contact_email)
    values(r.category_id,r.details||E'\nBudget: '||r.budget||E'\nTiming: '||r.timeframe,'interiara_enquiry','Buyer directly opted in; email verified; admin reviewed',r.created_at,100,r.project_title,r.emirate,r.emirate,'buyer:'||r.id::text,true,false,r.email) returning id into o;
   end if;
   insert into deliveries(user_id,opportunity_id) values(m.user_id,o) on conflict do nothing;
   get diagnostics added=row_count;
   n:=n+added; delivered:=delivered+added;
  end loop;
  update buyer_requests set opportunity_id=o,matched_count=n,status=case when n>0 then 'matched' else 'approved' end where id=r.id;
 end loop;
 update radar_scheduler_settings set consent_heartbeat=now(),consent_status='completed' where owner_id=s.owner_id;
 return jsonb_build_object('processed',processed,'delivered',delivered,'test_matches',tests,'status','completed');
end;$$;
revoke all on function public.process_buyer_queue(text) from public,anon,authenticated;
grant execute on function public.process_buyer_queue(text) to anon;
commit;
