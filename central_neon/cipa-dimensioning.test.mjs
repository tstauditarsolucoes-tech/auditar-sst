import test from 'node:test';
import assert from 'node:assert/strict';
import {dimensionCipa} from './cipa-dimensioning.mjs';
test('all 52 cells at both inclusive boundaries of official NR-5 table',()=>{
 const bounds=[0,20,30,51,81,101,121,141,301,501,1001,2501,5001,10001];
 const expected=[
 [[0,0],[0,0],[0,0],[0,0],[1,1],[1,1],[1,1],[1,1],[2,2],[4,3],[5,4],[6,5],[8,6]],
 [[0,0],[0,0],[0,0],[1,1],[1,1],[2,1],[2,1],[3,2],[4,3],[5,4],[6,5],[8,6],[10,8]],
 [[0,0],[1,1],[1,1],[2,1],[2,1],[2,1],[3,2],[4,2],[5,4],[6,4],[8,6],[10,8],[12,8]],
 [[0,0],[1,1],[2,1],[3,2],[3,2],[4,2],[4,2],[4,3],[5,4],[6,5],[9,7],[11,8],[13,10]]
 ];
 for(let risk=1;risk<=4;risk++)for(let i=0;i<13;i++)for(const employees of [bounds[i],bounds[i+1]-1]){
 const r=dimensionCipa({risk,employees,sesmt:'no'});
 const [t,s]=expected[risk-1][i];
 assert.deepEqual(r.perRepresentation,{effective:t,alternate:s,total:t+s});
 assert.equal(r.totalBothRepresentations,2*(t+s));
 }
});
test('special regimes, above 10000, SESMT and input validation',()=>{
 assert.equal(dimensionCipa({risk:3,employees:12500}).perRepresentation.effective,14);
 assert.equal(dimensionCipa({risk:4,employees:10001}).requiresReview,true);
 assert.equal(dimensionCipa({risk:2,employees:20,sesmt:'yes'}).generalOutcome,'sesmt_duties');
 assert.equal(dimensionCipa({risk:2,employees:20,sesmt:'no'}).generalOutcome,'named_representative');
 assert.equal(dimensionCipa({risk:1,employees:1,mei:true}).generalOutcome,'mei_exempt_named_representative');
 for(const context of ['rural','construction','seasonal','contractor','other'])assert.equal(dimensionCipa({risk:3,employees:50,context}).requiresReview,true);
 assert.throws(()=>dimensionCipa({risk:5,employees:20}));
 assert.throws(()=>dimensionCipa({risk:3,employees:-1}));
});
