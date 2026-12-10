import pg from 'pg';
import nodemailer from 'nodemailer';
import * as jose from 'jose';
import {createNeonFunctionsHandler} from './neon-functions-adapter-v1.mjs';
import {createHostedProbe} from './neon-hosted-probe-v1.mjs';
import {checkNativeDatabase} from './native-preflight.mjs';
import {makeProbeStorage} from './neon-probe-storage-v1.mjs';
import {recoveryPage} from './neon-recovery-page-v1.mjs';
import {createAdminLoginPilot} from './neon-admin-login-pilot-v1.mjs';
import {loadEmbeddedOriginalUi} from './original-ui-candidate-v1.mjs';
import {createOriginalPanelCompatibility} from './original-panel-compatibility-v1.mjs';
import {originalUiSource} from './generated-original-ui-assets.mjs';
const panelEnabled=process.env.SST_ORIGINAL_PANEL_QA==='true'&&process.env.NEON_BRANCH_ID==='br-noisy-mode-bess53yc'&&process.env.SST_ENVIRONMENT==='homologacao';
const originalUi=panelEnabled?loadEmbeddedOriginalUi({source:originalUiSource,compatibilityReady:true,environment:'homologacao',navigationFix:true,priorityCenter:true,professional:true}):null;
const originalPanel=createOriginalPanelCompatibility({env:process.env,Pool:pg.Pool,jose});
import {createDeviceTransition} from './device-transition-v1.mjs';
import {createHostedCipaMember} from './cipa-member-hosted-v1.mjs';
import {createHostedCipaStaff} from './cipa-staff-hosted-v1.mjs';
const cipaStaff=createHostedCipaStaff({env:process.env,Pool:pg.Pool,jose});
const member=createHostedCipaMember({env:process.env,Pool:pg.Pool,jose});
const deviceTransition=createDeviceTransition({env:process.env,Pool:pg.Pool,jose});
const adminLogin=createAdminLoginPilot({env:process.env,Pool:pg.Pool,jose});
import {createOriginalAiSyntheticPolicy} from './original-ai-synthetic-policy-v1.mjs';
const aiQaPolicy=createOriginalAiSyntheticPolicy(process.env);
const handler=createNeonFunctionsHandler({env:process.env,Pool:pg.Pool,jose,makeObjectStorage:makeProbeStorage,reportMailTransport:nodemailer.createTransport,aiPrivacyPolicy:aiQaPolicy?.approvePayload??null,aiPgrResolver:aiQaPolicy?.resolvePgr??null});
const probe=createHostedProbe({env:process.env,Pool:pg.Pool,preflight:checkNativeDatabase,makeStorage:makeProbeStorage});
export default {async fetch(request){
 const admin=await adminLogin(request);if(admin)return admin;
 const recovery=recoveryPage(request,process.env);if(recovery)return recovery;
 const u=new URL(request.url);
 if(originalUi&&u.origin==='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech'){
  const asset=originalUi(request);if(asset)return asset;
  const panel=await originalPanel(request);if(panel)return panel;
 }
 if(u.origin==='https://br-noisy-mode-bess53yc-auditarsst.compute.c-9.us-east-2.aws.neon.tech'&&u.pathname==='/api/qa/infrastructure'){
  const result=await probe(request);
  return Response.json(result.data,{status:result.status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow'}});
 }
 const staff=await cipaStaff(request);if(staff)return staff;
 const cipaMember=await member(request);if(cipaMember)return cipaMember;
 const device=await deviceTransition(request);if(device)return device;
 return handler(request);
}};
