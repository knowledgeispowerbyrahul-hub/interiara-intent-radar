import { NextRequest,NextResponse } from 'next/server';
import { getSupabase } from '@/lib/supabase/server';
import { config,configured,encrypt,graph } from '@/lib/instagram-server';
import {finishPartner} from '@/lib/partner-oauth';
export async function GET(req:NextRequest){
 const state=req.nextUrl.searchParams.get('state');
 if(state?.startsWith('partner_'))return finishPartner(req,state);
 const stateValid=typeof state==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(state);
 const cookieName=stateValid?`ig_oauth_${state}`:null;
 const done=(status:string)=>{const r=NextResponse.redirect(new URL('/admin/instagram?status='+status,req.url));if(cookieName)r.cookies.set(cookieName,'',{path:'/admin/instagram',maxAge:0,httpOnly:true,secure:true,sameSite:'lax'});return r};
 const supabase=await getSupabase();const {data:{user}}=await supabase.auth.getUser();
 if(!user||user.app_metadata.role!=='admin')return done('unauthorized');
 const c=await config();const code=req.nextUrl.searchParams.get('code');
 if(!configured(c))return done('not-configured');
 if(req.nextUrl.searchParams.has('error'))return done('meta-denied');
 if(!cookieName)return done('state-missing');
 if(req.cookies.get(cookieName)?.value!==user.id)return done('state-expired');
 if(!code)return done('code-missing');
 try{
  const tokenUrl=new URL('https://graph.facebook.com/'+c.version+'/oauth/access_token');
  tokenUrl.search=new URLSearchParams({client_id:c.id!,client_secret:c.secret!,code:code.replace(/#_$/,'')}).toString();
  const response=await fetch(tokenUrl.toString(),{headers:{'Accept':'application/json','Cache-Control':'no-store'},redirect:'manual',signal:AbortSignal.timeout(15000)});
  if(!response.ok)return done('exchange-failed');
  const result=await response.json() as {access_token?:string;expires_in?:number};
  if(!result.access_token)return done('exchange-failed');
  const token=result.access_token;
  const business=await graph<{client_business_id?:string;id?:string}>('me',{fields:'client_business_id'},token,c.version);
  const accounts=await graph<{data?:Array<{id:string;username:string}>;paging?:{next?:string}}>('me/assigned_instagram_accounts',{fields:'id,username',limit:'2'},token,c.version);
  if(!business.client_business_id||!/^\d+$/.test(business.client_business_id))return done('business-unavailable');
  if(!accounts.data?.length)return done('no-instagram-account');
  // This admin-only workspace intentionally supports one selected account, not arbitrary business assets.
  if(accounts.data.length!==1||accounts.paging?.next)return done('select-one-account');
  const account=accounts.data[0];if(!/^\d+$/.test(account.id)||!account.username)return done('no-instagram-account');
  const expires=typeof result.expires_in==='number'&&result.expires_in>0?Math.min(result.expires_in,60*86400):60*86400;
  const {error}=await supabase.from('instagram_connections').upsert({owner_id:user.id,instagram_user_id:account.id,username:account.username,client_business_id:business.client_business_id,configuration_id:c.configurationId,encrypted_token:await encrypt(token,c.encryption!,user.id),expires_at:new Date(Date.now()+expires*1000).toISOString(),updated_at:new Date().toISOString()});
  if(error)return done('storage-failed');return done('connected');
 }catch{return done('exchange-failed')}
}
