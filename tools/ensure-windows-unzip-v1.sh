#!/usr/bin/env bash
# GitHub Windows runners sometimes lack unzip. Flutter setup.sh uses
# exactly: unzip -q -o ARCHIVE -d DEST. Python is already on these runners.
set -euo pipefail
if command -v unzip >/dev/null 2>&1; then
  echo 'Windows unzip already available'
  exit 0
fi
command -v python >/dev/null
shim="$(cygpath -u "$RUNNER_TEMP")/sst-flutter-unzip"
mkdir -p "$shim"
cat > "$shim/unzip" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
if [[ $# -ne 5 || "$1" != '-q' || "$2" != '-o' || "$4" != '-d' ]]; then
  echo 'Unsupported unzip arguments' >&2
  exit 2
fi
python -m zipfile -e "$3" "$5"
SH
chmod +x "$shim/unzip"
# Smoke-test the exact argument contract before installing Flutter.
testdir="$(mktemp -d)"
trap 'rm -rf "$testdir"' EXIT
printf 'sst-unzip-ok' > "$testdir/fixture.txt"
python -m zipfile -c "$testdir/fixture.zip" "$testdir/fixture.txt"
"$shim/unzip" -q -o "$testdir/fixture.zip" -d "$testdir/extracted"
test "$(cat "$testdir/extracted/fixture.txt")" = 'sst-unzip-ok'
cygpath -w "$shim" >> "$GITHUB_PATH"
echo 'WINDOWS_UNZIP_FALLBACK_OK'
