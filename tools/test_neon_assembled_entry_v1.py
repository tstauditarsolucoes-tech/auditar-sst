"""Check the fully assembled app and install a QA-only Flutter widget test."""
from pathlib import Path
import sys

root=Path(sys.argv[1])
main=(root/"lib/main.dart").read_text(encoding="utf-8")
gate="if (neonPilotEnabled)"
assert main.count(gate)==1
assert main.index(gate)<main.index("runApp(neonPilotApp())")
assert main.index("runApp(neonPilotApp())")<main.index("runApp(",main.index("runApp(neonPilotApp())")+len("runApp(neonPilotApp())"))
for path in ("lib/database.dart","lib/screens/home_screen.dart","lib/screens/login_screen.dart","lib/screens/express_round_screen.dart","lib/services/sync_coordinator.dart","lib/services/device_sync_service.dart"):
    assert (root/path).is_file(), "Missing integral application component: "+path
assert "SST_NEON_PILOT" in (root/"lib/neon_pilot/neon_integrated_entry_v1.dart").read_text(encoding="utf-8")
source=Path(__file__).resolve().parent.parent/"feature_sources/neon_integrated_entry_test_v1.dart"
test=source.read_text(encoding="utf-8").replace("import 'neon_integrated_entry_v1.dart';","import '../lib/neon_pilot/neon_integrated_entry_v1.dart';")
assert "../lib/neon_pilot/" in test
(root/"test").mkdir(exist_ok=True)
(root/"test/neon_assembled_entry_test.dart").write_text(test,encoding="utf-8")
print("NEON_ASSEMBLED_GATE_TEST_PREPARED")
