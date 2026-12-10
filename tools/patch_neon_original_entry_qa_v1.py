#!/usr/bin/env python3
"""QA-only transition: use the original login, HomeScreen, database and AI UI.
No publish, no credentials. Unknown assembled source fails closed. Legacy build
with SST_NEON_ORIGINAL_QA=false keeps the original behavior.
"""
from pathlib import Path
import argparse,re,shutil
from patch_neon_ronda_ai_bytes_v1 import adapt_ronda_ai_bytes,adapt_photo_isolate,adapt_checklist_ai
from patch_neon_ronda_report_evidence_v1 import adapt_report

IMPORT="import '../neon_pilot/neon_original_session_v1.dart';"
def inject(s,pat,code):
    hits=list(re.finditer(pat,s,re.S|re.M))
    if len(hits)!=1: raise ValueError('Unrecognized original method: '+pat)
    i=hits[0].end()
    return s[:i]+'\n'+code+'\n'+s[i:]

def bind_original_users_screen(source):
    """Limit the QA bridge to the original screen State, never its editor."""
    header=r'^class _UsersScreenState\s+extends\s+State<UsersScreen>\s*\{'
    hits=list(re.finditer(header,source,re.M))
    if len(hits)!=1:
        raise ValueError('ORIGINAL_USERS_SCREEN_REVIEW_REQUIRED')
    start=hits[0].start()
    # The original file has a separate _UserEditorDialog and its State.
    # Stop before the next top-level declaration; keep the suffix verbatim.
    following=re.search(r'^class\s+\w+',source[hits[0].end():],re.M)
    if following is None:
        raise ValueError('ORIGINAL_USERS_EDITOR_BOUNDARY_REVIEW_REQUIRED')
    end=hits[0].end()+following.start()
    prefix,body,suffix=source[:start],source[start:end],source[end:]
    body=inject(body,r'void initState\(\)\s*\{\s*super\.initState\(\);',"    if(neonOriginalQa)return;")
    body=inject(body,r'Widget build\(BuildContext context\)\s*\{',"    if(neonOriginalQa)return const NeonOriginalUserDirectory();")
    return prefix+body+suffix

def test_original_users_screen_binding():
    sample="""class _UsersScreenState extends State<UsersScreen> {
  void initState() { super.initState(); _load(); }
  Widget build(BuildContext context) { return original(); }
}
class _UserEditorDialog extends StatefulWidget {}
class _UserEditorDialogState extends State<_UserEditorDialog> {
  void initState() { super.initState(); initEditor(); }
  Widget build(BuildContext context) { return editor(); }
}
"""
    result=bind_original_users_screen(sample)
    assert result.count('if(neonOriginalQa)return;')==1
    assert result.count('if(neonOriginalQa)return const NeonOriginalUserDirectory();')==1
    boundary='class _UserEditorDialog extends'
    assert result[result.index(boundary):]==sample[sample.index(boundary):]
    assert result.index('if(neonOriginalQa)return;') < result.index('_load();')
    for invalid in (sample.replace('_UsersScreenState','_UnknownState'),
                    sample.replace('void initState() { super.initState(); _load(); }','void initState() {}'),
                    sample.replace('Widget build(BuildContext context) { return original(); }','Widget other() { return original(); }'),
                    sample.split(boundary)[0]):
        try:
            bind_original_users_screen(invalid)
        except ValueError:
            continue
        raise AssertionError('Unknown screen shape must fail closed')
    print('ORIGINAL_USERS_SCREEN_SCOPE_REGRESSION_OK')

# Only literal maps starting with a reviewed mode and the existing Company
# object's name qualify. Existing explicit IDs are preserved. Unrecognized
# maps are inventoried, never assigned to a guessed company.
AI_MODES=('checklist_photo','safety_observation_photo','report_conclusion',
          'report_review_chat','report_template_import','company_priorities',
          'training_management','training_document_import','employee_pdf_import',
          'medical_pdf_import','pgr_extract','pgr_question','checklist_builder',
          'dds_suggestions','dds_generate','prevention_suggestions')
def bind_original_company_ids(source):
    pattern=re.compile(r"(_send\(\{\s*'mode':\s*'("+ '|'.join(AI_MODES) +r")',\s*(?:'rondaDeferred':\s*(?:true|false),\s*)?)('companyName':\s*company\.name,)")
    count=0
    def bind(m):
        nonlocal count
        # Original direct _send calls terminate in }); or }) followed by an
        # await expression. Reject an existing companyId rather than add a
        # second key. The actual call-site audit below reports other forms.
        tail=source[m.end():]
        end=re.search(r'\}\s*\)',tail)
        if not end or "'companyId'" in tail[:end.start()] or '"companyId"' in tail[:end.start()]:
            return m.group()
        count+=1
        return m[1]+"if(neonOriginalQa) 'companyId': company.id,\n          "+m[3]
    return pattern.sub(bind,source),count

def audit_ai_calls(source):
    # Report names/line numbers only; no payloads or credentials in CI logs.
    calls=re.finditer(r"_send\(\s*\{",source)
    for call in calls:
        tail=source[call.end():]
        end=re.search(r'\}\s*\)',tail)
        if not end: continue
        body=tail[:end.start()]
        mode=re.search(r"['\"]mode['\"]\s*:\s*['\"]([a-z_]+)['\"]",body)
        if not mode: continue
        explicit=bool(re.search(r"['\"]companyId['\"]\s*:",body))
        print('ORIGINAL_AI_CALL',mode[1],source.count('\n',0,call.start())+1,
              'explicit_company' if explicit else 'review_company_scope')


def bind_original_qa_database(source):
    # Isolate every QA open, including pre-login settings, from legacy SQLite.
    # Use the existing sanitized local-user identifier, with distinct bootstrap
    # and signed-in prefixes. Never copy the legacy database into QA.
    source=inject(source,r'Future<String>\s+get\s+databaseFilePath\s+async\s*\{',"""
    if(neonOriginalQa) {
      if(_activeUserId.isEmpty) {
        return join(await getDatabasesPath(), 'sst-neon-qa-v1-bootstrap.db');
      }
      final auth=NeonOriginalSession.auth;
      final profile=auth?.profile;
      if(auth==null||profile==null||profile.legacyUserId==null||
          _safeUserId(profile.legacyUserId!)!=_activeUserId) {
        throw StateError('Banco de homologação sem sessão correspondente.');
      }
      return join(await getDatabasesPath(), originalQaDatabaseName(profile,auth.epoch));
    }
""")
    source=inject(source,r'static Future<void>\s+_migrateLegacyDatabaseIfNeeded\s*\([^;{}]*\)\s*async\s*\{',
      "    if(neonOriginalQa)throw StateError('Migração de banco legado desabilitada na homologação.');")
    return "import 'neon_pilot/neon_original_session_v1.dart';\n"+source

def bind_original_company_insert(source):
    # The audited original method is insertCompany. Do not change its SQLite
    # writer, existing fields, return type or screen. Unknown signatures fail.
    pat=r'(?m)^  (?:static\s+)?Future<(?:void|int)>\s+insertCompany\(\s*Company\s+(\w+)\s*\)\s*async\s*\{'
    hits=list(re.finditer(pat,source))
    if len(hits)!=1: raise ValueError('ORIGINAL_COMPANY_INSERT_REVIEW_REQUIRED')
    m=hits[0]
    tail=source[m.end():]
    end=re.search(r'(?m)^  \}',tail)
    if end is None or not re.search(r"\b\w+\.insert\(\s*['\"]companies['\"]",tail[:end.start()]):
        raise ValueError('ORIGINAL_COMPANY_SQL_WRITER_REVIEW_REQUIRED')
    source=source[:m.end()]+"\n    if(neonOriginalQa) await AuthService.registerOriginalNeonCompany("+m[1]+".toMap());\n"+source[m.end():]
    if "import 'services/auth_service.dart';" not in source:
        source="import 'services/auth_service.dart';\n"+source
    print('ORIGINAL_COMPANY_FORM_INSERT_BOUND_QA_ONLY')
    return source

def bind_original_company_update(source):
    # Hook only the original explicit Company update. If unavailable, leave
    # assembly blocked rather than silently save a disconnected local edit.
    pat=r'(?m)^  (?:static\s+)?Future<(?:void|int)>\s+updateCompany\(\s*Company\s+(\w+)\s*\)\s*async\s*\{'
    hits=list(re.finditer(pat,source))
    if len(hits)!=1: raise ValueError('ORIGINAL_COMPANY_UPDATE_REVIEW_REQUIRED')
    m=hits[0]
    tail=source[m.end():]
    end=re.search(r'(?m)^  \}',tail)
    if end is None or not re.search(r"\b\w+\.update\(\s*['\"]companies['\"]",tail[:end.start()]):
        raise ValueError('ORIGINAL_COMPANY_UPDATE_SQL_REVIEW_REQUIRED')
    return source[:m.end()]+"\n    if(neonOriginalQa) await AuthService.editOriginalNeonCompany("+m[1]+".toMap());\n"+source[m.end():]

def bind_original_company_delete_guard(source):
    # The original delete method also removes sectors, worksites and panels.
    # In Neon QA never physically delete a company, even if the old count is zero.
    pat=r'(?m)^  (?:static\s+)?Future<bool>\s+deleteCompanyIfUnused\(\s*String\s+\w+\s*\)\s*async\s*\{'
    hits=list(re.finditer(pat,source))
    if len(hits)!=1: raise ValueError('ORIGINAL_COMPANY_DELETE_REVIEW_REQUIRED')
    m=hits[0]
    tail=source[m.end():]
    end=re.search(r'(?m)^  \}',tail)
    if end is None or not re.search(r"\b\w+\.delete\(\s*['\"]companies['\"]",tail[:end.start()]):
        raise ValueError('ORIGINAL_COMPANY_DELETE_SQL_REVIEW_REQUIRED')
    return source[:m.end()]+"\n    if(neonOriginalQa)return false; // Preserve all local records; central lifecycle only.\n"+source[m.end():]

def bind_original_inspection_insert(source):
    # Recognize only a single, explicit original insert in insertInspection.
    # No other insert, update, deletion or old queue is intercepted.
    method=re.search(r'(?m)^  (?:static\s+)?Future<(?:void|int)>\s+insertInspection\([^;{}]*\)\s*async\s*\{',source)
    if method is None: return None
    tail=source[method.end():]
    end=re.search(r'(?m)^  \}',tail)
    if end is None: return None
    body=tail[:end.start()]
    pattern=re.compile(r"(?P<db>\w+)\.insert\(\s*'inspections'\s*,\s*(?P<row>\w+(?:\.toMap\(\))?)\s*(?P<opts>,\s*(?:conflictAlgorithm:\s*ConflictAlgorithm\.\w+\s*,?)?)?\s*\)")
    matches=list(pattern.finditer(body))
    if len(matches)!=1:return None
    m=matches[0]
    if not re.search(r'\bfinal\s+'+re.escape(m['db'])+r'\s*=\s*await\s+(?:this\.)?database\s*;',body[:m.start()]):return None
    opts=m['opts'] or ''
    replacement="NeonOriginalInspectionInsert.insert("+m['db']+", "+m['row']+", (neonTx, neonRow) => neonTx.insert('inspections', neonRow"+opts+"))"
    new=body[:m.start()]+replacement+body[m.end():]
    return "import 'neon_pilot/neon_original_inspection_insert_v1.dart';\n"+source[:method.end()]+new+tail[end.start():]

def bind_original_inspection_children(source):
    # Each named original writer has a literal table and explicit map.
    # Fail closed on unknown call shapes instead of intercepting all inserts.
    reviewed={'insertAnswer':'answers','upsertAnswer':'answers',
              'upsertNonConformity':'non_conformities','insertAction':'action_plans'}
    bound=[]
    for name,table in reviewed.items():
        method=re.search(r'(?m)^  (?:static\s+)?Future<(?:void|int)>\s+'+name+r'\([^;{}]*\)\s*async\s*\{',source)
        if method is None:continue
        tail=source[method.end():]
        end=re.search(r'(?m)^  \}',tail)
        if end is None:continue
        body=tail[:end.start()]
        pattern=re.compile(r"(?P<db>\w+)\.insert\(\s*'"+table+r"'\s*,\s*(?P<row>\w+(?:\.toMap\(\))?)\s*(?P<opts>,\s*(?:conflictAlgorithm:\s*ConflictAlgorithm\.\w+\s*,?)?)?\s*\)")
        matches=list(pattern.finditer(body))
        if len(matches)!=1:continue
        m=matches[0]
        if not re.search(r'\bfinal\s+'+re.escape(m['db'])+r'\s*=\s*await\s+(?:this\.)?database\s*;',body[:m.start()]):continue
        opts=m['opts'] or ''
        replacement="NeonOriginalInspectionInsert.insertChild("+m['db']+", '"+table+"', "+m['row']+", (neonTx, neonRow) => neonTx.insert('"+table+"', neonRow"+opts+"))"
        source=source[:method.end()]+body[:m.start()]+replacement+body[m.end():]+tail[end.start():]
        bound.append(name)
    return source,bound

def bind_original_inspection_finalization(source):
    # Only replace the reviewed literal table update in the named method.
    # Its map, WHERE and conflict options are passed through unchanged.
    method=re.search(r'(?m)^  (?:static\s+)?Future<(?:void|int)>\s+updateInspectionFinalData\(',source)
    if method is None:return None
    # Named parameters may include braces; the first async body is explicit.
    tail=source[method.end():]
    body_start=re.search(r'\)\s*async\s*\{',tail)
    if body_start is None:return None
    offset=method.end()+body_start.end()
    tail=source[offset:]
    end=re.search(r'(?m)^  \}',tail)
    if end is None:return None
    body=tail[:end.start()]
    hits=list(re.finditer(r"\b(?P<db>\w+)\.update\(\s*'inspections'\s*,",body))
    if len(hits)!=1:return None
    m=hits[0]
    if not re.search(r'\bfinal\s+'+re.escape(m['db'])+r'\s*=\s*await\s+(?:this\.)?database\s*;',body[:m.start()]):return None
    if not re.search(r"where:\s*['\"]id\s*=\s*\?['\"]",body[m.end():]):return None
    if not re.search(r'whereArgs:\s*\[\s*\w+\s*\]',body[m.end():]):return None
    replacement="NeonOriginalInspectionInsert.updateFinalData("+m['db']+", 'inspections',"
    return source[:offset]+body[:m.start()]+replacement+body[m.end():]+tail[end.start():]


def bind_original_report_email(source):
    # Preserve the original dialog and report generation; intercept only the
    # report service before reading the legacy URL/key.
    marker="    final db = AppDatabase.instance;"
    if source.count(marker)!=1 or "class ReportEmailService" not in source:
        raise ValueError('Unrecognized original report email service')
    code="""    if (neonOriginalQa) {
      final session = NeonOriginalSession.auth;
      if (session == null) throw StateError('Entre novamente na sua conta Auditar.');
      try {
        final result = await session.originalReportEmail(companyId,
          inspectionId: inspectionId, to: to, cc: cc, fileName: fileName, bytes: bytes);
        if (result['historyPending'] == true) {
          return 'PDF aceito pelo provedor; histórico pendente. Não repita o envio.';
        }
        return result['message'] as String;
      } catch (_) {
        throw StateError('Envio não confirmado. Confira o histórico antes de repetir. Não há reenvio automático.');
      }
    }
"""
    return IMPORT+'\n'+source.replace(marker,code+marker,1)



def bind_original_report_history(source):
    # Reuse the existing Central de documentos and its history tab.
    if 'class DocumentDeliveryService' not in source or 'ReportRecipients.parse(to, cc)' not in source:
        raise ValueError('Original multi-recipient delivery service not recognized')
    source=inject(source,
      r'static Future<List<Map<String,\s*dynamic>>>\s+history\(\s*String companyId\s*,?\s*\)\s*async\s*\{',
      """    if (neonOriginalQa) {
      final session = NeonOriginalSession.auth;
      if (session == null) throw StateError('Entre novamente na sua conta Auditar.');
      final items = await session.originalReportEmailHistory(companyId);
      if (!identical(session, NeonOriginalSession.auth)) throw StateError('Sessão encerrada.');
      return items.map((r) => <String, dynamic>{
        ...r, 'documentId': r['inspectionId'], 'title': r['fileName'],
        'error': r['status'] == 'UNKNOWN' ? 'Envio não confirmado; não repetir automaticamente.'
          : r['status'] == 'SENDING' ? 'Reserva em processamento ou pendente.'
          : 'Aceito pelo provedor; recebimento não confirmado.',
      }).toList();
    }""")
    # Same recipients as the original; central ledger replaces obsolete local UUIDs.
    source=inject(source,r'static Future<String> send\(\{[^;]*?\}\)\s*async\s*\{',
      """    if (neonOriginalQa) {
      final session = NeonOriginalSession.auth;
      if (session == null || !NeonOriginalSession.canAccess(companyId)) {
        throw StateError('Empresa não autorizada.');
      }
      final error = ReportRecipients.validationError(to, cc);
      if (error != null) throw StateError(error);
      final recipients = ReportRecipients.parse(to, cc);
      if (recipients.isEmpty) throw StateError('Nenhum destinatário cadastrado.');
      final frozen = Uint8List.fromList(bytes);
      var accepted = 0;
      var pending = false;
      for (final recipient in recipients) {
        if (!identical(session, NeonOriginalSession.auth)) break;
        try {
          final result = await session.originalReportEmail(companyId,
            inspectionId: documentId, to: recipient, cc: '', fileName: fileName, bytes: frozen);
          accepted++;
          if (result['historyPending'] == true) pending = true;
        } catch (_) {
          // Stop the batch on uncertain response; never retry automatically.
          break;
        }
      }
      if (accepted == 0) throw StateError('Envio não confirmado. Consulte o histórico; não repita automaticamente.');
      final summary = '$accepted de ' + recipients.length.toString() + ' aceitos pelo provedor.';
      if (accepted != recipients.length || pending) {
        throw StateError(summary + ' Confira o histórico antes de repetir.');
      }
      return summary + ' Recebimento ainda não confirmado.';
    }""")
    return IMPORT+'\n'+source

def bind_original_report_history_screen(source):
    # Leave existing document list usable even when history is disabled.
    marker=r'final sent\s*=\s*await DocumentDeliveryService\.history\(c\.id\);'
    matches=list(re.finditer(marker,source))
    if len(matches)!=1: raise ValueError('Original document history loader not recognized')
    m=matches[0]
    return source[:m.start()]+"""List<Map<String, dynamic>> sent = [];
    try {
      sent = await DocumentDeliveryService.history(c.id);
    } catch (_) {
      if (!neonOriginalQa) rethrow;
      if (mounted && company?.id == c.id) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Histórico de e-mails indisponível. Não repita um envio não confirmado.')));
      }
    }"""+source[m.end():]

def apply(root,sources):
    lib=root/'lib'; svc=lib/'services'; pilot=lib/'neon_pilot'
    if not (pilot/'neon_device_auth_v1.dart').exists(): raise ValueError('Prepare native sources first')
    files={n:(svc/n).read_text(encoding='utf-8') for n in (
        'auth_service.dart','ai_assistant_service.dart','apps_script_http.dart','report_email_service.dart','document_delivery_service.dart',
        'sync_coordinator.dart','web_service_config.dart','offline_knowledge_cloud_service.dart')}
    if any(IMPORT in s for s in files.values()): raise ValueError('Duplicate original QA patch')
    a=files['auth_service.dart']
    a=IMPORT+"\nimport '../neon_pilot/neon_original_library_binding_v1.dart';\nimport '../neon_pilot/neon_original_company_bootstrap_v1.dart';\n"+a
    # Commit central identity first; only then permit the untouched original
    # local insert. A failed local insert is recoverable via next login.
    helper=r'''
  static Future<void> editOriginalNeonCompany(Map<String,Object?> row) async {
    if(!const bool.fromEnvironment('SST_NEON_REGISTRATION_WRITE_QA',defaultValue:false)) {
      throw StateError('Edição de empresa ainda não liberada nesta homologação.');
    }
    final auth=NeonOriginalSession.auth,user=_currentUser;
    final old=auth?.profile,id=row['id'],name=row['name'],rawCnpj=row['cnpj'];
    if(!neonOriginalQa||auth==null||old==null||user==null||
       !old.globalAdmin||!old.matchesLegacyUser(user.id)||id is! String||name is! String||
       (rawCnpj!=null&&rawCnpj is! String)||!const [1,true].contains(row['active'])) {
      throw StateError('Edição de empresa não autorizada.');
    }
    final matches=old.companies.where((c)=>c.legacyId==id&&c.role=='auditar_admin').toList();
    if(matches.length!=1)throw StateError('Empresa não autorizada.');
    final digits=(rawCnpj as String? ?? '').replaceAll(RegExp(r'[^0-9]'),'');
    if(rawCnpj!=null&&(rawCnpj as String).trim().isNotEmpty&&digits.length!=14) {
      throw StateError('Confira o CNPJ da empresa.');
    }
    String? location(String key){
      final value=row[key];
      if(value==null)return null;
      if(value is! String)throw StateError('Cadastro de localização inválido.');
      return value.trim().isEmpty?null:value.trim();
    }
    final company=await auth.editOriginalCompany(matches.single.id,name.trim(),digits.isEmpty?null:digits,
      city:location('city'),uf:location('uf')?.toUpperCase());
    if(!identical(NeonOriginalSession.auth,auth)||!identical(_currentUser,user)||
       auth.profile?.matchesLegacyUser(user.id)!=true||company.legacyId!=id) {
      throw StateError('Sessão alterada. Entre novamente.');
    }
  }
  static Future<void> registerOriginalNeonCompany(Map<String,Object?> row) async {
    final auth=NeonOriginalSession.auth, user=_currentUser;
    final old=auth?.profile;
    final id=row['id'],name=row['name'],rawCnpj=row['cnpj'];
    if(!neonOriginalQa||auth==null||old==null||user==null||
       !old.globalAdmin||!old.matchesLegacyUser(user.id)||
       id is! String||name is! String||
       (rawCnpj!=null&&rawCnpj is! String)||
       !const [1,true].contains(row['active'])) {
      throw StateError('Cadastro de empresa não autorizado.');
    }
    final digits=(rawCnpj as String? ?? '').replaceAll(RegExp(r'[^0-9]'),'');
    if(rawCnpj!=null&&(rawCnpj as String).trim().isNotEmpty&&digits.length!=14) {
      throw StateError('Confira o CNPJ da empresa.');
    }
    String? location(String key){
      final value=row[key];
      if(value==null)return null;
      if(value is! String)throw StateError('Cadastro de localização inválido.');
      return value.trim().isEmpty?null:value.trim();
    }
    final company=await auth.createOriginalCompany(id,name.trim(),digits.isEmpty?null:digits,
      city:location('city'),uf:location('uf')?.toUpperCase());
    final fresh=auth.profile;
    if(!identical(NeonOriginalSession.auth,auth)||!identical(_currentUser,user)||
        fresh==null||!fresh.globalAdmin||!fresh.matchesLegacyUser(user.id)||
        company.legacyId!=id||fresh.companies.any((c)=>c.legacyId==null)||
        !fresh.companies.map((c)=>c.legacyId).toSet().containsAll(user.companyIds)) {
      throw StateError('Sessão ou vínculo alterado. Entre novamente.');
    }
    _currentUser=AuditarUser.fromMap({
      'id':user.id,'name':fresh.name,'email':user.email,
      'role':'admin','active':true,'allCompanies':false,
      'companyIds':[for(final c in fresh.companies)c.legacyId!],
    });
    await _writeIdentitySettings();
  }
'''
    login_marker=re.search(r'(?m)^  static Future<AuditarUser> login\(',a)
    if login_marker is None: raise ValueError('ORIGINAL_COMPANY_AUTH_BINDING_REVIEW_REQUIRED')
    a=a[:login_marker.start()]+helper+'\n'+a[login_marker.start():]
    a=inject(a,r'static Future<AuditarUser> login\(\{[^{}]*required String username,[^{}]*required String password,[^{}]*\}\)\s*async\s*\{',r'''
    if(neonOriginalQa) {
      final p=await NeonOriginalSession.login(username.trim(),password);
      // Only the verified global administrative privilege opens the empty-base
      // company registration screen. Local company access remains explicitly scoped.
      final user=AuditarUser.fromMap({
        'id':p.legacyUserId,'name':p.name,'email':username.trim(),
        'role':p.globalAdmin?'admin':'tecnico','active':true,'allCompanies':false,
        'companyIds':[for(final c in p.companies)c.legacyId!],
      });
      try {
        await AppDatabase.activateUser(user.id,migrateLegacy:false);
        if(NeonOriginalSession.auth?.profile?.matchesLegacyUser(user.id)!=true) {
          throw StateError('Sessão encerrada.');
        }
        final auth=NeonOriginalSession.auth!;
        await seedOriginalQaCompanies(await AppDatabase.instance.database,p,auth.epoch,
          authorized:()=>identical(NeonOriginalSession.auth,auth)&&identical(auth.profile,p));
        _currentUser=user;
        _sessionToken='';
        await _writeIdentitySettings();
        NeonOriginalLibraryBinding.bind(NeonOriginalSession.auth!);
        return user;
      }catch(_) {
        NeonOriginalSession.close();
        _currentUser=null;
        _sessionToken='';
        await AppDatabase.deactivateUser();
        rethrow;
      }
    }
''')
    # Preserve original method implementations, including offline auth for legacy builds.
    a=inject(a,r'static Future<void> initialize\([^)]*\)\s*async\s*\{', "    if(neonOriginalQa){NeonOriginalSession.close();_currentUser=null;_sessionToken='';return;}")
    a=inject(a,r'static Future<void> activateSavedSession\(\)\s*async\s*\{',"    if(neonOriginalQa)return;")
    a=inject(a,r'static Future<void> _persist\(\)\s*async\s*\{',"    if(neonOriginalQa)return;")
    a=inject(a,r'static bool canAccessCompany\(String companyId\)\s*\{',"    if(neonOriginalQa)return NeonOriginalSession.canAccess(companyId);")
    a=inject(a,r'static Future<bool> verifySession\(\)\s*async\s*\{',r'''
    if(neonOriginalQa) {
      final session=NeonOriginalSession.auth, id=_currentUser?.id;
      if(session==null||id==null)return false;
      try {
        final p=await session.refreshProfile();
        if(!p.matchesLegacyUser(id)||!identical(session,NeonOriginalSession.auth)){
          await logout();return false;
        }
        // Refuse membership or role changes until the original local scope
        // is reopened. Refresh company metadata only in the verified account.
        final previous=_currentUser!.companyIds.toSet();
        final now=p.companies.map((c)=>c.legacyId).toSet();
        if(previous.length!=now.length||!now.containsAll(previous)||
            p.role!=(_currentUser!.isAdmin?'admin':'tecnico')||
            p.globalAdmin!=_currentUser!.isAdmin){
          await logout();return false;
        }
        await seedOriginalQaCompanies(await AppDatabase.instance.database,p,session.epoch,
          authorized:()=>identical(NeonOriginalSession.auth,session)&&identical(session.profile,p)&&_currentUser?.id==id);
        if(!identical(NeonOriginalSession.auth,session)||!identical(session.profile,p)||_currentUser?.id!=id)return false;
        return true;
      }catch(_){await logout();return false;}
    }
''')
    a=inject(a,r'static Future<void> logout\(\)\s*async\s*\{',r'''
    if(neonOriginalQa) {
      NeonOriginalSession.close();
      NeonOriginalLibraryBinding.unbind();
      _currentUser=null;_sessionToken='';
      await AppDatabase.deactivateUser();
      return;
    }
''')
    a=inject(a,r'static Future<Map<String,\s*dynamic>> _post\([^;]*?\)\s*async\s*\{',"    if(neonOriginalQa)throw StateError('Rota antiga desabilitada durante a homologação.');")
    a=inject(a,r'static bool get isSignedIn\s*=>', "      neonOriginalQa ? (_currentUser != null && NeonOriginalSession.signedIn) :")
    files['report_email_service.dart']=bind_original_report_email(files['report_email_service.dart'])
    files['document_delivery_service.dart']=bind_original_report_history(files['document_delivery_service.dart'])
    email_screen=lib/'screens/document_dispatch_center_screen.dart'
    email_screen_source=IMPORT+'\n'+bind_original_report_history_screen(email_screen.read_text(encoding='utf-8'))
    files['auth_service.dart']=a
    a=files['ai_assistant_service.dart']
    a=IMPORT+'\n'+a
    a=inject(a,r'static Future<AiAssistantReply> _send\([^;]*?\)\s*async\s*\{',r'''
    if(neonOriginalQa) {
      try{
        final d=await NeonOriginalSession.ai(payload);
        if(d['ok']!=true)return AiAssistantReply(success:false,message:'\${d['message']??'Análise indisponível.'}');
        return AiAssistantReply(success:true,message:'Sugestão preparada para sua revisão.',result:Map<String,dynamic>.from(d['result'] as Map));
      }catch(_){
        return const AiAssistantReply(success:false,message:'IA Neon indisponível ou empresa não autorizada. Registro preservado.');
      }
    }
'''.replace(r'\$', '$'))
    # Reuse verified Company objects from original methods, not a display
    # name or a guessed default company. Include non-photo modes as well.
    a,n=bind_original_company_ids(a)
    if n<1: raise ValueError('Original photo payload marker not found')
    print('Original direct AI payloads with explicit company ID:',n)
    a=adapt_photo_isolate(adapt_ronda_ai_bytes(adapt_checklist_ai(a)))
    audit_ai_calls(a)
    files['ai_assistant_service.dart']=a
    # Native legacy transport is blocked at the actual public method, even if
    # saved Apps Script URL/key are still present. No automatic old sync.
    files['apps_script_http.dart']=IMPORT+'\n'+inject(files['apps_script_http.dart'],
      r'static Future<[^>]+> postJson\([^;]*?\)\s*(?:async\s*)?\{',
      "    if(neonOriginalQa)throw StateError('Transporte antigo desabilitado nesta homologação.');")
    files['sync_coordinator.dart']=IMPORT+'\n'+inject(files['sync_coordinator.dart'],
      r'Future<void> _trySync\([^;]*?\)\s*async\s*\{',
      "    if(neonOriginalQa)return; // Never drain existing queues.")
    files['web_service_config.dart']=IMPORT+'\n'+inject(files['web_service_config.dart'],
      r'static Future<void> applyEmbeddedConfiguration\(\)\s*async\s*\{',
      "    if(neonOriginalQa)return;")
    files['offline_knowledge_cloud_service.dart']=IMPORT+'\n'+inject(files['offline_knowledge_cloud_service.dart'],
      r'static Future<void> _sync\(\)\s*async\s*\{',
      "    if(neonOriginalQa&&_neonRead==null)return;")
    main=(lib/'main.dart').read_text(encoding='utf-8')
    if 'if (neonPilotEnabled)' not in main: raise ValueError('Original/pilot gate missing')
    # QA build must enter the existing application, not the pilot shell.
    main=main.replace('if (neonPilotEnabled)', 'if (neonPilotEnabled && !neonOriginalQa)',1)
    main="import 'neon_pilot/neon_original_session_v1.dart';\n"+main
    renderer=svc/'ronda_standard3_pdf_service.dart'
    report=adapt_report(renderer.read_text(encoding='utf-8'))
    for name in ('neon_ronda_report_evidence_v1.dart','neon_ronda_report_native_v1.dart','neon_ronda_report_web_v1.dart','neon_original_ronda_codec_v1.dart','neon_original_session_v1.dart','neon_original_library_binding_v1.dart','neon_original_company_bootstrap_v1.dart','neon_browser_transport_v1.dart','neon_original_auth_native_v1.dart','neon_original_auth_web_v1.dart'):
        shutil.copyfile(sources/name,pilot/name)
    # Full original-app QA must not report success with unbound inspection
    # writers. Stop assembly rather than silently omit records from Neon.
    dbfile=lib/'database.dart'
    dbsource=bind_original_inspection_insert(bind_original_company_delete_guard(bind_original_company_update(bind_original_company_insert(bind_original_qa_database(dbfile.read_text(encoding='utf-8'))))))
    print('ORIGINAL_QA_DATABASE_PATH_ISOLATED')
    if dbsource is not None:
        for name in ('neon_original_inspection_insert_v1.dart','neon_original_company_map_v1.dart','neon_original_save_bridge_v1.dart','neon_core_sqlite_adapter_v1.dart','neon_sync_outbox_v1.dart','neon_sync_inbox_v1.dart','neon_original_inspection_signatures_v1.dart','neon_media_queue_v1.dart','neon_original_signature_file_v1.dart','neon_original_signature_read_native_v1.dart','neon_original_signature_read_web_v1.dart','neon_original_signature_sender_native_v1.dart','neon_original_signature_sender_web_v1.dart','neon_media_http_v1.dart'):
            shutil.copyfile(sources/name,pilot/name)
        finalization=bind_original_inspection_finalization(dbsource)
        if finalization is not None:
            dbsource=finalization
            print('ORIGINAL_INSPECTION_FINALIZATION_BOUND_QA_ONLY')
        else:
            raise ValueError('ORIGINAL_INSPECTION_FINALIZATION_REVIEW_REQUIRED')
        dbsource,children=bind_original_inspection_children(dbsource)
        expected={'insertAnswer','upsertAnswer','upsertNonConformity','insertAction'}
        missing=expected-set(children)
        if missing:
            raise ValueError('ORIGINAL_INSPECTION_CHILD_WRITERS_REVIEW_REQUIRED: '+','.join(sorted(missing)))
        print('ORIGINAL_INSPECTION_CHILD_WRITERS_BOUND',','.join(children))
        dbfile.write_text(dbsource,encoding='utf-8',newline='\n')
        coordinator=files['sync_coordinator.dart']
        guard="    if(neonOriginalQa)return; // Never drain existing queues."
        if coordinator.count(guard)!=1: raise ValueError('Original sync guard changed')
        shutil.copyfile(sources/'neon_foreground_sync_gate_v1.dart',pilot/'neon_foreground_sync_gate_v1.dart')
        coordinator= "import '../neon_pilot/neon_original_inspection_insert_v1.dart';\nimport '../neon_pilot/neon_foreground_sync_gate_v1.dart';\n"+coordinator.replace(guard,r'''
    if(neonOriginalQa){
      await _runNeonForeground();
      return;
    }
''',1)
        coordinator=inject(coordinator,r'void _handleConnectivity\(List<ConnectivityResult> results\)\s*\{',r'''
    if(neonOriginalQa){
      if(results.any((r)=>r!=ConnectivityResult.none))_runNeonForeground(reconnect:true);
      return;
    }
''')
        coordinator=inject(coordinator,r'void didChangeAppLifecycleState\(AppLifecycleState state\)\s*\{',r'''
    if(neonOriginalQa){
      if(state==AppLifecycleState.resumed)_runNeonForeground(reconnect:true);
      return;
    }
''')
        coordinator=inject(coordinator,r'void dispose\(\)\s*\{',r'''
    _neonForegroundGate.dispose();
''')
        coordinator=inject(coordinator,r'with WidgetsBindingObserver\s*\{',r'''
  final _neonForegroundGate=NeonForegroundSyncGate();
  Future<void> _runNeonForeground({bool reconnect=false})async{
    final auth=NeonOriginalSession.auth, profile=auth?.profile;
    if(!mounted||!neonOriginalSaveQa||auth==null||profile==null)return;
    bool current()=>mounted&&identical(auth,NeonOriginalSession.auth)&&identical(profile,auth.profile);
    await _neonForegroundGate.run(session:auth,current:current,reconnect:reconnect,
      online:()async{
        final results=await Connectivity().checkConnectivity();
        return results.any((r)=>r!=ConnectivityResult.none);
      },
      sync:()async{
        final db=await AppDatabase.instance.database;
        if(current())await NeonOriginalInspectionInsert.synchronize(db);
      });
  }
''')
        files['sync_coordinator.dart']=coordinator
        print('ORIGINAL_INSPECTION_INSERT_BOUND_QA_ONLY')
        print('ORIGINAL_SYNC_COORDINATOR_BOUND_QA_ONLY')
    else:
        raise ValueError('ORIGINAL_INSPECTION_INSERT_REVIEW_REQUIRED')
    # Keep the original route and screen name; QA must never invoke Apps Script
    # user management, nor imply that pending registration is available.
    users=lib/'screens/users_screen.dart'
    us=users.read_text(encoding='utf-8')
    test_original_users_screen_binding()
    us=bind_original_users_screen(us)
    us="import '../neon_pilot/neon_original_session_v1.dart';\nimport 'neon_original_user_directory.dart';\n"+us
    users.write_text(us,encoding='utf-8',newline='\n')
    shutil.copyfile(sources/'neon_original_user_directory_v1.dart',lib/'screens/neon_original_user_directory.dart')
    print('ORIGINAL_USERS_SCREEN_BOUND_REGISTRATION_OPT_IN_QA')
    from patch_neon_original_cipa_staff_v1 import apply as bind_cipa_staff
    bind_cipa_staff(root,sources)
    email_screen.write_text(email_screen_source,encoding='utf-8',newline='\n')
    renderer.write_text(report,encoding='utf-8',newline='\n')
    for name,s in files.items(): (svc/name).write_text(s,encoding='utf-8',newline='\n')
    (lib/'main.dart').write_text(main,encoding='utf-8',newline='\n')
    testdir=root/'test'
    testdir.mkdir(exist_ok=True)
    shutil.copyfile(sources/'neon_original_qa_db_test_v1.dart',testdir/'neon_original_qa_db_test.dart')
    shutil.copyfile(sources/'neon_original_qa_schema_test_v1.dart',testdir/'neon_original_qa_schema_test.dart')
    from patch_neon_sync_review_v1 import apply as bind_sync_review
    bind_sync_review(root,sources)
    print('ORIGINAL_ENTRY_QA_PATCH_READY; full original screens; no release')
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('app',type=Path);a=p.parse_args()
    test_original_users_screen_binding()
    apply(a.app,Path(__file__).resolve().parents[1]/'feature_sources')
