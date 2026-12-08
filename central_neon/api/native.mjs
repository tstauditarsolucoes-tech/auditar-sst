import pg from 'pg';
import * as jose from 'jose';
import {createHostingHandler} from '../native-hosting.mjs';
// This first preview is intentionally inert, even if an inherited env enables SST.
const handler=createHostingHandler({env:process.env,Pool:pg.Pool,jose,releaseEnabled:false});
export default {fetch:handler};
