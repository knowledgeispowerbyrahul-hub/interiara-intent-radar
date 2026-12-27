// Standalone file preview; no network or live integrations. Build after npm run build.
const fs=require("node:fs");const path=require("node:path");const esbuild=require("esbuild");
const root=path.resolve(__dirname,"..");
(async()=>{
const out=await esbuild.build({entryPoints:[path.join(__dirname,"main.tsx")],bundle:true,write:false,minify:true,jsx:"automatic",platform:"browser",alias:{"next/link":path.join(__dirname,"link.tsx"),"react":path.join(root,"node_modules/react"),"react-dom":path.join(root,"node_modules/react-dom")},tsconfig:path.join(root,"tsconfig.json"),define:{"process.env.NODE_ENV":'"production"'}});
const cssDir=path.join(root,".next/static/css");
const css=fs.readdirSync(cssDir).filter(x=>x.endsWith(".css")).map(x=>fs.readFileSync(path.join(cssDir,x),"utf8")).join("\n");
const js=out.outputFiles[0].text.replace(/<\/script/gi,"<\\/script");
const html='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Interiara Intent Radar — Demo</title><style>'+css+'</style></head><body><div id="root"></div><script>'+js+'</script></body></html>';
fs.writeFileSync(path.join(root,"preview.html"),html);
})().catch(e=>{console.error(e);process.exit(1)});
