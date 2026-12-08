// Deterministic text-only suggestions. No diagnosis, AI, OCR or publication.
const label=/\b(Situa[cç][aã]o(?: identificada)?|N[aã]o conformidade|Problema|Risco|Corre[cç][aã]o|Recomenda[cç][aã]o|A[cç][aã]o corretiva|Multa(?: \(refer[eê]ncia\))?|Prioridade|Classifica[cç][aã]o)\s*:/giu;
const normalized=x=>String(x??'').normalize('NFD').replace(/[\u0300-\u036f]/g,'').toLowerCase().trim();
function category(s){
 const match=normalized(s).match(/^(imediat[oa]|critic[oa]|grave|alt[oa]|medi[oa]|baix[oa])\b/);
 if(!match)return null;
 const v=match[1];
 return /^(imediat|critic|grave)/.test(v)?'Imediata':/^alt/.test(v)?'Alta':/^medi/.test(v)?'Média':'Baixa';
}
export function suggestFindings(pages){
 if(!Array.isArray(pages)||pages.length>30)throw Error('invalid pages');
 const suggestions=[];let textPages=0,truncated=false;
 for(const page of pages){
  if(!Number.isSafeInteger(page?.page)||page.page<1||page.page>30||typeof page.text!=='string'||page.text.length>40000)throw Error('invalid page');
  const text=page.text.replace(/\s+/g,' ').trim();if(!text)continue;textPages++;
  let current=null;
  const parts=[...text.matchAll(label)];
  const flush=()=>{
   if(current?.description){
    if(suggestions.length>=100){truncated=true;return;}
    suggestions.push({title:current.description.slice(0,120),description:current.description.slice(0,12000),recommendation:(current.recommendation??'').slice(0,12000),classification:current.classification??null,sourcePage:page.page});
   }
   current=null;
  };
  for(let i=0;i<parts.length;i++){
   const m=parts[i],key=normalized(m[1]),v=text.slice(m.index+m[0].length,parts[i+1]?.index??text.length).trim();
   if(/^(situacao|nao conformidade|problema)/.test(key)){flush();current={description:v};}
   else if(current&&/^(correcao|recomendacao|acao corretiva)/.test(key))current.recommendation=v;
   else if(current&&/^(prioridade|classificacao)/.test(key)){current.classification=category(v);flush();}
  }
  flush();
 }
 return {suggestions,textPages,scannedOrEmptyPages:pages.length-textPages,truncated,method:'text-labels-v1',requiresReview:true};
}
