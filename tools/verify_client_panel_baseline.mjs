// Verify exact source bytes from the existing Vercel deployment before modifying them.
import {readFileSync,existsSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {resolve} from 'node:path';
const baseline='reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa';
const manifest=JSON.parse(readFileSync(resolve(baseline,'manifest.json'),'utf8'));
const partial=process.argv.includes('--partial');
const dir=resolve(process.argv.find((x,i)=>i>1&&!x.startsWith('--'))??baseline);
let missing=0,bad=0,verified=0;
for(const row of manifest.files){
 const path=resolve(dir,row.path);
 if(!existsSync(path)){missing++;console.log('AUSENTE',row.path);if(row.recovered)bad++;continue;}
 const bytes=readFileSync(path),digest=createHash('sha1').update(bytes).digest('hex');
 if(digest!==row.sha1){bad++;console.error('DIVERGENTE',row.path);continue;}
 verified++;console.log('CONFERE',row.path);
}
console.log('Verificados:',verified,'Ausentes:',missing,'Divergentes:',bad);
if(bad||(!partial&&missing))process.exitCode=1;
if(missing)console.log('Baseline incompleta: NÃO PUBLICAR.');
