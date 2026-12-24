#!/usr/bin/env bash
# A link made on an Apple TV is opened in somebody else's BROWSER. That hop is
# the whole contract, and nothing else in the test suite covers it: the Swift
# encoder and the JS decoder are different languages, different compressors and
# different base64 implementations, and they agree or the feature is broken for
# every person who receives a link.
#
# So: the SHIPPED Swift must write the committed link's form (here, on a Mac), and the
# SHIPPED JavaScript must decode that link (tools/test_share_blob.mjs, on Linux).
#
#   bash tools/test_share_crossplatform.sh
set -euo pipefail
cd "$(dirname "$0")/.."

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/main.swift" <<'SWIFT'
@main
struct Harness {
    static func main() {
        let ids = ["the-grapes-of-wrath-1940", "hog-wild_1930", "TheGeneral720p1926",
                   "los-tallos-amargos-1956", "1912GeorgesMeliesALaConqueteDuPole"]
        if let b = PlaylistShare.blob(name: "Fordy Things", archiveIDs: ids) { print(b) }
    }
}
SWIFT

DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer} \
  xcrun swiftc -O -parse-as-library \
    ArchiveWatch/ArchiveWatch/Services/PlaylistShare.swift "$TMP/main.swift" \
    -o "$TMP/awshare"

BLOB="$("$TMP/awshare")"
[ -n "$BLOB" ] || { echo "FAIL  the Swift encoder produced nothing"; exit 1; }
echo "  Swift produced ${#BLOB} chars"

# The same wire form as the committed link: unpadded base64url, raw DEFLATE, the same JSON.
# tools/test_share_blob.mjs has watch.js decode that link. Key order varies from run to run,
# so the two are compared as JSON.
python3 - "$BLOB" tools/fixtures/share_blob.txt <<'PY'
import base64, json, re, sys, zlib
def read(b):
    assert re.fullmatch(r"[A-Za-z0-9_-]+", b) and b[0] != "0", "not an unpadded base64url, compressed link"
    return json.loads(zlib.decompress(base64.urlsafe_b64decode(b + "=" * (-len(b) % 4)), -15))
new, kept = read(sys.argv[1]), read(open(sys.argv[2]).read().strip())
assert new == kept, f"Swift now writes {new}; the committed link holds {kept}"
print("  PASS  a Swift-made link has the wire form the browser test decodes")
PY
