import test from 'node:test';
import assert from 'node:assert/strict';
import {mkdtemp,rm,mkdir,writeFile,cp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {resolve,join} from 'node:path';
import {loadVerifiedOriginalPanel} from './original-panel-static.mjs';
const baseline=resolve('reference_sources/vercel-auditar-sst-dpl_3ZmYC3wMNGjcLDsnspAgyp94ksqa');
test('original panel refuses incomplete recovered source',async()=>{
 await assert.rejects(()=>loadVerifiedOriginalPanel(baseline));
});
test('reject changed file, even with the original path',async()=>{
 const root=await mkdtemp(join(tmpdir(),'sst-panel-'));
 try{
  await cp(baseline,root,{recursive:true});
  await writeFile(join(root,'src/api/health.mjs'),'altered');
  await assert.rejects(()=>loadVerifiedOriginalPanel(root),/baseline_hash_mismatch/);
 }finally{await rm(root,{recursive:true,force:true});}
});
test('no fallback to a new or invented page',async()=>{
 const root=await mkdtemp(join(tmpdir(),'sst-panel-'));
 try{
  await mkdir(join(root,'src/public'),{recursive:true});
  await writeFile(join(root,'src/public/index.html'),'<h1>QA</h1>');
  await assert.rejects(()=>loadVerifiedOriginalPanel(root));
 }finally{await rm(root,{recursive:true,force:true});}
});
