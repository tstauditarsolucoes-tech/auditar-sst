// The pinned target picks the media bridge. Each constructor re-checks its
// own app, branch, epoch and bucket, so a wrong environment still fails closed.
import {createProductionCloudflareMediaBridges,createFlyHomologationCloudflareMediaBridges} from '../central_neon/cloudflare-r2-media-v1.mjs';
import {ENVIRONMENT} from './config.mjs';
export const targetMediaBridges=ENVIRONMENT==='homologacao'?createFlyHomologationCloudflareMediaBridges:createProductionCloudflareMediaBridges;
