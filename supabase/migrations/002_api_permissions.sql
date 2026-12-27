-- The project disables automatic API grants: expose only RADAR's intended operations.
revoke all on table public.categories, public.memberships, public.membership_categories,
 public.opportunities, public.deliveries, public.search_runs, public.report_previews
 from anon, authenticated;
grant select on table public.categories, public.memberships, public.membership_categories,
 public.opportunities, public.deliveries, public.search_runs, public.report_previews
 to authenticated;
-- Administrator writes remain protected by the existing admin-only RLS policies.
grant insert, update, delete on table public.memberships, public.membership_categories,
 public.opportunities, public.report_previews to authenticated;
revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.is_active_member(uuid) from anon;
revoke all on function public.set_member_preferences(text,boolean,text) from anon;
revoke all on function public.set_pipeline(uuid,public.pipeline_status) from anon;
revoke all on function public.allocate_opportunities(text) from anon;
