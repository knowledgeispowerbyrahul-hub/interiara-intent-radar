-- Metadata for official Meta Unified Login; retain existing RLS and encrypted token storage.
alter table public.instagram_connections
  add column if not exists client_business_id text,
  add column if not exists configuration_id text;
