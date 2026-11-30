import test from 'node:test';import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {prepareSigningHandoff,signingProgress,verifyArchiveCandidate} from './minute_signing_handoff.mjs';
const originalPdf=Buffer.from('%PDF-1.4\nTEST ORIGINAL'),signedPdf=Buffer.from('%PDF-1.4\nTEST SIGNED');
const context={companyId:'company-a',mandateId:'mandate-a',meetingId:'meeting-a',minuteId:'minute-a',revision:1,status:'reviewed',attendanceReviewed:true,originalPdf,participants:[{memberId:'one',attendance:'present'},{memberId:'two',attendance:'present'},{memberId:'three',attendance:'absent'}]};
const handoff=prepareSigningHandoff(context,originalPdf);
const fakeVerifier=async args=>({valid:true,profile:'PAdES',trust:'ICP-Brasil',originalHash:args.originalHash,signedHash:createHash('sha256').update(args.pdf).digest('hex'),integrity:true,identityVerified:true,revocationChecked:true,signatures:args.expectedMemberIds.map(memberId=>({memberId,valid:true,signedAt:'2026-11-30T20:00:00Z'}))});
const candidate=(overrides={})=>verifyArchiveCandidate({handoff,currentContext:context,signedPdf,verifyQualifiedPdf:fakeVerifier,...overrides});
test('trusted reviewed roster includes present people only',()=>{
 assert.deepEqual(handoff.signers,['one','two']);assert.equal(handoff.status,'awaiting_provider');
 assert.throws(()=>prepareSigningHandoff({...context,attendanceReviewed:false},originalPdf));
 assert.throws(()=>prepareSigningHandoff({...context,participants:[{memberId:'one',attendance:'unknown'}]},originalPdf));
 assert.throws(()=>prepareSigningHandoff({...context,participants:[{memberId:'one',attendance:'present'},{memberId:'one',attendance:'present'}]},originalPdf));
 assert.deepEqual(signingProgress(handoff,['one']),{total:2,verified:1,remaining:['two']});
});
test('rejects absent provider, stale document, other company and changed attendance',async()=>{
 await assert.rejects(candidate({verifyQualifiedPdf:null}),/NOT_CONFIGURED/);
 await assert.rejects(candidate({currentContext:{...context,revision:2}}),/STALE_REVISION/);
 await assert.rejects(candidate({currentContext:{...context,companyId:'company-b'}}),/STALE_REVISION/);
 await assert.rejects(candidate({currentContext:{...context,originalPdf:signedPdf}}),/STALE_REVISION/);
 await assert.rejects(candidate({currentContext:{...context,participants:context.participants.slice(0,1)}}),/STALE_REVISION/);
});
test('mock verification returns candidate only; no actual certificate tested or storage written',async()=>{
 const c=await candidate();assert.equal(c.status,'verified_candidate');assert.equal(c.archived,false);assert.equal(c.signatures.length,2);
 for(const patch of [{trust:'other'},{integrity:false},{revocationChecked:false},{signedHash:'wrong'},{identityVerified:false}]){
  await assert.rejects(candidate({verifyQualifiedPdf:async a=>({...await fakeVerifier(a),...patch})}),/NOT_VERIFIED/);
 }
 await assert.rejects(candidate({verifyQualifiedPdf:async a=>({...await fakeVerifier(a),signatures:[(await fakeVerifier(a)).signatures[0]]})}),/SIGNATURES_PENDING/);
 await assert.rejects(candidate({verifyQualifiedPdf:async a=>({...await fakeVerifier(a),signatures:[...(await fakeVerifier(a)).signatures,{memberId:'three',valid:true,signedAt:'2026-11-30'}]})}),/INVALID_SIGNERS/);
});
