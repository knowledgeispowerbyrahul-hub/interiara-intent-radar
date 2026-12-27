export async function runConsentScheduled(env){
 if(!env.RADAR_SCHEDULER_KEY||!env.RADAR_SUPABASE_URL||!env.RADAR_SUPABASE_PUBLIC_KEY)throw Error('Consent scheduler configuration unavailable');
 const response=await fetch(env.RADAR_SUPABASE_URL+'/rest/v1/rpc/process_buyer_queue',{
  method:'POST',headers:{apikey:env.RADAR_SUPABASE_PUBLIC_KEY,'Content-Type':'application/json'},body:JSON.stringify({p_key:env.RADAR_SCHEDULER_KEY})
 });
 if(!response.ok)throw Error('Consent scheduler failed ('+response.status+')');
 const data=await response.json();
 console.log('Consent matching completed',{processed:data.processed,delivered:data.delivered,test_matches:data.test_matches});
 return data;
}
