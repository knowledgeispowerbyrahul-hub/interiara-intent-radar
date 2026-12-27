import handler from './.open-next/worker.js';
import {runConsentScheduled} from './consent-scheduler.mjs';
export default {
 ...handler,
 async scheduled(event,env,ctx){
  ctx.waitUntil(runConsentScheduled(env).catch(()=>{console.error('Radar consent matching failed; consult runtime status');}));
 }
};
export * from './.open-next/worker.js';
