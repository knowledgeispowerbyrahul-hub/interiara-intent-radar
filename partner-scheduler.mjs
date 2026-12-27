const bytes=s=>new TextEncoder().encode(s), decode=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
async function rpc(env,name,args){const r=await fetch(env.RADAR_SUPABASE_URL+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:env.RADAR_SUPABASE_PUBLIC_KEY,'Content-Type':'application/json'},body:JSON.stringify({p_key:env.RADAR_SCHEDULER_KEY,...args})});if(!r.ok)throw Error('Partner RPC failed ('+r.status+')');return r.json()}
async function decrypt(cipher,secret,owner){const [iv,enc]=cipher.split('.');const key=await crypto.subtle.importKey('raw',decode(secret),'AES-GCM',false,['decrypt']);return new TextDecoder().decode(await crypto.subtle.decrypt({name:'AES-GCM',iv:decode(iv),additionalData:bytes(owner)},key,decode(enc)))}
async function graph(env,path,fields,token){
 if(!/^\d+\/(media|comments)$/.test(path)||!/^v\d+\.0$/.test(env.INSTAGRAM_API_VERSION||'v27.0'))throw Error('Invalid authorized endpoint');
 const u=new URL('https://graph.facebook.com/'+(env.INSTAGRAM_API_VERSION||'v27.0')+'/'+path);
 for(const [k,v] of Object.entries(fields))u.searchParams.set(k,String(v));
 const r=await fetch(u.toString(),{headers:{Authorization:'Bearer '+token,Accept:'application/json'},redirect:'manual',signal:AbortSignal.timeout(10000)});let data;try{data=await r.json()}catch{throw Error('Invalid Graph response')}if(!r.ok)throw Object.assign(Error('Meta error'),{code:Number(data.error?.code)});return data
}
const buying=/\b(looking for|need (an?|someone|interior|designer|contractor)|quote|quotation|price|budget|cost|how much|available|renovat(e|ion)|design my|contact|can you|want to|interested in)\b|سعر|كم السعر|أحتاج|احتاج|تصميم|تواصل|تكلفة/i;
const noise=/\b(follow me|dm me for promotion|collab|great work|amazing work|hiring me|available for work|crypto|investment)\b/i;
const redact=s=>String(s).replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi,'[contact removed]').replace(/(?:\+?\d[\s().-]*){7,}/g,'[contact removed]').trim().slice(0,1000);
const recent=s=>Number.isFinite(Date.parse(s))&&Date.parse(s)<=Date.now()&&Date.parse(s)>=Date.now()-15*86400000;
export async function runPartnerScheduled(env){
 if(!env.RADAR_SCHEDULER_KEY||!env.RADAR_SUPABASE_URL||!env.RADAR_SUPABASE_PUBLIC_KEY)return {status:'configuration_required'};
 const job=await rpc(env,'partner_worker_claim',{});if(job.status!=='claimed')return job;
 let reels=0,comments=0,status='complete';const candidates=[];
 try{
  if(job.configuration_id!==env.INSTAGRAM_CONFIG_ID||job.instagram_user_id===env.INSTAGRAM_TEST_ACCOUNT_ID)throw Object.assign(Error('Connection unavailable'),{code:10});
  const token=await decrypt(job.encrypted_token,env.INSTAGRAM_TOKEN_KEY,job.id);
  const response=await graph(env,job.instagram_user_id+'/media',{fields:'id,permalink,media_product_type',limit:50},token);
  const media=(response.data||[]).filter(x=>x.media_product_type==='REELS'&&/^\d+$/.test(x.id));if(media.length>20||response.paging?.next)status='partial';
  for(let i=0;i<Math.min(media.length,20);i+=4){
   const group=media.slice(i,Math.min(i+4,20));
   const out=await Promise.allSettled(group.map(async item=>({item,data:await graph(env,item.id+'/comments',{fields:'id,text,timestamp',limit:25},token)})));
   for(const o of out){
    if(o.status==='rejected'){if([10,190,200].includes(o.reason?.code))status='access_required';else if(status!=='access_required')status='partial';continue;}
    const {item,data}=o.value;let url;try{const u=new URL(item.permalink);if(u.protocol!=='https:'||!['instagram.com','www.instagram.com'].includes(u.hostname)||!/^\/reel\/[A-Za-z0-9_-]+\/?$/.test(u.pathname))continue;url='https://www.instagram.com'+u.pathname.replace(/\/$/,'')+'/';}catch{continue;}
    reels++;if(data.paging?.next&&status!=='access_required')status='partial';
    for(const c of (data.data||[]).slice(0,25)){
     comments++;const text=redact(c.text||'');if(candidates.length>=100||!c.id||text.length<5||!recent(c.timestamp)||!buying.test(text)||noise.test(text))continue;
     const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes(job.id+':'+c.id))),b=>b.toString(16).padStart(2,'0')).join('');
     candidates.push({comment_hash:hash,reel_url:url,enquiry_text:text,commented_at:new Date(c.timestamp).toISOString()});
    }
   }
   if(status==='access_required')break;
  }
 }catch(e){status=[10,190,200].includes(e?.code)?'access_required':'failed'}
 const count=await rpc(env,'partner_worker_finish',{p_id:job.id,p_scan:job.scan_id,p_reels:reels,p_comments:comments,p_candidates:status==='access_required'?[]:candidates,p_status:status});
 return {status,reels,comments,candidates:count};
}
