import { redirect } from 'next/navigation';
import { getSupabase } from '@/lib/supabase/server';
import { ExternalDiscovery } from '@/components/external-discovery';
export default async function DiscoveryPage(){const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();if(!user)redirect('/login');if(user.app_metadata.role!=='admin')redirect('/dashboard');return <ExternalDiscovery/>}
