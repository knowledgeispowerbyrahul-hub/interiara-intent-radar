import {getSupabase} from '@/lib/supabase/server';
import {BuyerRequest} from '@/components/buyer-request';
export default async function RequestPage(){const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();return <BuyerRequest email={user?.email||''} admin={user?.app_metadata.role==='admin'} confirmed={!!user?.email_confirmed_at}/>}
