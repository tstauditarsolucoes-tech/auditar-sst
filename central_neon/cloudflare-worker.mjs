import pg from 'pg';
import * as jose from 'jose';
import {createCloudflareAdapter} from './cloudflare-worker-adapter.mjs';
export default {fetch:createCloudflareAdapter({Pool:pg.Pool,jose})};
