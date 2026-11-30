import test from 'node:test';
import assert from 'node:assert/strict';
import {dailySafety,tips} from './public/daily-welcome.mjs';
test('60 distinct safety tips rotate by calendar date',()=>{
 assert.equal(tips.length,60);
 assert.equal(new Set(tips).size,60);
 const days=Array.from({length:60},(_,i)=>dailySafety(new Date(Date.UTC(2026,11,1+i,12))));
 assert.equal(new Set(days).size,60);
 assert.equal(dailySafety(new Date(Date.UTC(2026,11,61,12))),days[0]);
});
test('day changes at midnight in Fortaleza rather than UTC',()=>{
 assert.equal(dailySafety(new Date('2026-12-01T03:00:00Z')),dailySafety(new Date('2026-12-02T02:59:59Z')));
 assert.notEqual(dailySafety(new Date('2026-12-01T02:59:59Z')),dailySafety(new Date('2026-12-01T03:00:00Z')));
});
