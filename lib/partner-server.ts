import 'server-only';
import {getCloudflareContext} from '@opennextjs/cloudflare';
export async function partnerEnv(){return (await getCloudflareContext({async:true})).env as unknown as Record<string,string>}
export async function partnerPublicRpc<T>(name:string,args:Record<string,unknown>):Promise<T>{
 const e=await partnerEnv();const r=await fetch(e.RADAR_SUPABASE_URL+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:e.RADAR_SUPABASE_PUBLIC_KEY,'Content-Type':'application/json'},body:JSON.stringify(args),cache:'no-store'});
 if(!r.ok)throw Error('Partner request failed');return await r.json() as T;
}
export type Invite={id:string;username:string;category:string;emirate:string};
export async function inviteInfo(token:string){if(!/^[a-f0-9]{64}$/.test(token))return null;return partnerPublicRpc<Invite|null>('partner_invite_info',{p_invite:token})}
