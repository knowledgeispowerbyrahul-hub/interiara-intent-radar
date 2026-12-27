import 'server-only';
import {NextRequest,NextResponse} from 'next/server';
import {config,configured,encrypt,graph} from '@/lib/instagram-server';
import {inviteInfo,partnerEnv,partnerPublicRpc} from '@/lib/partner-server';
export async function finishPartner(req:NextRequest,state:string){
 const cookie='ig_'+state;
 const done=(status:string)=>{const r=NextResponse.redirect(new URL('/partner?status='+status,req.url));r.cookies.set(cookie,'',{httpOnly:true,secure:true,sameSite:'lax',path:'/admin/instagram/callback',maxAge:0});return r};
 if(!/^partner_[a-f0-9-]{36}$/i.test(state))return done('invalid-state');
 const inviteToken=req.cookies.get(cookie)?.value||'',code=req.nextUrl.searchParams.get('code');if(!code||req.nextUrl.searchParams.has('error'))return done('meta-denied');
 try{
  const invite=await inviteInfo(inviteToken);if(!invite)return done('invite-expired');
  const c=await config();if(!configured(c))return done('not-configured');
  const u=new URL('https://graph.facebook.com/'+c.version+'/oauth/access_token');u.search=new URLSearchParams({client_id:c.id!,client_secret:c.secret!,redirect_uri:c.redirect!,code}).toString();
  const r=await fetch(u.toString(),{headers:{Accept:'application/json'},redirect:'manual',signal:AbortSignal.timeout(15000)});if(!r.ok)return done('exchange-failed');const data=await r.json() as {access_token?:string;expires_in?:number};if(!data.access_token)return done('exchange-failed');
  const token=data.access_token;
  const dbg=await graph<{data?:{app_id?:string;is_valid?:boolean;expires_at?:number;data_access_expires_at?:number;scopes?:string[]}}>('debug_token',{input_token:token},c.id+'|'+c.secret,c.version);
  const d=dbg.data;if(!d?.is_valid||String(d.app_id)!==c.id||!d.scopes?.includes('instagram_basic')||!d.scopes?.includes('instagram_manage_comments'))return done('permissions-unavailable');
  const biz=await graph<{client_business_id?:string}>('me',{fields:'client_business_id'},token,c.version);
  const accounts=await graph<{data?:{id:string;username:string}[];paging?:{next?:string}}>('me/assigned_instagram_accounts',{fields:'id,username',limit:'2'},token,c.version);
  const account=accounts.data?.[0];if(accounts.data?.length!==1||accounts.paging?.next||!account||account.username.toLowerCase()!==invite.username||account.id===c.testAccount||!biz.client_business_id)return done('wrong-or-unapproved-account');
  const media=await graph<{data?:{id:string}[]}>(account.id+'/media',{fields:'id',limit:'1'},token,c.version);
  if(media.data?.[0])await graph<{data?:unknown[]}>(media.data[0].id+'/comments',{fields:'id',limit:'1'},token,c.version);
  let expiration=Date.now()+60*86400000;if(data.expires_in&&data.expires_in>0)expiration=Math.min(expiration,Date.now()+data.expires_in*1000);
  for(const exp of [d.expires_at,d.data_access_expires_at])if(exp&&exp>0)expiration=Math.min(expiration,exp*1000);
  if(expiration<=Date.now())return done('token-expired');
  const env=await partnerEnv();
  await partnerPublicRpc('partner_connect_verified',{p_key:env.RADAR_SCHEDULER_KEY,p_invite:inviteToken,p_id:account.id,p_username:account.username,p_business:biz.client_business_id,p_config:c.configurationId,p_encrypted:await encrypt(token,c.encryption!,invite.id),p_expiry:new Date(expiration).toISOString()});
  return done('connected');
 }catch{return done('authorization-failed')}
}
