// Server-only signing handoff contract. No provider, credentials, public endpoint or
// production storage is enabled by this module. A trusted verifier must validate
// the PAdES chain, document identity, certificate chain, revocation and signers.
// Never call with browser-supplied roster, permissions or verification results.
import {createHash} from 'node:crypto';
const id=v=>typeof v==='string'&&/^[A-Za-z0-9_-]{1,150}$/.test(v);
const hash=b=>createHash('sha256').update(b).digest('hex');
const validPdf=b=>Buffer.isBuffer(b)&&b.length>=8&&b.length<=20*1024*1024&&b.subarray(0,5).toString('ascii')==='%PDF-';
const fail=code=>{throw Error(code);};
function scopeOf(c){
 const scope={companyId:c?.companyId,mandateId:c?.mandateId,meetingId:c?.meetingId,minuteId:c?.minuteId};
 if(!Object.values(scope).every(id)||!Number.isSafeInteger(c?.revision)||c.revision<1)fail('INVALID_SCOPE');
 return {...scope,revision:c.revision};
}
function sameScope(a,b){return ['companyId','mandateId','meetingId','minuteId','revision'].every(k=>a[k]===b[k]);}
export function prepareSigningHandoff(context,pdf){
 const scope=scopeOf(context);
 if(context.status!=='reviewed'||context.attendanceReviewed!==true||!validPdf(pdf))fail('REVIEW_REQUIRED');
 if(!Array.isArray(context.participants)||context.participants.length<1||context.participants.length>300)fail('INVALID_ROSTER');
 const seen=new Set(),signers=[];
 for(const p of context.participants){
  if(!id(p?.memberId)||seen.has(p.memberId)||!['present','absent'].includes(p.attendance))fail('INVALID_ROSTER');
  seen.add(p.memberId);
  if(p.attendance==='present')signers.push(p.memberId);
 }
 if(!signers.length)fail('NO_SIGNERS');
 return Object.freeze({...scope,documentHash:hash(pdf),signers:Object.freeze(signers.sort()),status:'awaiting_provider'});
}
export function signingProgress(handoff,verifiedMembers=[]){
 if(!Array.isArray(verifiedMembers)||verifiedMembers.some(x=>!handoff.signers.includes(x))||new Set(verifiedMembers).size!==verifiedMembers.length)fail('INVALID_SIGNERS');
 return {total:handoff.signers.length,verified:verifiedMembers.length,remaining:handoff.signers.filter(x=>!verifiedMembers.includes(x))};
}
export async function verifyArchiveCandidate({handoff,currentContext,signedPdf,verifyQualifiedPdf}){
 if(!handoff||!sameScope(handoff,scopeOf(currentContext))||currentContext.status!=='reviewed'||currentContext.attendanceReviewed!==true)fail('STALE_REVISION');
 if(typeof verifyQualifiedPdf!=='function')fail('SIGNATURE_PROVIDER_NOT_CONFIGURED');
 if(!validPdf(signedPdf))fail('INVALID_PDF');
 const current=prepareSigningHandoff(currentContext,currentContext.originalPdf);
 if(current.documentHash!==handoff.documentHash||JSON.stringify(current.signers)!==JSON.stringify(handoff.signers))fail('STALE_REVISION');
 // Only a trusted server-side adapter may supply this result; all assertions
 // must be derived from cryptographic verification, never from webhook flags alone.
 const pdf=Buffer.from(signedPdf),finalHash=hash(pdf);
 const result=await verifyQualifiedPdf({pdf:Buffer.from(pdf),originalHash:handoff.documentHash,expectedMemberIds:[...handoff.signers],scope:scopeOf(handoff)});
 if(!result||result.valid!==true||result.profile!=='PAdES'||result.trust!=='ICP-Brasil'||result.originalHash!==handoff.documentHash||result.signedHash!==finalHash||result.integrity!==true||result.identityVerified!==true||result.revocationChecked!==true||!Array.isArray(result.signatures))fail('SIGNATURE_NOT_VERIFIED');
 const members=[];
 for(const s of result.signatures){
  if(s?.valid!==true||!id(s.memberId)||typeof s.signedAt!=='string'||!Number.isFinite(Date.parse(s.signedAt)))fail('SIGNATURE_NOT_VERIFIED');
  members.push(s.memberId);
 }
 const progress=signingProgress(handoff,members);
 if(progress.remaining.length)fail('SIGNATURES_PENDING');
 // This is only an archive candidate. The host must revalidate current
 // context and atomically persist the actual bytes + receipt with access
 // control and idempotency. No archive write is made here.
 return {scope:scopeOf(handoff),originalHash:handoff.documentHash,signedHash:finalHash,signatures:result.signatures.map(s=>({memberId:s.memberId,signedAt:s.signedAt})),status:'verified_candidate',archived:false};
}
