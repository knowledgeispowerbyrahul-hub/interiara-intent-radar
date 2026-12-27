import { NextRequest, NextResponse } from 'next/server';
import { getSupabase } from '@/lib/supabase/server';
import { config, configured, encrypt, graph } from '@/lib/instagram-server';

// Owner-only development fallback; credentials never enter the browser or client bundle.
export async function POST(req: NextRequest) {
  const fail = (error: string, status = 400) => NextResponse.json({error}, {status});
  if (req.headers.get('origin') !== req.nextUrl.origin) return fail('Invalid origin', 403);
  const sb = await getSupabase();
  const {data:{user}} = await sb.auth.getUser();
  const c = await config();
  if (!user || user.app_metadata.role !== 'admin' || user.id !== c.testOwner) return fail('Test owner only', 403);
  if (!configured(c) || !c.testToken || !c.testAccount || !/^\d+$/.test(c.testAccount)) return fail('Test connection is not configured', 503);
  const token = c.testToken;
  let stage = 'token verification';
  try {
    // This token was issued by the official app dashboard, not supplied by a client.
    // Verify the actual business/account/media endpoints before relying on it.
    stage = 'business verification';
    const business = await graph<{client_business_id?:string}>('me',{fields:'client_business_id'},token,c.version);
    if (!business.client_business_id || !/^\d+$/.test(business.client_business_id)) return fail('Meta did not return an authorized business',502);
    stage = 'account verification';
    const accounts=await graph<{data?:Array<{id:string;username:string}>;paging?:{next?:string}}>('me/assigned_instagram_accounts',{fields:'id,username',limit:'2'},token,c.version);
    if (accounts.data?.length !== 1 || accounts.paging?.next || accounts.data[0].id !== c.testAccount || !accounts.data[0].username) return fail('Meta did not return exactly the approved Instagram account',502);
    stage = 'posts verification';
    const media=await graph<{data?:Array<{id:string}>}>(`${c.testAccount}/media`,{fields:'id',limit:'1'},token,c.version);
    if(media.data?.[0]?.id && /^\d+$/.test(media.data[0].id)){stage='comments verification';await graph<{data?:unknown[]}>(`${media.data[0].id}/comments`,{fields:'id',limit:'1'},token,c.version);}
    const now=Date.now();
    let expires=now+86400000; // Explicitly short local test lifetime, not a production connection.
    try {
      const debug=await graph<{data?:{app_id?:string;is_valid?:boolean;expires_at?:number;data_access_expires_at?:number;scopes?:string[]}}>('debug_token',{input_token:token},`${c.id}|${c.secret}`,c.version);
      const d=debug.data;
      if(!d?.is_valid||String(d.app_id)!==c.id)return fail('Meta did not verify this token for the Radar app',502);
      if(d.scopes&&(!d.scopes.includes('instagram_basic')||!d.scopes.includes('instagram_manage_comments')))return fail('Token is missing the approved posts and comments permissions',502);
      for(const epoch of [d.expires_at,d.data_access_expires_at])if(typeof epoch==='number'&&epoch>0)expires=Math.min(expires,epoch*1000);
    }catch{/* Dashboard-issued token already verified against actual owner/account and media endpoints. Keep a 24-hour local test limit. */}
    if(expires<=now)return fail('Test token has expired',502);
    stage = 'secure database storage';
    const {error} = await sb.from('instagram_connections').upsert({owner_id:user.id,instagram_user_id:c.testAccount,username:accounts.data[0].username,client_business_id:business.client_business_id,configuration_id:c.configurationId,encrypted_token:await encrypt(token,c.encryption!,user.id),expires_at:new Date(expires).toISOString(),updated_at:new Date().toISOString()});
    if (error) return fail('Verified account could not be stored',500);
    return NextResponse.json({ok:true});
  } catch(e) {
    const safe = e instanceof Error && /^Instagram request failed \((?:\d+(?:; Meta \d+(?:\/\d+)?)?|timeout|network failure|cache option failure|header failure|runtime failure|invalid response)\)$/.test(e.message) ? ` (${e.message})` : '';
    return fail(`Official test connection failed at ${stage}${safe}.`,502);
  }
}
