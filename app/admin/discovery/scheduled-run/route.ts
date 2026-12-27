import { NextRequest,NextResponse } from 'next/server';
import {getCloudflareContext} from '@opennextjs/cloudflare';
import {getSupabase} from '@/lib/supabase/server';
import {runScheduled} from '../../../../radar-scheduler.mjs';
export async function POST(req:NextRequest){
 if(req.headers.get('origin')!==req.nextUrl.origin)return NextResponse.json({error:'Invalid origin'},{status:403});
 const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();
 if(!user||user.app_metadata.role!=='admin')return NextResponse.json({error:'Admin required'},{status:403});
 try{
  const env=(await getCloudflareContext({async:true})).env as unknown as Record<string,string>;
  // Only the configured scheduler owner can initiate a scheduled job from the dashboard.
  if(user.id!==(env.RADAR_SCHEDULER_OWNER_ID||env.INSTAGRAM_TEST_OWNER_ID))return NextResponse.json({error:'Scheduler owner required'},{status:403});
  const status=await runScheduled(env);
  return NextResponse.json({status});
 }catch{return NextResponse.json({error:'Cloudflare scheduled job failed. Check worker logs.'},{status:500});}
}
