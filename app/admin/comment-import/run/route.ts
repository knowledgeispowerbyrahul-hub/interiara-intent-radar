import {NextRequest,NextResponse} from 'next/server';
import {getSupabase} from '@/lib/supabase/server';
import {EMIRATES,RADAR_CATEGORIES} from '@/lib/discovery';
import {analyzeExport,MAX_FILE_BYTES} from '@/lib/comment-import.mjs';
const select='id,source_reel,source_username,category_id,emirate,counts,candidates,test_only,created_at';
export async function POST(req:NextRequest){
 if(req.headers.get('origin')!==req.nextUrl.origin)return NextResponse.json({error:'Invalid origin'},{status:403});
 const sb=await getSupabase();const {data:{user}}=await sb.auth.getUser();if(!user||user.app_metadata.role!=='admin')return NextResponse.json({error:'Admin required'},{status:403});
 try{
  if(Number(req.headers.get('content-length'))>MAX_FILE_BYTES*2)return NextResponse.json({error:'File too large'},{status:413});
  const body=await req.json();const {raw,format,source,username,category,emirate,authorized,testOnly}=body;
  if(!RADAR_CATEGORIES.some(([id])=>id===category)||!EMIRATES.some(e=>e===emirate)||typeof testOnly!=='boolean'||(!testOnly&&authorized!==true))return NextResponse.json({error:'Select category, emirate and confirm permitted data use.'},{status:400});
  const u=typeof username==='string'?username.trim().replace(/^@/,'').toLowerCase():'';
  if(!/^[a-z0-9_.]{1,30}$/.test(u)||u==='thedubaidigitalguy')return NextResponse.json({error:'Choose an external authorized business source, not your own account.'},{status:400});
  const result=analyzeExport(raw,format,source,emirate);
  const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(raw))),b=>b.toString(16).padStart(2,'0')).join('');
  const {data,error}=await sb.from('radar_comment_imports').insert({owner_id:user.id,source_reel:result.reel,source_username:u,category_id:category,emirate,file_hash:hash,counts:result.counts,candidates:result.candidates,test_only:testOnly}).select(select).single();
  if(error?.code==='23505')return NextResponse.json({error:'This exact export and scope were already imported.'},{status:409});
  if(error)return NextResponse.json({error:'Could not save report.'},{status:500});
  return NextResponse.json(data);
 }catch(e){return NextResponse.json({error:e instanceof SyntaxError?'Invalid JSON export.':e instanceof Error?e.message:'Invalid export.'},{status:400})}
}
