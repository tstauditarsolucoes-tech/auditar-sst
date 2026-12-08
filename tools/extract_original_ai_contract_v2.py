#!/usr/bin/env python3
"""Recover the original 16-mode AI service from the user's GS ZIP, no network."""
import argparse, hashlib, re, zipfile
from pathlib import Path

SOURCE_SHA256='03b4dd0a95c3fe4239f80e898fc4386a5454d7d023329a315d753ae8a19b540f'
MODES=['checklist_photo','safety_observation_photo','report_conclusion','report_review_chat','report_template_import','company_priorities','training_management','training_document_import','employee_pdf_import','medical_pdf_import','pgr_extract','pgr_question','checklist_builder','dds_suggestions','dds_generate','prevention_suggestions']

def repair(text):
    def fix(m):
        value=m[0]
        for _ in range(15):
            try:
                new=bytes(ord(c) if 128<=ord(c)<=159 else c.encode('cp1252')[0] for c in value).decode('utf8')
            except (UnicodeError,ValueError):
                break
            if new==value: break
            value=new
        return value
    return re.sub(r'[^\x00-\x7f]+',fix,text)

def extract(raw):
    if hashlib.sha256(raw).hexdigest()!=SOURCE_SHA256:
        raise ValueError('Source mismatch; inspect the new GS before porting')
    src=raw.decode('utf-8-sig').replace('\r\n','\n')
    a=src.index('function runAiAssistant_(')
    b=src.index('function panelCompanyLogoDataUri_(',a)
    s=repair(src[a:b]).strip()+'\n'
    assert 'Ãƒ' not in s and '\ufffd' not in s
    match=re.search(r"if \(\[(.*?)\]\.indexOf\(mode\) < 0\)",s)
    assert match and re.findall(r"'([^']+)'",match[1])==MODES
    assert not re.search(r'AIza[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9_-]{20,}',s)
    # Extract only the pure helpers, excluding original Apps Script transport.
    pure=s[s.index('function aiGenerationConfig_('):]
    assert not re.search(r'PropertiesService|UrlFetchApp|Utilities\.|DriveApp',pure)
    return '// Original GS Central: '+SOURCE_SHA256+'\n'+pure+'\nexport const ORIGINAL_AI_MODES=Object.freeze('+repr(MODES)+');\nexport {aiSafetyInstructions_,aiUserPrompt_,aiOutputSchema_,aiGenerationConfig_,aiJsonFallbackInstruction_,aiNormalizeChecklistPhotoResult_,aiNormalizeSafetyObservationPhotoResult_,parseAiJson_,extractGeminiFinishReason_,extractGeminiText_};\n'

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('zip',type=Path)
    p.add_argument('output',type=Path)
    a=p.parse_args()
    with zipfile.ZipFile(a.zip) as z: raw=z.read('gs central.txt')
    a.output.write_text(extract(raw),encoding='utf-8',newline='\n')
    print('SOURCE_SHA256',SOURCE_SHA256)
    print('CONTRACT_SHA256',hashlib.sha256(a.output.read_bytes()).hexdigest())
