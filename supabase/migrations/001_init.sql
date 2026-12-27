-- Production schema starter. Apply only to a new Supabase project, then test RLS and RPC permissions.
-- Admin role comes from trusted auth app_metadata, never from user-editable metadata.
create type public.account_status as enum ('pending','active','suspended');
create type public.payment_status as enum ('pending','confirmed');
create type public.pipeline_status as enum ('new','saved','contacted','closed');
create table public.categories (id text primary key, name text unique not null);
insert into public.categories values
('interior','Interior Design'),('villa','Villa Renovation'),('landscape','Landscaping & Garden Design'),('pool','Swimming Pool Construction'),('fitout','Commercial & Office Fit-Out'),('kitchen','Kitchen Renovation'),('bath','Bathroom Renovation'),('joinery','Custom Furniture & Joinery'),('architecture','Architecture & Villa Construction'),('decor','Home Décor & Wall Art');
create table public.memberships (
 user_id uuid primary key references auth.users(id) on delete cascade,
 company text not null, full_name text not null,
 status public.account_status not null default 'pending',
 payment public.payment_status not null default 'pending',
 bank_reference text, annual_price_aed integer not null default 2000 check (annual_price_aed=2000),
 search_limit integer not null default 10 check(search_limit between 0 and 10000),
 delivery_limit integer not null default 5 check(delivery_limit between 0 and 10000),
 expires_on date, whatsapp_enabled boolean not null default false, whatsapp_phone text,
 created_at timestamptz not null default now(),
 check(status!='active' or (payment='confirmed' and expires_on is not null))
);
create table public.membership_categories (
 user_id uuid not null references public.memberships(user_id) on delete cascade,
 category_id text not null references public.categories(id),
 primary key(user_id,category_id)
);
create table public.opportunities (
 id uuid primary key default gen_random_uuid(),
 category_id text not null references public.categories(id),
 comment_text text not null, source_platform text not null default 'instagram',
 reel_url text, comment_url text, source_note text,
 published_at timestamptz not null, discovered_at timestamptz not null default now(),
 score smallint not null check(score between 0 and 100),
 project_title text not null, location text, outreach_draft text,
 dedupe_key text not null unique, verified boolean not null default false,
 is_demo boolean not null default false,
 check(published_at<=discovered_at)
);
create table public.deliveries (
 user_id uuid not null references public.memberships(user_id) on delete cascade,
 opportunity_id uuid not null references public.opportunities(id) on delete cascade,
 delivered_at timestamptz not null default now(),
 pipeline public.pipeline_status not null default 'new',
 primary key(user_id,opportunity_id)
);
create table public.search_runs (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.memberships(user_id) on delete cascade,
 created_at timestamptz not null default now(),
 requested_category text references public.categories(id)
);
create table public.report_previews (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.memberships(user_id) on delete cascade,
 report_day date not null, contents text not null, created_at timestamptz default now(),
 unique(user_id,report_day)
);
create index opportunity_freshness_idx on public.opportunities(category_id,published_at desc);
create index search_limit_idx on public.search_runs(user_id,created_at);
create index delivery_limit_idx on public.deliveries(user_id,delivered_at);
create or replace function public.is_admin() returns boolean language sql stable as $$
 select coalesce(auth.jwt()->'app_metadata'->>'role'='admin',false);
$$;
create or replace function public.is_active_member(uid uuid) returns boolean language sql stable security definer set search_path=public as $$
 select (auth.uid()=uid or public.is_admin()) and exists(select 1 from memberships where user_id=uid and status='active' and payment='confirmed' and expires_on >= (now() at time zone 'Asia/Dubai')::date);
$$;
revoke all on function public.is_active_member(uuid) from public;
grant execute on function public.is_active_member(uuid) to authenticated;
alter table public.categories enable row level security;
alter table public.memberships enable row level security;
alter table public.membership_categories enable row level security;
alter table public.opportunities enable row level security;
alter table public.deliveries enable row level security;
alter table public.search_runs enable row level security;
alter table public.report_previews enable row level security;
create policy "categories readable" on public.categories for select to authenticated using(true);
create policy "membership read" on public.memberships for select to authenticated using(auth.uid()=user_id or public.is_admin());
create policy "admin manages membership" on public.memberships for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "category read" on public.membership_categories for select to authenticated using(auth.uid()=user_id or public.is_admin());
create policy "admin manages category assignments" on public.membership_categories for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "admin manages opportunities" on public.opportunities for all to authenticated using(public.is_admin()) with check(public.is_admin());
create policy "member delivery read" on public.deliveries for select to authenticated using(public.is_admin() or (auth.uid()=user_id and public.is_active_member(auth.uid())));
create policy "member opportunities read" on public.opportunities for select to authenticated using(public.is_active_member(auth.uid()) and verified and not is_demo and published_at>=now()-interval '360 hours' and exists(select 1 from public.deliveries d where d.opportunity_id=opportunities.id and d.user_id=auth.uid()) and exists(select 1 from public.membership_categories mc where mc.user_id=auth.uid() and mc.category_id=opportunities.category_id));
create policy "member searches read" on public.search_runs for select to authenticated using(auth.uid()=user_id or public.is_admin());
create policy "report read" on public.report_previews for select to authenticated using(public.is_admin() or (auth.uid()=user_id and public.is_active_member(auth.uid())));
create policy "admin report management" on public.report_previews for all to authenticated using(public.is_admin()) with check(public.is_admin());
-- User signup creates pending membership from verified identity, with safe server defaults.
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into memberships(user_id,company,full_name) values(new.id,coalesce(new.raw_user_meta_data->>'company','New company'),coalesce(new.raw_user_meta_data->>'full_name','New member'));
 return new;
end;$$;
create trigger handle_new_member after insert on auth.users for each row execute function public.handle_new_user();
-- Prevent clients from altering approval, limits, category assignments, or delivery counts.
create or replace function public.set_member_preferences(phone text, enabled boolean, reference text) returns void language plpgsql security definer set search_path=public as $$
begin
 if auth.uid() is null then raise exception 'Not authenticated'; end if;
 update memberships set whatsapp_phone=phone, whatsapp_enabled=enabled, bank_reference=case when payment='pending' then reference else bank_reference end where user_id=auth.uid();
end;$$;
revoke all on function public.set_member_preferences(text,boolean,text) from public;
grant execute on function public.set_member_preferences(text,boolean,text) to authenticated;
create or replace function public.set_pipeline(opp uuid, new_status public.pipeline_status) returns void language plpgsql security definer set search_path=public as $$
begin
 if not public.is_active_member(auth.uid()) then raise exception 'Inactive membership'; end if;
 update deliveries set pipeline=new_status where user_id=auth.uid() and opportunity_id=opp;
end;$$;
revoke all on function public.set_pipeline(uuid,public.pipeline_status) from public;
grant execute on function public.set_pipeline(uuid,public.pipeline_status) to authenticated;
-- Search allocates only EXISTING, verified opportunities from an authorised data source. No scraping.
-- Lock membership row so concurrent requests cannot exceed daily quotas.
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
 return query
 with candidates as (
  select o.id from opportunities o join membership_categories mc on mc.category_id=o.category_id and mc.user_id=m.user_id
  where o.verified and not o.is_demo and o.published_at>=now()-interval '360 hours' and o.published_at<=now()
  and (requested is null or o.category_id=requested)
  and not exists(select 1 from deliveries d where d.user_id=m.user_id and d.opportunity_id=o.id)
  order by o.published_at desc,o.score desc limit capacity
 )
 insert into deliveries(user_id,opportunity_id) select m.user_id,candidates.id from candidates on conflict do nothing returning opportunity_id;
end;$$;
revoke all on function public.allocate_opportunities(text) from public;
grant execute on function public.allocate_opportunities(text) to authenticated;
