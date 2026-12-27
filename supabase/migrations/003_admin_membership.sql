-- Update membership and category assignments atomically with existing RLS enforcement.
create or replace function public.admin_update_membership(target uuid, new_status public.account_status, new_payment public.payment_status, new_search_limit integer, new_delivery_limit integer, new_expiry date, category_ids text[])
returns void language plpgsql security invoker set search_path=public as $$
begin
 if not public.is_admin() then raise exception 'Admin access required'; end if;
 if new_status='active' and (new_payment<>'confirmed' or new_expiry is null or new_expiry < (now() at time zone 'Asia/Dubai')::date) then raise exception 'Confirm payment and valid expiry before activation'; end if;
 update public.memberships set status=new_status,payment=new_payment,search_limit=new_search_limit,delivery_limit=new_delivery_limit,expires_on=new_expiry where user_id=target;
 if not found then raise exception 'Membership not found'; end if;
 delete from public.membership_categories where user_id=target;
 insert into public.membership_categories(user_id,category_id) select target, id from (select distinct unnest(coalesce(category_ids,array[]::text[])) as id) c;
end; $$;
revoke all on function public.admin_update_membership(uuid,public.account_status,public.payment_status,integer,integer,date,text[]) from public,anon;
grant execute on function public.admin_update_membership(uuid,public.account_status,public.payment_status,integer,integer,date,text[]) to authenticated;
