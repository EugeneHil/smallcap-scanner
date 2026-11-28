#!/bin/zsh
# Records fixture responses from the live TradingView scanner endpoint for the
# decoding tests. The market may be closed: the endpoint then answers with the
# last session's values, which is exactly what the fixtures are for.
#
# Usage: scripts/capture-fixtures.sh
# Writes: Tests/SmallCapScannerCoreTests/Fixtures/{premarket,regular,reference-aapl,zero-rows}.json

set -euo pipefail

ENDPOINT="https://scanner.tradingview.com/america/scan"
OUTDIR="$(cd "$(dirname "$0")/.." && pwd)/Tests/SmallCapScannerCoreTests/Fixtures"
mkdir -p "$OUTDIR"

PREMARKET_BODY='{"filter":[{"left":"exchange","operation":"in_range","right":["NASDAQ","NYSE","AMEX"]},{"left":"typespecs","operation":"has_none_of","right":["etf"]},{"left":"premarket_volume","operation":"greater","right":1000000},{"left":"premarket_close","operation":"greater","right":0.3},{"left":"premarket_close","operation":"less","right":40},{"left":"premarket_change","operation":"greater","right":-3}],"columns":["name","premarket_volume","float_shares_outstanding","premarket_close","premarket_change","market_cap_calc","country","typespecs","update_mode","update_time","premarket_time"],"sort":{"sortBy":"premarket_volume","sortOrder":"desc"},"range":[0,2000]}'

REGULAR_BODY='{"filter":[{"left":"exchange","operation":"in_range","right":["NASDAQ","NYSE","AMEX"]},{"left":"typespecs","operation":"has_none_of","right":["etf"]},{"left":"volume|5","operation":"greater","right":500000},{"left":"close","operation":"greater","right":0.3},{"left":"close","operation":"less","right":40},{"left":"change_from_open","operation":"greater","right":-5}],"columns":["name","volume|5","float_shares_outstanding","change_from_open","close","country","market_cap_calc","typespecs","update_mode","update_time","time"],"sort":{"sortBy":"volume|5","sortOrder":"desc"},"range":[0,2000]}'

REFERENCE_BODY='{"filter":[{"left":"name","operation":"equal","right":"AAPL"}],"columns":["name","premarket_time","time","update_mode","update_time"],"range":[0,1]}'

ZERO_ROWS_BODY='{"filter":[{"left":"exchange","operation":"in_range","right":["NASDAQ","NYSE","AMEX"]},{"left":"typespecs","operation":"has_none_of","right":["etf"]},{"left":"premarket_volume","operation":"greater","right":1000000000000}],"columns":["name","premarket_volume","float_shares_outstanding","premarket_close","premarket_change","market_cap_calc","country","typespecs","update_mode","update_time","premarket_time"],"sort":{"sortBy":"premarket_volume","sortOrder":"desc"},"range":[0,2000]}'

capture() {
    local name="$1" body="$2"
    printf '%s' "$body" | curl -sS -X POST -H 'Content-Type: application/json' --data-binary @- "$ENDPOINT" -o "$OUTDIR/$name.json"
    python3 - "$OUTDIR/$name.json" "$name" <<'PY'
import json, sys
path, name = sys.argv[1], sys.argv[2]
d = json.load(open(path))
if d.get("error"):
    sys.exit(f"{name}.json: endpoint error: {d['error']}")
print(f"{name}.json: totalCount={d.get('totalCount')}")
PY
}

capture premarket "$PREMARKET_BODY"
capture regular "$REGULAR_BODY"
capture reference-aapl "$REFERENCE_BODY"
capture zero-rows "$ZERO_ROWS_BODY"
