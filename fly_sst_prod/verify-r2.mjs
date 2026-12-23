// One-time deployment check, run by the owner inside the Fly machine:
//   fly ssh console -a <app> -C "node fly_sst_prod/verify-r2.mjs"
// Writes only the fixed diagnostic marker of the pinned bucket, then confirms
// read-back and immutability. No customer data, no listing, no secret output.
import {createProductionR2} from './r2-production.mjs';
try{
 console.log(JSON.stringify(await createProductionR2({env:process.env}).verifyConnection()));
}catch{
 console.error('Auditar SST: verificação do armazenamento falhou.');
 process.exitCode=1;
}
