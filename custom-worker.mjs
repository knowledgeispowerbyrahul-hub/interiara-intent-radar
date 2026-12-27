import handler from './.open-next/worker.js';
import {runConsentScheduled} from './consent-scheduler.mjs';
import {runPartnerScheduled} from './partner-scheduler.mjs';
export default {
 ...handler,
 async scheduled(event,env,ctx){
  ctx.waitUntil(runConsentScheduled(env).catch(()=>console.error('Radar consent matching failed')));
  ctx.waitUntil(runPartnerScheduled(env).then(r=>console.log('Radar partner scan:',r.status)).catch(()=>console.error('Radar partner scan failed')));
 }
};
export * from './.open-next/worker.js';
