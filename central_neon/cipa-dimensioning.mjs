// NR-5 Quadro I, MTE consolidated 2023, verified 2026-12-08.
// General reference only; specific sector and establishment rules need review.
const limits=[19,29,50,80,100,120,140,300,500,1000,2500,5000,10000];
const rows={
 1:[[0,0,0,0,1,1,1,1,2,4,5,6,8],[0,0,0,0,1,1,1,1,2,3,4,5,6],1],
 2:[[0,0,0,1,1,2,2,3,4,5,6,8,10],[0,0,0,1,1,1,1,2,3,4,5,6,8],1],
 3:[[0,1,1,2,2,2,3,4,5,6,8,10,12],[0,1,1,1,1,1,2,2,4,4,6,8,8],2],
 4:[[0,1,2,3,3,4,4,4,5,6,9,11,13],[0,1,1,2,2,2,2,3,4,5,7,8,10],2]
};
export function dimensionCipa({risk,employees,context='general',sesmt='unknown',mei=false}){
 if(!Number.isInteger(risk)||risk<1||risk>4||!Number.isSafeInteger(employees)||employees<0||employees>1000000||
 !['general','construction','contractor','seasonal','rural','other'].includes(context)||
 !['yes','no','unknown'].includes(sesmt)||typeof mei!=='boolean')throw new RangeError('invalid_dimension');
 const i=limits.findIndex(n=>employees<=n);
 const [effective,alternate,increment]=rows[risk];
 const partial=employees>10000&&(employees-10000)%2500!==0;
 // Do not invent a fractional-group interpretation. Show whole group base
 // only and require technical confirmation when the last group is incomplete.
 const groups=employees>10000?Math.floor((employees-10000)/2500):0;
 const t=i<0?effective[12]+groups*increment:effective[i];
 const s=i<0?alternate[12]+groups*increment:alternate[i];
 const warnings=[];
 if(context!=='general')warnings.push('specific_regime_review');
 if(partial)warnings.push('partial_group_above_10000_review');
 if(mei&&(employees>1||t>0))warnings.push('mei_input_review');
 let generalOutcome;
 if(t>0)generalOutcome='cipa';
 else if(employees===0)generalOutcome='no_employees_review';
 else if(mei)generalOutcome='mei_exempt_named_representative';
 else if(sesmt==='yes')generalOutcome='sesmt_duties';
 else if(sesmt==='no')generalOutcome='named_representative';
 else {generalOutcome='verify_sesmt';warnings.push('sesmt_review');}
 return {ok:true,reference:'NR-5 Quadro I (texto consolidado 2023)',risk,employees,context,
  perRepresentation:{effective:t,alternate:s,total:t+s},totalBothRepresentations:2*(t+s),
  generalOutcome,requiresReview:warnings.length>0,warnings,
  definitive:false,doesNotModifyMandate:true};
}
