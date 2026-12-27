import { redirect } from 'next/navigation';
import { getSupabase } from '@/lib/supabase/server';
import { LiveRadar } from '@/components/live-radar';
export default async function Dashboard(){const supabase=await getSupabase();const {data:{user}}=await supabase.auth.getUser();if(!user)redirect('/login');return <LiveRadar email={user.email||''} userId={user.id} admin={user.app_metadata.role==='admin'}/>}
