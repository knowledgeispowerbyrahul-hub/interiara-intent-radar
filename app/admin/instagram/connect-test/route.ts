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
    // Inspect the token with the app's credentials, but never expose token or provider error bodies.
    const debug = await graph<{data?:{app_id?:string;is_valid?:boolean;expires_at?:number;data_access_expires_at?:number;scopes?:string[]}}> ('debug_token', {input_token:token}, `${c.id}|${c.secret}`, c.version);
    const d = debug.data;
    if (!d?.is_valid || String(d.app_id) !== c.id) return fail('Meta did not verify this token for the Radar app', 502);
    if (!d.scopes?.includes('instagram_basic') || !d.scopes.includes('instagram_manage_comments')) return fail('Token is missing the approved posts and comments permissions', 502);
    stage = 'business verification';
    const business = await graph<{client_business_id?:string}>('me',{fields:'client_business_id'},token,c.version);
    if (!business.client_business_id || !/^\d+$/.test(business.client_business_id)) return fail('Meta did not return an authorized business',502);
    stage = 'account verification';
    const accounts=await graph<{data?:Array<{id:string;username:string}>;paging?:{next?:string}}>('me/assigned_instagram_accounts',{fields:'id,username',limit:'2'},token,c.version);
    if (accounts.data?.length !== 1 || accounts.paging?.next || accounts.data[0].id !== c.testAccount || !accounts.data[0].username) return fail('Meta did not return exactly the approved Instagram account',502);
    stage = 'posts verification';
    await graph<{data?:unknown[]}>(`${c.testAccount}/media`,{fields:'id',limit:'1'},token,c.version);
    const now = Date.now();
    const limits = [now+60*86400000];
    for (const epoch of [d.expires_at,d.data_access_expires_at]) if (typeof epoch==='number'&&epoch>0) limits.push(epoch*1000);
    if (limits.length===1) limits.push(now+86400000); // Conservative testing lifetime when Meta returns no expiry.
    const expires = Math.min(...limits);
    if (expires<=now) return fail('Test token has expired',502);
    stage = 'secure database storage';
    const {error} = await sb.from('instagram_connections').upsert({owner_id:user.id,instagram_user_id:c.testAccount,username:accounts.data[0].username,client_business_id:business.client_business_id,configuration_id:c.configurationId,encrypted_token:await encrypt(token,c.encryption!,user.id),expires_at:new Date(expires).toISOString(),updated_at:new Date().toISOString()});
    if (error) return fail('Verified account could not be stored',500);
    return NextResponse.json({ok:true});
  } catch(e) {
    const safe = e instanceof Error && /^Instagram request failed \(\d+\)$/.test(e.message) ? ` (${e.message})` : '';
    return fail(`Official test connection failed at ${stage}${safe}.`,502);
  }
}
