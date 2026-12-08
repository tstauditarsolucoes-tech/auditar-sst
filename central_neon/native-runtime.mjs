// Keep existing Node hosting and its opt-in PDF extraction unchanged.
import {createNativeRuntimeCore} from './native-runtime-core.mjs';
import {createPdfSuggestions} from './external-report-pdf-extract.mjs';
export function createNativeRuntime(options){
 return createNativeRuntimeCore({...options,extractPdf:options.env.SST_PDF_TEXT_EXTRACTION==='true'?createPdfSuggestions():null});
}
