// Build-time embedding of the exact recovered public assets, no credentials.
import {readFileSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
const root=new URL('../reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa/',import.meta.url);
const manifest=JSON.parse(readFileSync(new URL('manifest.json',root),'utf8'));
const names=['src/public/index.html','src/public/cliente-original.js','src/public/auditar-transport.js'];
const result={};
for(const name of names){
 const expected=manifest.files.find(x=>x.path===name&&x.recovered===true);
 const data=readFileSync(new URL(name,root));
 if(!expected||expected.size!==data.length||createHash('sha1').update(data).digest('hex')!==expected.sha1)throw Error('asset mismatch '+name);
 result[name]=data.toString('base64');
}
const professionalCss=readFileSync(new URL('../feature_sources/panel-professional-v15.css',import.meta.url),'utf8');
result.professionalCss=Buffer.from(professionalCss).toString('base64');
writeFileSync(fileURLToPath(new URL('../central_neon/generated-original-ui-assets.mjs',import.meta.url)),'export const originalUiSource=Object.freeze('+JSON.stringify(result)+');\n');
console.log('ORIGINAL_ASSETS_EMBEDDED',names.length);
