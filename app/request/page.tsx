import {getSupabase} from '@/lib/supabase/server';
import {BuyerRequest} from '@/components/buyer-request';
export default async function RequestPage({searchParams}:{searchParams:Promise<{partner?:string}>}){const p=await searchParams;const partner=/^[a-f0-9-]{36}$/i.test(p.partner||'')?p.partner:undefined;const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();return <BuyerRequest partner={partner} email={user?.email||''} admin={user?.app_metadata.role==='admin'} confirmed={!!user?.email_confirmed_at}/>}
