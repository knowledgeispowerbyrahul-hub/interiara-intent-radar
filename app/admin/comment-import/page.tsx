import {redirect} from 'next/navigation';
import {getSupabase} from '@/lib/supabase/server';
import {CommentImport} from '@/components/comment-import';
export default async function Page(){const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();if(!user)redirect('/login');if(user.app_metadata.role!=='admin')redirect('/dashboard');return <CommentImport/>}
