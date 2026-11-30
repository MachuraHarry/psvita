#!/bin/bash
# Fertigen Spielordner (wie vita-native.sh ihn aufs Tablet legt) in den lokalen Store legen.
# Entschlüsselt wird hier nichts. Vorher: native32/vita-native.sh <ID>  (oder wenigstens Abbilder und app0).
set -euo pipefail
P=$(cd "$(dirname "$0")/.." && pwd)
exec python3 -I "$P/store/publish.py" "$@"
