begin;
create table public.instagram_partner_sources(
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references auth.users(id) on delete cascade,
 username text not null check(username ~ '^[a-z0-9_.]{1,30}$'), category_id text not null references categories(id),
 emirate text not null check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah')),
 invite_hash bytea, invite_expires timestamptz, status text not null default 'invited' check(status in ('invited','active','access_required','revoked')),
 instagram_user_id text, client_business_id text, configuration_id text, encrypted_token text, expires_at timestamptz,
 consent_at timestamptz, created_at timestamptz not null default now(), last_checked_at timestamptz,
 scan_id uuid, scan_status text, reels_reviewed int not null default 0, comments_reviewed int not null default 0,
 unique(owner_id,username)
);
alter table instagram_partner_sources enable row level security;
revoke all on instagram_partner_sources from public,anon,authenticated;
grant select(id,owner_id,username,category_id,emirate,invite_expires,status,expires_at,consent_at,created_at,last_checked_at,scan_status,reels_reviewed,comments_reviewed) on instagram_partner_sources to authenticated;
create policy "partner admin own rows" on instagram_partner_sources for select to authenticated using(public.is_admin() and owner_id=auth.uid());
create table public.instagram_partner_candidates(
 id uuid primary key default gen_random_uuid(), partner_id uuid not null references instagram_partner_sources(id) on delete cascade,
 comment_hash text not null check(comment_hash ~ '^[0-9a-f]{64}$'), reel_url text not null check(reel_url ~ '^https://www\.instagram\.com/reel/[A-Za-z0-9_-]+/$'),
 enquiry_text text not null check(length(enquiry_text) between 5 and 1000), commented_at timestamptz not null,
 created_at timestamptz not null default now(), unique(partner_id,comment_hash)
);
alter table instagram_partner_candidates enable row level security;
revoke all on instagram_partner_candidates from public,anon,authenticated;
grant select on instagram_partner_candidates to authenticated;
create policy "partner candidate admin only" on instagram_partner_candidates for select to authenticated using(public.is_admin() and exists(select 1 from instagram_partner_sources p where p.id=partner_id and p.owner_id=auth.uid() and p.status='active'));
alter table buyer_requests add column partner_source_id uuid references instagram_partner_sources(id) on delete set null;
create or replace function public.create_partner_invite(p_username text,p_category text,p_emirate text) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare u text:=lower(trim(leading '@' from trim(p_username))); k text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-',''); p uuid;
begin
 if not public.is_admin() then raise exception 'Admin required';end if;
 if u='thedubaidigitalguy' then raise exception 'Personal test account excluded';end if;
 insert into instagram_partner_sources(owner_id,username,category_id,emirate,invite_hash,invite_expires)
 values(auth.uid(),u,p_category,p_emirate,sha256(convert_to(k,'UTF8')),now()+interval '7 days')
 on conflict(owner_id,username) do update set category_id=excluded.category_id,emirate=excluded.emirate,invite_hash=excluded.invite_hash,invite_expires=excluded.invite_expires,status='invited',encrypted_token=null,expires_at=null,scan_status=null,last_checked_at=null,scan_id=null
 where instagram_partner_sources.status<>'active' returning id into p;
 if p is null then raise exception 'Partner already active';end if;
 return jsonb_build_object('id',p,'token',k);
end;$$;
revoke all on function public.create_partner_invite(text,text,text) from public,anon;
grant execute on function public.create_partner_invite(text,text,text) to authenticated;
create or replace function public.partner_invite_info(p_invite text) returns jsonb language sql security definer set search_path=public,pg_temp as $$
 select jsonb_build_object('id',id,'username',username,'category',category_id,'emirate',emirate) from instagram_partner_sources where status='invited' and invite_expires>now() and invite_hash=sha256(convert_to(coalesce(p_invite,''),'UTF8'));
$$;
revoke all on function public.partner_invite_info(text) from public,anon,authenticated;
grant execute on function public.partner_invite_info(text) to anon,authenticated;
create or replace function public.partner_connect_verified(p_key text,p_invite text,p_id text,p_username text,p_business text,p_config text,p_encrypted text,p_expiry timestamptz) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare s radar_scheduler_settings%rowtype; p uuid;
begin
 select * into s from radar_scheduler_settings where enabled and key_hash=sha256(convert_to(coalesce(p_key,''),'UTF8'));
 if not found then raise exception 'Server authorization required';end if;
 if p_id!~'^\d+$' or p_business!~'^\d+$' or p_expiry<=now() or p_expiry>now()+interval '61 days' or length(p_encrypted)<30 then raise exception 'Invalid verified account';end if;
 update instagram_partner_sources set status='active',instagram_user_id=p_id,client_business_id=p_business,configuration_id=p_config,encrypted_token=p_encrypted,expires_at=p_expiry,consent_at=now(),invite_hash=null,invite_expires=null,last_checked_at=null,scan_status=null
 where owner_id=s.owner_id and status='invited' and username=lower(p_username) and invite_expires>now() and invite_hash=sha256(convert_to(coalesce(p_invite,''),'UTF8')) returning id into p;
 if p is null then raise exception 'Partner invitation unavailable or username mismatch';end if;
 return p;
end;$$;
revoke all on function public.partner_connect_verified(text,text,text,text,text,text,text,timestamptz) from public,anon,authenticated;
grant execute on function public.partner_connect_verified(text,text,text,text,text,text,text,timestamptz) to anon;
create or replace function public.revoke_partner_source(p_id uuid) returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not public.is_admin() then raise exception 'Admin required';end if;
 update instagram_partner_sources set status='revoked',encrypted_token=null,invite_hash=null,scan_id=null where id=p_id and owner_id=auth.uid();
 if not found then raise exception 'Partner unavailable';end if;
 delete from instagram_partner_candidates where partner_id=p_id;
end;$$;
revoke all on function public.revoke_partner_source(uuid) from public,anon;
grant execute on function public.revoke_partner_source(uuid) to authenticated;
create or replace function public.partner_worker_claim(p_key text) returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare s radar_scheduler_settings%rowtype; p instagram_partner_sources%rowtype; j uuid:=gen_random_uuid();
begin
 select * into s from radar_scheduler_settings where enabled and key_hash=sha256(convert_to(coalesce(p_key,''),'UTF8')) for update;
 if not found then raise exception 'Scheduler not authorized';end if;
 if not exists(select 1 from auth.users u where u.id=s.owner_id and u.raw_app_meta_data->>'role'='admin') then raise exception 'Scheduler owner not authorized';end if;
 update instagram_partner_sources set status='access_required',encrypted_token=null,scan_id=null,scan_status='reconnect required' where owner_id=s.owner_id and status='active' and expires_at<=now();
 delete from instagram_partner_candidates c using instagram_partner_sources src where c.partner_id=src.id and src.owner_id=s.owner_id and (c.commented_at<now()-interval '15 days' or src.status<>'active');
 select * into p from instagram_partner_sources where owner_id=s.owner_id and status='active' and expires_at>now() and encrypted_token is not null and (last_checked_at is null or last_checked_at<now()-interval '24 hours') order by last_checked_at nulls first,created_at for update skip locked limit 1;
 if not found then return jsonb_build_object('status','no_due_partners');end if;
 update instagram_partner_sources set scan_id=j,last_checked_at=now(),scan_status='scanning' where id=p.id;
 return jsonb_build_object('status','claimed','id',p.id,'scan_id',j,'instagram_user_id',p.instagram_user_id,'encrypted_token',p.encrypted_token,'configuration_id',p.configuration_id);
end;$$;
revoke all on function public.partner_worker_claim(text) from public,anon,authenticated;
grant execute on function public.partner_worker_claim(text) to anon;
create or replace function public.partner_worker_finish(p_key text,p_id uuid,p_scan uuid,p_reels int,p_comments int,p_candidates jsonb,p_status text) returns int language plpgsql security definer set search_path=public,pg_temp as $$
declare s radar_scheduler_settings%rowtype;n int;
begin
 select * into s from radar_scheduler_settings where enabled and key_hash=sha256(convert_to(coalesce(p_key,''),'UTF8')) for update;
 if not found then raise exception 'Scheduler not authorized';end if;
 if p_reels not between 0 and 20 or p_comments not between 0 and 500 or jsonb_typeof(p_candidates)<>'array' or jsonb_array_length(p_candidates)>100 or p_status not in ('complete','partial','access_required','failed') then raise exception 'Invalid scan result';end if;
 update instagram_partner_sources set scan_status=p_status,reels_reviewed=p_reels,comments_reviewed=p_comments,scan_id=null,status=case when p_status='access_required' then 'access_required' else status end,encrypted_token=case when p_status='access_required' then null else encrypted_token end where id=p_id and owner_id=s.owner_id and status='active' and scan_id=p_scan;
 if not found then raise exception 'Scan unavailable';end if;
 if p_status='access_required' then delete from instagram_partner_candidates where partner_id=p_id;return 0;end if;
 insert into instagram_partner_candidates(partner_id,comment_hash,reel_url,enquiry_text,commented_at)
 select p_id,j.comment_hash,j.reel_url,j.enquiry_text,j.commented_at from jsonb_to_recordset(p_candidates) as j(comment_hash text,reel_url text,enquiry_text text,commented_at timestamptz)
 where j.commented_at between now()-interval '15 days' and now() on conflict(partner_id,comment_hash) do nothing;
 get diagnostics n=row_count;return n;
end;$$;
revoke all on function public.partner_worker_finish(text,uuid,uuid,int,int,jsonb,text) from public,anon,authenticated;
grant execute on function public.partner_worker_finish(text,uuid,uuid,int,int,jsonb,text) to anon;
-- Buyer form attribution is opt-in, and is never created from an Instagram comment automatically.
create or replace function public.submit_partner_buyer_request(p_partner uuid,p_category text,p_emirate text,p_title text,p_details text,p_budget text,p_timeframe text,p_consent boolean,p_test boolean default false) returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare rid uuid;
begin
 if not exists(select 1 from instagram_partner_sources where id=p_partner and status='active') then raise exception 'Partner link unavailable';end if;
 rid:=public.submit_buyer_request(p_category,p_emirate,p_title,p_details,p_budget,p_timeframe,p_consent,p_test);
 update buyer_requests set partner_source_id=p_partner where id=rid and buyer_id=auth.uid();
 return rid;
end;$$;
revoke all on function public.submit_partner_buyer_request(uuid,text,text,text,text,text,text,boolean,boolean) from public,anon;
grant execute on function public.submit_partner_buyer_request(uuid,text,text,text,text,text,text,boolean,boolean) to authenticated;
commit;
