import {redirect} from 'next/navigation';
import {getSupabase} from '@/lib/supabase/server';
import {BuyerAdmin} from '@/components/buyer-request';
export default async function BuyerEnquiries(){const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();if(!user)redirect('/login');if(user.app_metadata.role!=='admin')redirect('/dashboard');return <BuyerAdmin/>}
