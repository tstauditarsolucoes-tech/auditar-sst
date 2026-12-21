import {createManagementSnapshotCheckRouter} from './management-snapshot-check-router.mjs';
import {createCorrectionEvidenceRouter} from './correction-evidence-router.mjs';
import {createFindingActionRouter} from './finding-action-router.mjs';
import {createCompanyFollowupRouter} from './company-followup-router.mjs';
import {createExternalPhotosRouter} from './external-photos-router.mjs';
import {createExternalReportsRouter} from './external-reports-router.mjs';
import {createClientLoginRouter} from './client-login-router.mjs';
// Composition root for the new SST native API. No deployment side effects.
// A protected preview must supply a least-privilege pool, jose and platform IP.
import {createCipaMemberRouter} from './cipa-member-router.mjs';
import {createCipaStaffRouter} from './cipa-staff-router.mjs';
import {createOperationalDraftRouter} from './operational-draft-router.mjs';
import {createPortalMediaRouter} from './portal-media-router.mjs';
import {createNotificationsRouter} from './notifications-router.mjs';
import {createKnowledgeReportsRouter} from './knowledge-reports-router.mjs';
import {createOperationsRouter} from './operations-router.mjs';
import {createTreatmentRouter} from './treatment-router.mjs';
import {createPanelRouter} from './panel-router.mjs';
import {createNativeRouter} from './native-router.mjs';
import {createR2ExternalReadRoute,createR2ExternalWriteRoute} from './cloudflare-r2-external-read-v1.mjs';
import {createR2PrivateMediaRoute} from './cloudflare-r2-private-route-v1.mjs';
import {createOriginalReportEmailRouter} from './original-report-email-router-v1.mjs';
import {createOriginalAiRouter} from './original-ai-router-v2.mjs';
import {createSstDatabase,createLoginLimiter} from './native-infrastructure.mjs';
import {createNeonAuthAdapter} from './neon-auth-adapter.mjs';
export function createNativeRuntimeCore({env,pool,jose,trustedClientIp,fetcher,privateRegistration=false,extractPdf=null,originalAi=null,originalReportEmail=null}){
 if(env.SST_NATIVE_ENABLED!=='true'||env.SST_ENVIRONMENT!=='homologacao')throw new Error('native homologation disabled');
 const {transaction}=createSstDatabase(pool);
 const auth=createNeonAuthAdapter({baseUrl:env.SST_AUTH_BASE_URL,jwksUrl:env.SST_AUTH_JWKS_URL,
  issuer:env.SST_AUTH_ISSUER,audience:env.SST_AUTH_AUDIENCE,
  algorithms:env.SST_AUTH_ALGORITHMS?.split(',').map(x=>x.trim()),origin:env.SST_AUTH_ORIGIN,jose,fetcher});
 const limitLogin=createLoginLimiter({transaction,secret:env.SST_LOGIN_LIMIT_SECRET,trustedClientIp});
 const r2ExternalRead=createR2ExternalReadRoute({env,verify:auth.verify,transaction});
 const r2PrivateMedia=createR2PrivateMediaRoute({env,verify:auth.verify,transaction,syncEpoch:env.SST_SYNC_EPOCH});
 const registrations=privateRegistration===true && env.SST_FLY_PRIVATE_NATIVE_QA==='true' &&
  env.NEON_BRANCH_ID==='br-noisy-mode-bess53yc' && env.SST_ENVIRONMENT==='homologacao';
 const native=createNativeRouter({...auth,transaction,limitLogin,syncEpoch:env.SST_SYNC_EPOCH,
  allowRegistrationWrite:registrations,allowCompanyCreate:registrations,
  allowWebSync:env.NEON_BRANCH_ID==='br-noisy-mode-bess53yc'&&env.SST_ENVIRONMENT==='homologacao'&&env.SST_WEB_SYNC_QA==='true'});
 // Host must supply the original AI service and server-owned policies; otherwise closed.
 const originalAiRoute=createOriginalAiRouter({enabled:env.SST_ORIGINAL_AI_QA==='true',verify:auth.verify,transaction,
  origin:originalAi?.origin,allowRequest:originalAi?.allowRequest,approvePayload:originalAi?.approvePayload,runOriginal:originalAi?.runOriginal});
 const originalEmailRoute=createOriginalReportEmailRouter({enabled:env.SST_ORIGINAL_REPORT_EMAIL_QA==='true',verify:auth.verify,transaction,
  origin:originalReportEmail?.origin,approvePayload:originalReportEmail?.approvePayload,allowRequest:originalReportEmail?.allowRequest,send:originalReportEmail?.send});
 const correctionEvidence=createCorrectionEvidenceRouter({verify:auth.verify,transaction});
 const findingAction=createFindingActionRouter({verify:auth.verify,transaction});
 const companyFollowup=createCompanyFollowupRouter({verify:auth.verify,transaction});
 const externalPhotos=createExternalPhotosRouter({verify:auth.verify,transaction});
 const externalReports=createExternalReportsRouter({verify:auth.verify,transaction,extractPdf});
 const r2ExternalWrite=createR2ExternalWriteRoute({env,verify:auth.verify,transaction,reportRouter:externalReports,photoRouter:externalPhotos});
 const clientLogin=createClientLoginRouter({...auth,transaction,limitLogin});
 const managementCheck=createManagementSnapshotCheckRouter({verify:auth.verify,transaction,enabled:env.SST_MANAGEMENT_CHECK==='true',draftEnabled:env.SST_MANAGEMENT_DRAFT==='true'});
 const panels=createPanelRouter({verify:auth.verify,transaction});
 const treatments=createTreatmentRouter({verify:auth.verify,transaction});
 const operations=createOperationsRouter({verify:auth.verify,transaction});
 const knowledgeReports=createKnowledgeReportsRouter({verify:auth.verify,transaction});
 const notifications=createNotificationsRouter({verify:auth.verify,transaction});
 const portalMedia=createPortalMediaRouter({verify:auth.verify,transaction});
 const operationalDrafts=createOperationalDraftRouter({verify:auth.verify,transaction});
 const cipaStaff=createCipaStaffRouter({verify:auth.verify,transaction});
 const cipaMember=createCipaMemberRouter({...auth,transaction,limitLogin});
 return async request=>await originalEmailRoute(request)??await originalAiRoute(request)??await managementCheck(request)??await correctionEvidence(request)??await findingAction(request)??await companyFollowup(request)??await r2ExternalRead(request)??await r2ExternalWrite(request)??await externalPhotos(request)??await externalReports(request)??await clientLogin(request)??await cipaMember(request)??await cipaStaff(request)??await operationalDrafts(request)??await portalMedia(request)??await notifications(request)??await knowledgeReports(request)??await operations(request)??await treatments(request)??await panels(request)??await r2PrivateMedia(request)??await native(request);
}
