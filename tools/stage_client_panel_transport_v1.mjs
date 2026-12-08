// Stage the transport improvement in a complete, hash-verified copy of the CURRENT panel.
// Never downloads, overwrites production, or creates a new website.
import {readFileSync,writeFileSync,mkdirSync,existsSync,copyFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {resolve,dirname} from 'node:path';
import {spawnSync} from 'node:child_process';
const root=resolve('reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa');
const manifest=JSON.parse(readFileSync(resolve(root,'manifest.json'),'utf8'));
const input=process.argv[2],output=process.argv[3];
if(!input||!output)throw Error('Uso: node tools/stage_client_panel_transport_v1.mjs <baseline integral> <diretório de homologação novo>');
const source=resolve(input),target=resolve(output);
if(existsSync(target)||target===source||target.startsWith(source+'/')||source.startsWith(target+'/'))throw Error('Use uma pasta de saída nova e separada.');
// Complete validation before any write.
for(const row of manifest.files){
 const file=resolve(source,row.path);
 if(!existsSync(file))throw Error('Baseline incompleta: '+row.path);
 const digest=createHash('sha1').update(readFileSync(file)).digest('hex');
 if(digest!==row.sha1)throw Error('Baseline divergente: '+row.path);
}
const patch=resolve('feature_sources/client_panel_transport_compat_v1.js');
if(spawnSync(process.execPath,['--check',patch],{stdio:'inherit'}).status!==0)throw Error('Transporte inválido');
mkdirSync(target,{recursive:false});
for(const row of manifest.files){const file=resolve(target,row.path);mkdirSync(dirname(file),{recursive:true});copyFileSync(resolve(source,row.path),file);}
const changed='src/public/auditar-transport.js';
copyFileSync(patch,resolve(target,changed));
for(const row of manifest.files){
 const digest=createHash('sha1').update(readFileSync(resolve(target,row.path))).digest('hex');
 if(row.path!==changed&&digest!==row.sha1)throw Error('Alteração inesperada: '+row.path);
}
writeFileSync(resolve(target,'TRANSPORT-PATCH.json'),JSON.stringify({deployment:manifest.deployment,changed,sha256:createHash('sha256').update(readFileSync(patch)).digest('hex'),deploy:false},null,2)+'\n');
console.log('Candidato do painel atual preparado. Nenhum deploy.');
