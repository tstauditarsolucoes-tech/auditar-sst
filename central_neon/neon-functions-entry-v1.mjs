import pg from 'pg';
import * as jose from 'jose';
import {createNeonFunctionsHandler} from './neon-functions-adapter-v1.mjs';
export default {fetch:createNeonFunctionsHandler({env:process.env,Pool:pg.Pool,jose})};
