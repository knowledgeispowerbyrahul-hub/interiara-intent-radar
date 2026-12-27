// Scope: public metadata from official Meta API only. Never reads third-party comments.
async function rpc(env, name, args) {
  const r = await fetch(env.RADAR_SUPABASE_URL + '/rest/v1/rpc/' + name, {
    method:'POST',headers:{apikey:env.RADAR_SUPABASE_PUBLIC_KEY,'Content-Type':'application/json'},body:JSON.stringify(args)
  });
  if(!r.ok) throw new Error('Scheduler RPC failed: '+name+' ('+r.status+')');
  return r.status===204?null:r.json();
}
const decode = s => Uint8Array.from(atob(s), c=>c.charCodeAt(0));
async function decrypt(cipher,secret,owner){
  const [iv,enc]=cipher.split('.');
  const key=await crypto.subtle.importKey('raw',decode(secret),'AES-GCM',false,['decrypt']);
  const bytes=await crypto.subtle.decrypt({name:'AES-GCM',iv:decode(iv),additionalData:new TextEncoder().encode(owner)},key,decode(enc));
  return new TextDecoder().decode(bytes);
}
async function profile(env,id,username,token){
  if(!/^\d+$/.test(id)||!/^[a-zA-Z0-9_.]{1,30}$/.test(username))throw Error('Invalid profile');
  const version=env.INSTAGRAM_API_VERSION||'v27.0';
  if(!/^v\d+\.0$/.test(version))throw Error('Invalid API version');
  const u=new URL('https://graph.facebook.com/'+version+'/'+id);
  u.searchParams.set('fields','business_discovery.username('+username+'){id,username,media.limit(35){id,permalink,timestamp,comments_count}}');
  const r=await fetch(u.toString(),{headers:{Authorization:'Bearer '+token,Accept:'application/json'},redirect:'manual',signal:AbortSignal.timeout(15000)});
  const data=await r.json();
  if(!r.ok)throw Object.assign(Error('Meta request failed ('+r.status+')'),{code:Number(data.error?.code)});
  if(!data.business_discovery?.id)throw Error('No verified profile');
  return data.business_discovery.media?.data||[];
}
export async function runScheduled(env){
  if(!env.RADAR_SCHEDULER_KEY||!env.RADAR_SUPABASE_URL||!env.RADAR_SUPABASE_PUBLIC_KEY){console.log('Radar scheduler: configuration required');return 'configuration_required';}
  const job=await rpc(env,'radar_scheduler_claim',{p_key:env.RADAR_SCHEDULER_KEY});
  if(job.status!=='claimed'){console.log('Radar scheduler:',job.status);return job.status;}
  const reels=new Map();let checked=0,errors=0,permission=false,note='No external comment access; metadata only.';
  try {
    if(job.configuration_id!==env.INSTAGRAM_CONFIG_ID)throw Error('Reconnect Instagram');
    const token=await decrypt(job.encrypted_token,env.INSTAGRAM_TOKEN_KEY,job.owner_id);
    for(let i=0;i<job.profiles.length&&reels.size<100;i+=3){
      const group=job.profiles.slice(i,i+3);
      const results=await Promise.allSettled(group.map(async username=>({username,data:await profile(env,job.instagram_user_id,username,token)})));
      for(const result of results){
        if(result.status==='rejected'){errors++;if([10,190,200].includes(result.reason?.code))permission=true;continue;}
        checked++;
        for(const m of result.value.data){
          if(reels.size>=100)break;
          let link;try{const u=new URL(m.permalink);if(u.protocol!=='https:'||!['www.instagram.com','instagram.com'].includes(u.hostname)||!/^\/reel\/[A-Za-z0-9_-]+\/?$/.test(u.pathname))continue;link='https://www.instagram.com'+u.pathname.replace(/\/$/,'')+'/';}catch{continue;}
          if(!reels.has(link))reels.set(link,{username:result.value.username,reel_url:link,published_at:m.timestamp&&Number.isFinite(Date.parse(m.timestamp))?new Date(m.timestamp).toISOString():null,api_comment_count:Number.isInteger(m.comments_count)&&m.comments_count>=0?m.comments_count:null});
        }
      }
      if(permission&&checked===0)break;
    }
    if(permission)note='Meta permission or token error; no unauthorized source access. Requires approved access.';
  }catch{note='Metadata connection unavailable; reconnect or request approved access.';}
  await rpc(env,'radar_scheduler_finish',{p_key:env.RADAR_SCHEDULER_KEY,p_run:job.run_id,p_reels:[...reels.values()],p_checked:checked,p_errors:errors,p_note:note,p_permission_block:permission});
  console.log('Radar scheduler: completed metadata run', {checked,errors,reels:reels.size});
  return reels.size?'awaiting_review':'source_access_required';
}
