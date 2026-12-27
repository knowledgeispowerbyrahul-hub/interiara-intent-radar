// Pure import parser. No remote requests, credentials, browser sessions or author harvesting.
const MAX_ROWS=5000,MAX_CANDIDATES=100;
export const MAX_FILE_BYTES=1024*1024;
const norm=x=>String(x).trim().toLowerCase().replace(/[^a-z0-9]/g,'');
const aliases={text:['commenttext','comment','text','message','content'],date:['commenttime','commentedat','timestamp','createdat','createdtime','date','time','commentdate','publishdate','publishedat'],reel:['reelurl','posturl','sourceurl','mediaurl','permalink','reellink','postlink']};
const fields=(row,keys)=>{for(const [k,v] of Object.entries(row))if(keys.includes(norm(k))&&(typeof v==='string'||typeof v==='number')&&String(v).trim())return String(v).trim();return ''};
export function canonicalReel(raw){try{const u=new URL(raw);return u.protocol==='https:'&&['instagram.com','www.instagram.com'].includes(u.hostname)&&!u.username&&!u.password&&!u.port&&/^\/reel\/[A-Za-z0-9_-]+\/?$/.test(u.pathname)?'https://www.instagram.com'+u.pathname.replace(/\/$/,'')+'/':null}catch{return null}}
export function parseCsv(raw){
 const text=raw.replace(/^\uFEFF/,'');const rows=[];let row=[],field='',quoted=false,closed=false;
 for(let i=0;i<text.length;i++){let c=text[i];if(quoted){if(c==='"'){if(text[i+1]==='"'){field+='"';i++}else{quoted=false;closed=true}}else field+=c;continue}
 if(c==='"'&&!field&&!closed){quoted=true;continue}
 if(c===','||c==='\n'||c==='\r'){row.push(field);field='';closed=false;if(c!==','){if(c==='\r'&&text[i+1]==='\n')i++;if(row.some(x=>x.trim()))rows.push(row);row=[];if(rows.length>MAX_ROWS+1)throw Error('Maximum 5,000 comment rows per import.')}continue}
 if(closed&&c.trim())throw Error('Invalid CSV quoting.');if(!closed)field+=c;
 }
 if(quoted)throw Error('CSV contains an unclosed quote.');if(field||row.length){row.push(field);if(row.some(x=>x.trim()))rows.push(row)}
 if(rows.length>MAX_ROWS+1)throw Error('Maximum 5,000 comment rows per import.');
 if(!rows.length)return [];const headers=rows.shift().map(x=>x.trim());if(!headers.some(k=>aliases.text.includes(norm(k)))||!headers.some(k=>aliases.date.includes(norm(k))))throw Error('CSV needs comment text and timestamp columns.');
 if(headers.some((h,i)=>!h||headers.indexOf(h)!==i)||rows.some(r=>r.length!==headers.length))throw Error('CSV has duplicate headers or inconsistent column counts.');
 return rows.map(r=>Object.fromEntries(headers.map((h,i)=>[h,r[i]])));
}
function jsonRows(raw){let data=JSON.parse(raw.replace(/^\uFEFF/,''));if(!Array.isArray(data)){data=data?.comments??data?.data??data?.items??data?.results;if(!Array.isArray(data))throw Error('JSON must contain an array of comment records.')}
 const result=[];const queue=data.map(x=>({x,level:0}));for(let i=0;i<queue.length;i++){const {x,level}=queue[i];if(!x||typeof x!=='object'||Array.isArray(x))throw Error('Invalid comment record.');result.push(x);if(result.length>MAX_ROWS)throw Error('Maximum 5,000 comment rows per import.');if(Array.isArray(x.replies)){if(level>=5)throw Error('Nested replies too deep.');for(const child of x.replies)queue.push({x:child,level:level+1})}}
 return result;
}
const redact=s=>s.replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi,'[contact removed]').replace(/(?:\+?\d[\s().-]*){7,}/g,'[contact removed]').replace(/@[\p{L}\p{N}_.]+/gu,'[handle removed]').replace(/https?:\/\/[^\s]+/gi,'[link removed]').trim().slice(0,1000);
const buying=/\b(looking for|i need|we need|i want|we want|recommend|anyone know|quote|quotation|price|budget|cost|how much|can you|could you|charges|interested in|renovat(?:e|ion)|design my)\b|سعر|أحتاج|احتاج|كم التكلفة|عرض سعر/i;
const noise=/\b(follow me|dm me for promotion|collab|great work|amazing work|hiring me|available for work|crypto|investment|job vacancy|our services|we provide|we offer)\b/i;
function isoDate(s){if(/^\d{10,13}$/.test(s)){let n=Number(s);if(s.length===10)n*=1000;const d=new Date(n);return Number.isFinite(d.valueOf())?d.toISOString():null}if(!/^\d{4}-\d{2}-\d{2}(?:[T ].*(?:Z|[+-]\d{2}:?\d{2}))$/i.test(s))return null;const n=Date.parse(s);return Number.isFinite(n)?new Date(n).toISOString():null}
export function analyzeExport(raw,format,source,emirate,now=Date.now()){
 if(typeof raw!=='string'||new TextEncoder().encode(raw).length>MAX_FILE_BYTES)throw Error('File exceeds 1 MB.');
 const reel=canonicalReel(source);if(!reel)throw Error('Use a direct public Instagram Reel URL.');
 const rows=format==='json'?jsonRows(raw):format==='csv'?parseCsv(raw):null;if(!rows)throw Error('Choose CSV or JSON.');
 const counts={total:rows.length,valid:0,stale:0,invalid:0,duplicates:0,nonIntent:0,overflow:0};const candidates=[];const seen=new Set();
 for(const row of rows){const rawText=fields(row,aliases.text),date=isoDate(fields(row,aliases.date)),rowSource=fields(row,aliases.reel);
  if(!date||!rawText||rowSource&&canonicalReel(rowSource)!==reel){counts.invalid++;continue}
  const when=Date.parse(date);if(when>now||when<now-15*86400000){counts.stale++;continue}
  const text=redact(rawText);if(text.length<5){counts.invalid++;continue}
  const key=date+'|'+text.toLowerCase().replace(/\s+/g,' ');if(seen.has(key)){counts.duplicates++;continue}seen.add(key);counts.valid++;
  if(!buying.test(text)||noise.test(text)){counts.nonIntent++;continue}
  if(candidates.length>=MAX_CANDIDATES){counts.overflow++;continue}
  candidates.push({text,commented_at:date,location_mentioned:text.toLowerCase().includes(emirate.toLowerCase())});
 }
 return {reel,counts,candidates};
}
