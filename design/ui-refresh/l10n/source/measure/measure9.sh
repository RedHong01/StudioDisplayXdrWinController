#!/bin/bash
# measure9.sh PORT lang...: every state of m9.html (with the real fonts), one language after the other; result in shots/m9-<lang>.txt
cd "$(dirname "$0")"; P=$1; shift
for l in "$@"; do perl tools-mk.pl steps/m9-$l.json $l; timeout 100 powershell.exe -NoProfile -ExecutionPolicy Bypass -File cdp2.ps1 -Page m9.html -Steps steps/m9-$l.json -W 1400 -H 1000 -Port $P -Reduce > shots/m9-$l.txt 2>&1; P=$((P+1)); echo "$l: $(grep -o 'exceptions: [0-9]*' shots/m9-$l.txt) $(grep -o '\\"ms\\": [0-9]*\|"ms": [0-9]*' shots/m9-$l.txt)"; done
