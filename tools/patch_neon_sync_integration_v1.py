#!/usr/bin/env python3
"""Apply sync-only hooks after the original QA assembly, without rewriting its other modules."""
from pathlib import Path
import argparse
import re
import shutil
import tempfile
from patch_neon_sync_review_v1 import bind as bind_home

BASELINE = r'''
    if(neonOriginalQa){
      if(!neonOriginalSaveQa||!NeonOriginalSession.signedIn)return;
      try{
        await NeonOriginalInspectionInsert.synchronize(await AppDatabase.instance.database);
      }catch(_){
        // Keep the durable queue for the next original foreground timer.
        // Never fall back to Apps Script or acknowledge an uncertain write.
      }
      return;
    }
'''
NEW = r'''
    if(neonOriginalQa){
      await _runNeonForeground();
      return;
    }
'''
GATE_IMPORT="import '../neon_pilot/neon_foreground_sync_gate_v1.dart';"

def inject(source,pattern,code):
    matches=list(re.finditer(pattern,source,re.S|re.M))
    if len(matches)!=1:
        raise ValueError('SYNC_INTEGRATION_ANCHOR_REQUIRED: '+pattern)
    i=matches[0].end()
    return source[:i]+'\n'+code+'\n'+source[i:]

def bind_coordinator(coordinator):
    if GATE_IMPORT in coordinator or '_neonForegroundGate' in coordinator:
        raise ValueError('SYNC_INTEGRATION_ALREADY_APPLIED')
    if coordinator.count(BASELINE)!=1:
        raise ValueError('SYNC_INTEGRATION_BASELINE_REQUIRED')
    coordinator=GATE_IMPORT+'\n'+coordinator.replace(BASELINE,NEW,1)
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

    return coordinator

def apply(root,sources):
    lib=root/'lib'
    coordinator=lib/'services/sync_coordinator.dart'
    home=lib/'screens/home_screen.dart'
    # Validate both anchors before writing either file. Preserve every other
    # service, database, screen, and build flag from the upstream assembly.
    next_coordinator=bind_coordinator(coordinator.read_text(encoding='utf-8'))
    next_home=bind_home(home.read_text(encoding='utf-8'))
    copies=[
        ('neon_foreground_sync_gate_v1.dart',lib/'neon_pilot/neon_foreground_sync_gate_v1.dart'),
        ('neon_sync_conflict_review_v1.dart',lib/'screens/neon_sync_conflict_review.dart'),
        ('neon_original_conflict_button_v1.dart',lib/'screens/neon_original_conflict_button.dart')]
    for src,dst in copies:
        if not (sources/src).is_file() or not dst.parent.is_dir():
            raise ValueError('SYNC_INTEGRATION_INPUT_REQUIRED: '+src)
    for src,dst in copies: shutil.copyfile(sources/src,dst)
    coordinator.write_text(next_coordinator,encoding='utf-8',newline='\n')
    home.write_text(next_home,encoding='utf-8',newline='\n')
    print('ORIGINAL_SYNC_COORDINATOR_AND_REVIEW_BOUND_QA_ONLY')

def self_test(repo):
    source=repo/'source_overrides/Auditar_SST_v1_5_dashboard/lib'
    raw=(source/'services/sync_coordinator.dart').read_text(encoding='utf-8')
    baseline=inject(raw,r'Future<void> _trySync\([^;]*?\)\s*async\s*\{',BASELINE)
    home=(source/'screens/home_screen.dart').read_text(encoding='utf-8')
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp);lib=root/'lib'
        for folder in ('services','screens','neon_pilot'):(lib/folder).mkdir(parents=True)
        coordinator=lib/'services/sync_coordinator.dart'
        homefile=lib/'screens/home_screen.dart'
        coordinator.write_text(baseline,encoding='utf-8')
        homefile.write_text('unknown source',encoding='utf-8')
        try: apply(root,repo/'feature_sources')
        except ValueError: pass
        else: raise AssertionError('unknown Home accepted')
        assert coordinator.read_text(encoding='utf-8')==baseline
        assert not list((lib/'neon_pilot').iterdir())
        homefile.write_text(home,encoding='utf-8')
        apply(root,repo/'feature_sources')
        changed=coordinator.read_text(encoding='utf-8')
        assert changed.count(GATE_IMPORT)==1 and changed.count('await _runNeonForeground();')==1
        assert changed.count('_runNeonForeground(reconnect:true)')==2
        assert 'DeviceSyncService.synchronize()' in changed
        assert homefile.read_text(encoding='utf-8').count('const NeonOriginalConflictButton(),')==1
        try: apply(root,repo/'feature_sources')
        except ValueError: pass
        else: raise AssertionError('duplicate patch accepted')
        assert coordinator.read_text(encoding='utf-8')==changed
    print('SYNC_INTEGRATION_POST_ASSEMBLY_QA_OK')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('app',type=Path,nargs='?')
    parser.add_argument('--self-test',action='store_true')
    args=parser.parse_args()
    repo=Path(__file__).resolve().parents[1]
    if args.self_test: self_test(repo)
    elif args.app: apply(args.app,repo/'feature_sources')
    else: parser.error('app or --self-test required')
