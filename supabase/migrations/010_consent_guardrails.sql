begin;
-- The buyer's withdrawal must redact both the queue and any delivered copy.
create or replace function public.withdraw_buyer_request(p_id uuid) returns void
language plpgsql security definer set search_path=public,pg_temp as $$
declare o uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required';end if;
 update buyer_requests set status='withdrawn',email='',details='Request withdrawn by buyer.',project_title='Withdrawn request' where id=p_id and buyer_id=auth.uid() and status<>'withdrawn' returning opportunity_id into o;
 if not found then raise exception 'Request unavailable';end if;
 if o is not null then update opportunities set verified=false,buyer_contact_email=null,comment_text='Withdrawn by buyer',project_title='Withdrawn request',outreach_draft=null where id=o;end if;
end;$$;
create or replace function public.redact_buyer_opportunity_on_delete() returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if old.opportunity_id is not null then update opportunities set verified=false,buyer_contact_email=null,comment_text='Buyer request removed',project_title='Removed request',outreach_draft=null where id=old.opportunity_id;end if;
 return old;
end;$$;
revoke all on function public.redact_buyer_opportunity_on_delete() from public,anon,authenticated;
create trigger redact_buyer_opportunity_before_delete before delete on public.buyer_requests for each row execute function public.redact_buyer_opportunity_on_delete();
-- Queue only requests with matching eligible firms, so unmet demand cannot starve later buyers.
do $migration$
declare def text; clause text:='and (not test_only or status=''approved'') order by created_at'; replacement text:='and (not test_only or status=''approved'') and (case when test_only then exists(select 1 from radar_test_businesses t where t.owner_id=s.owner_id and t.category_id=buyer_requests.category_id and t.emirate=buyer_requests.emirate) else exists(select 1 from memberships ms join membership_categories mc on mc.user_id=ms.user_id and mc.category_id=buyer_requests.category_id where ms.status=''active'' and ms.payment=''confirmed'' and ms.expires_on>=(now() at time zone ''Asia/Dubai'')::date and buyer_requests.emirate=any(ms.target_emirates) and ms.user_id<>buyer_requests.buyer_id and not exists(select 1 from deliveries d where d.user_id=ms.user_id and d.opportunity_id=buyer_requests.opportunity_id) and (select count(*) from deliveries d where d.user_id=ms.user_id and d.delivered_at>=day_start)<ms.delivery_limit) end) order by created_at';
begin
 select pg_get_functiondef('public.process_buyer_queue(text)'::regprocedure) into def;
 if position(clause in def)=0 then raise exception 'Worker queue definition changed';end if;
 def:=replace(def,clause,replacement);
 def:=replace(def,'r.created_at,100,r.project_title','r.created_at,(case when r.budget<>''Not decided'' and r.timeframe<>''Exploring options'' then 85 else 70 end),r.project_title');
 execute def;
end;$migration$;
-- Historical Instagram observations are diagnostics only, no further publication.
revoke execute on function public.approve_external_candidate(uuid) from authenticated;
commit;
