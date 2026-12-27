import { redirect } from 'next/navigation';
import { getSupabase } from '@/lib/supabase/server';
import { config,configured } from '@/lib/instagram-server';
import { InstagramLive } from '@/components/instagram-live';
export default async function InstagramAdmin({searchParams}:{searchParams:Promise<{status?:string}>}){const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();if(!user)redirect('/login');if(user.app_metadata.role!=='admin')redirect('/dashboard');const c=await config();const {data:connection}=await sb.from('instagram_connections').select('username,expires_at').eq('owner_id',user.id).maybeSingle();const status=(await searchParams).status||'';return <InstagramLive configured={configured(c)} connection={connection} status={status} testAvailable={!!(c.testToken&&c.testAccount&&c.testOwner===user.id)}/>}
