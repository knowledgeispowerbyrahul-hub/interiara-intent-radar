import { redirect } from 'next/navigation';
import { getSupabase } from '@/lib/supabase/server';
import { LiveAdmin } from '@/components/live-radar';
export default async function Admin(){const supabase=await getSupabase();const {data:{user}}=await supabase.auth.getUser();if(!user)redirect('/login');if(user.app_metadata.role!=='admin')redirect('/dashboard');return <LiveAdmin email={user.email||''}/>}
