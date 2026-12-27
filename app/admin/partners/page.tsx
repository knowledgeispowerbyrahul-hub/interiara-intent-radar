import {redirect} from 'next/navigation';
import {getSupabase} from '@/lib/supabase/server';
import {PartnerAdmin} from '@/components/partner-admin';
export default async function Partners({searchParams}:{searchParams:Promise<{username?:string;category?:string;emirate?:string}>}){const defaults=await searchParams;const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();if(!user)redirect('/login');if(user.app_metadata.role!=='admin')redirect('/dashboard');return <PartnerAdmin defaults={defaults}/>}
