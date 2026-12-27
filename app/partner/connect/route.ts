import {NextRequest,NextResponse} from 'next/server';
import {config,configured} from '@/lib/instagram-server';
import {inviteInfo} from '@/lib/partner-server';
export async function POST(req:NextRequest){
 const fail=(status:string)=>NextResponse.redirect(new URL('/partner?status='+status,req.url),303);
 if(req.headers.get('origin')!==req.nextUrl.origin)return fail('invalid-origin');
 const f=await req.formData(),token=String(f.get('invite')||'');
 if(f.get('consent')!=='on')return fail('consent-required');
 try{const invite=await inviteInfo(token);if(!invite)return fail('invite-expired');const c=await config();if(!configured(c))return fail('not-configured');
 const state='partner_'+crypto.randomUUID(),u=new URL('https://www.facebook.com/dialog/oauth');
 u.search=new URLSearchParams({client_id:c.id!,redirect_uri:c.redirect!,response_type:'code',config_id:c.configurationId!,override_default_response_type:'true',display:'popup',prompt:'login',state}).toString();
 const r=NextResponse.redirect(u,303);r.cookies.set('ig_'+state,token,{httpOnly:true,secure:true,sameSite:'lax',path:'/admin/instagram/callback',maxAge:900});return r;
 }catch{return fail('unable-to-start')}
}
