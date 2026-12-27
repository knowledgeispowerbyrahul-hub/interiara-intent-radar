begin;
create table if not exists public.radar_comment_imports (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null references auth.users(id) on delete cascade,
 source_reel text not null check(source_reel ~ '^https://www\.instagram\.com/reel/[A-Za-z0-9_-]+/$'),
 source_username text not null check(source_username ~ '^[a-z0-9_.]{1,30}$' and source_username <> 'thedubaidigitalguy'),
 category_id text not null references public.categories(id),
 emirate text not null check(emirate in ('Dubai','Abu Dhabi','Sharjah','Ajman','Ras Al Khaimah','Umm Al Quwain','Fujairah')),
 file_hash text not null check(file_hash ~ '^[a-f0-9]{64}$'),
 counts jsonb not null check(jsonb_typeof(counts)='object'),
 candidates jsonb not null check(jsonb_typeof(candidates)='array' and jsonb_array_length(candidates)<=100),
 test_only boolean not null default false,
 created_at timestamptz not null default now(),
 unique(owner_id,file_hash,source_reel,category_id,emirate,test_only)
);
alter table public.radar_comment_imports enable row level security;
revoke all on public.radar_comment_imports from public,anon,authenticated;
grant select,insert on public.radar_comment_imports to authenticated;
create policy "owner admin comment imports read" on public.radar_comment_imports for select to authenticated using(public.is_admin() and owner_id=auth.uid() and created_at>=now()-interval '15 days');
create policy "owner admin comment imports insert" on public.radar_comment_imports for insert to authenticated with check(public.is_admin() and owner_id=auth.uid());
-- Never publish imports to opportunities or deliveries. Only consented buyer requests can be matched.
commit;
