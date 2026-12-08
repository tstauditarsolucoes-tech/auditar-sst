import test from 'node:test';
import assert from 'node:assert/strict';
import {inspectManagementPayload,serializeManagementData,verifyOriginalTemplate,projectManagementShareSnapshot} from './management-original-template.mjs';
const company='aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
function synthetic(){
 const zeros=keys=>Object.fromEntries(keys.split(' ').map(k=>[k,0]));
 return {
 company:{id:company,name:'Empresa QA',city:'Teresina',uf:'PI'},
 summary:{...zeros('ncPending ncInProgress ncAwaiting ncOverdue overdue'),conformity:null},
 workforceSummary:zeros('activeWorkers'),trainingSummary:zeros('current total'),
 extinguisherSummary:zeros('current dueSoon expired irregular maintenance missingLocations total'),
 safetyObservationSummary:zeros('acts conditions criticalOrOverdue open resolved total'),
 improvementSummary:zeros('inProgress planned realized suggested total withBeforeAfter'),
 agendaSummary:zeros('completed next7Days overdue today'),
 periodComparison:{currentSummary:{conformity:null,inspections:0},previousSummary:{conformity:null,inspections:0},currentMetrics:zeros('expiredTrainings openNc overdueActions'),previousMetrics:zeros('expiredTrainings openNc overdueActions')},
 sstScore:{value:null,previousValue:null,isCurrentMonth:true},updatedAt:'2026-12-08T00:00:00Z',
 ...Object.fromEntries('agenda companySectors extinguishers improvements missingRequiredTrainings monthlyTrend openNonConformities pendingActions recentActivities recentInspections safetyObservations sectors trainingRecords'.split(' ').map(k=>[k,[]]))
 };
}
test('QA minimum contract rejects absent counters, incorrect company and invalid numbers',()=>{
 const p=synthetic();
 assert.equal(inspectManagementPayload(company,p).ok,true);
 delete p.summary.ncOverdue;
 assert.ok(inspectManagementPayload(company,p).missing.includes('summary.ncOverdue'));
 p.summary.ncOverdue=-1;
 assert.ok(inspectManagementPayload(company,p).invalid.includes('summary.ncOverdue'));
 assert.ok(inspectManagementPayload('bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb',p).invalid.includes('company'));
});
test('QA rejects sensitive fields even inside rows',()=>{
 const p=synthetic();p.workforceDetails=[{cpf:'synthetic'}];
 assert.ok(inspectManagementPayload(company,p).invalid.includes('restricted_fields'));
});
test('payload cannot close the original script element',()=>{
 const p={name:'</script><script>alert(1)</script>&\u2028\u2029'};
 const s=serializeManagementData(p);
 assert.ok(!/[<>&\u2028\u2029]/.test(s));
 assert.deepEqual(JSON.parse(s),p);
});
test('reject altered or unverified templates',()=>{
 assert.throws(()=>verifyOriginalTemplate(Buffer.from('<script>const DATA = <?!= payloadJson ?>;</script>')),/original_template_mismatch/);
});

test('legacy sharing removes health and individual workforce data without modifying source',()=>{
 const p=synthetic();
 p.accessToken='synthetic';p.company.contactEmail='qa@example.invalid';
 p.medicalExams=[{worker:'synthetic'}];p.workforceDetails=[{worker:'synthetic'}];
 p.workforceSummary.medicalExpired=2;p.notifications={medicalAlertsEnabled:true};
 const safe=projectManagementShareSnapshot(p);
 assert.equal(inspectManagementPayload(company,safe).ok,true);
 assert.equal(safe.accessToken,undefined);assert.equal(safe.company.contactEmail,undefined);
 assert.equal(safe.medicalExams,undefined);assert.equal(safe.workforceDetails,undefined);
 assert.equal(safe.workforceSummary.medicalExpired,undefined);assert.equal(safe.notifications,undefined);
 assert.equal(p.workforceDetails.length,1);assert.equal(p.workforceSummary.medicalExpired,2);
 delete p.summary.ncPending;
 assert.ok(inspectManagementPayload(company,projectManagementShareSnapshot(p)).missing.includes('summary.ncPending'));
});
