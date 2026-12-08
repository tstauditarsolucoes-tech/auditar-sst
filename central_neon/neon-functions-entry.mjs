import pg from 'pg';
import * as jose from 'jose';
import {createNeonFunctionsAdapter} from './neon-functions-adapter.mjs';
// Build remains closed; release must be separately reviewed and compiled.
export default {fetch:createNeonFunctionsAdapter({env:process.env,Pool:pg.Pool,jose,releaseEnabled:false})};
