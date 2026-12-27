import 'server-only';
import { getCloudflareContext } from '@opennextjs/cloudflare';
export async function config(){let runtime:Record<string,string|undefined>={};try{runtime=(await getCloudflareContext({async:true})).env as unknown as Record<string,string|undefined>}catch{}const env=(key:string)=>runtime[key]||process.env[key];return {id:env('INSTAGRAM_APP_ID'),configurationId:env('INSTAGRAM_CONFIG_ID'),secret:env('INSTAGRAM_APP_SECRET'),encryption:env('INSTAGRAM_TOKEN_KEY'),redirect:env('INSTAGRAM_REDIRECT_URI'),version:env('INSTAGRAM_API_VERSION')||'v27.0',testToken:env('INSTAGRAM_TEST_ACCESS_TOKEN'),testOwner:env('INSTAGRAM_TEST_OWNER_ID'),testAccount:env('INSTAGRAM_TEST_ACCOUNT_ID')}}
export function configured(c:Awaited<ReturnType<typeof config>>){return !!(c.id&&c.configurationId&&c.secret&&c.encryption&&c.redirect&&/^v\d+\.0$/.test(c.version))}
function bytes(s:string){return new TextEncoder().encode(s)}
async function key(secret:string){const raw=Buffer.from(secret,'base64');if(raw.length!==32)throw new Error('Invalid encryption key');return crypto.subtle.importKey('raw',new Uint8Array(raw),{name:'AES-GCM'},false,['encrypt','decrypt'])}
export async function encrypt(token:string,secret:string,owner:string){const iv=crypto.getRandomValues(new Uint8Array(12));const enc=await crypto.subtle.encrypt({name:'AES-GCM',iv,additionalData:bytes(owner)},await key(secret),bytes(token));return `${Buffer.from(iv).toString('base64')}.${Buffer.from(enc).toString('base64')}`}
export async function decrypt(cipher:string,secret:string,owner:string){const [iv,enc]=cipher.split('.');const plain=await crypto.subtle.decrypt({name:'AES-GCM',iv:new Uint8Array(Buffer.from(iv,'base64')),additionalData:bytes(owner)},await key(secret),new Uint8Array(Buffer.from(enc,'base64')));return new TextDecoder().decode(plain)}
export async function graph<T>(path:string,params:Record<string,string>,token:string,version:string):Promise<T>{
 if(!/^v\d+\.0$/.test(version)||!/^\/?[a-zA-Z0-9_/]+$/.test(path))throw new Error('Invalid Instagram endpoint');
 const u=new URL(`https://graph.facebook.com/${version}/${path.replace(/^\//,'')}`);
 for(const [k,v] of Object.entries(params))u.searchParams.set(k,v);
 const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),15000);
 try {
  let r:Response;
  try {r=await fetch(u.toString(),{headers:{Authorization:`Bearer ${token}`,'Accept':'application/json','Cache-Control':'no-store'},redirect:'manual',signal:controller.signal})}
  catch(e){const m=e instanceof Error?e.message:'';const safe=/timeout|abort/i.test(m)?'timeout':/network|fetch|connect|socket|dns|tls/i.test(m)?'network failure':/cache/i.test(m)?'cache option failure':/header/i.test(m)?'header failure':'runtime failure';throw new Error('Instagram request failed ('+safe+')')}
  if(!r.ok){let details='';try{const body=await r.json() as {error?:{code?:number;error_subcode?:number}};if(Number.isInteger(body.error?.code))details=`; Meta ${body.error?.code}`;if(Number.isInteger(body.error?.error_subcode))details+=`/${body.error?.error_subcode}`}catch{}throw new Error(`Instagram request failed (${r.status}${details})`)}
  try{return await r.json() as T}catch{throw new Error('Instagram request failed (invalid response)')}
 }finally{clearTimeout(timer)}
}
