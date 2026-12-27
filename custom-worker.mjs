import handler from './.open-next/worker.js';
import {runScheduled} from './radar-scheduler.mjs';
export default {
  ...handler,
  async scheduled(event,env,ctx) {
    ctx.waitUntil(runScheduled(env).catch(()=>{console.error('Radar scheduled job failed; consult runtime status');}));
  }
};
export * from './.open-next/worker.js';
