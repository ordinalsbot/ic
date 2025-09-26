#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
DID_PATH="$SCRIPT_DIR/../minter/ckbtc_minter.did"
ARG_OUT_PATH="$SCRIPT_DIR/minter_arg.bin"
NETWORK="ic"
CYCLES="200_000_000_000_000"

# Defaults aligned with mainnet README
MODE="ReadOnly"                # ReadOnly | GeneralAvailability | RestrictedTo | DepositsRestrictedTo
ECDSA_KEY_NAME="key_1"
MIN_CONFIRMATIONS="72"         # nat32
RETRIEVE_MIN_AMOUNT="100_000"  # nat64 (satoshis)
QUEUE_NANOS="600_000_000_000"  # 10 minutes in nanoseconds

# Optional fields (all map to Candid optionals)
CHECK_FEE=""                       # nat64, e.g. 10_000
BTC_CHECKER_PRINCIPAL=""           # principal, e.g. abcd1-...-cai
GET_UTXOS_CACHE_EXP_SECONDS=""     # nat64 seconds

LEDGER_ID=""  # required

DRY_RUN=0
SKIP_DEPLOY=0

die() {
  echo "Error: $*" >&2
  exit 1
}

assert_tool() {
  command -v "$1" >/dev/null 2>&1 || die "Required tool '$1' not found in PATH"
}

usage() {
  cat <<EOF
Deploy ckBTC minter to mainnet using dfx, encoding init args via didc.

Required:
  --ledger-id <principal>         Ledger canister principal (minting account must be minter)

Optional (sane defaults provided):
  --mode <ReadOnly|GeneralAvailability|RestrictedTo|DepositsRestrictedTo>  (default: ${MODE})
  --min-confirmations <nat32>     (default: ${MIN_CONFIRMATIONS})
  --retrieve-min-amount <nat64>   (default: ${RETRIEVE_MIN_AMOUNT})
  --queue-nanos <nat64>           (default: ${QUEUE_NANOS})
  --ecdsa-key-name <text>         (default: ${ECDSA_KEY_NAME})
  --check-fee <nat64>             (optional)
  --btc-checker-principal <id>    (optional)
  --get-utxos-cache-exp-seconds <nat64>  (optional)
  --cycles <cycles>               (default: ${CYCLES})
  --network <ic|...>              (default: ${NETWORK})
  --arg-out <path>                (default: ${ARG_OUT_PATH})
  --did <path>                    (default: ${DID_PATH})
  --dry-run                       Print actions, do not execute
  --skip-deploy                   Only encode args, do not deploy
  -h|--help

Examples:
  $(basename "$0") \
    --ledger-id mxzaz-hqaaa-aaaar-qaada-cai \
    --mode ReadOnly \
    --min-confirmations 72 \
    --retrieve-min-amount 100_000 \
    --queue-nanos 600_000_000_000

  $(basename "$0") \
    --ledger-id mxzaz-hqaaa-aaaar-qaada-cai \
    --mode GeneralAvailability \
    --btc-checker-principal rwlgt-iiaaa-aaaaa-aaaaa-cai \
    --check-fee 10_000 \
    --get-utxos-cache-exp-seconds 600 \
    --cycles 200_000_000_000_000
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ledger-id) LEDGER_ID="${2:-}"; shift 2 ;;
    --mode) MODE="${2:-}"; shift 2 ;;
    --min-confirmations) MIN_CONFIRMATIONS="${2:-}"; shift 2 ;;
    --retrieve-min-amount) RETRIEVE_MIN_AMOUNT="${2:-}"; shift 2 ;;
    --queue-nanos) QUEUE_NANOS="${2:-}"; shift 2 ;;
    --ecdsa-key-name) ECDSA_KEY_NAME="${2:-}"; shift 2 ;;
    --check-fee) CHECK_FEE="${2:-}"; shift 2 ;;
    --btc-checker-principal) BTC_CHECKER_PRINCIPAL="${2:-}"; shift 2 ;;
    --get-utxos-cache-exp-seconds) GET_UTXOS_CACHE_EXP_SECONDS="${2:-}"; shift 2 ;;
    --cycles) CYCLES="${2:-}"; shift 2 ;;
    --network) NETWORK="${2:-}"; shift 2 ;;
    --arg-out) ARG_OUT_PATH="${2:-}"; shift 2 ;;
    --did) DID_PATH="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --skip-deploy) SKIP_DEPLOY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -n "$LEDGER_ID" ]] || { usage; die "--ledger-id is required"; }

# Validate mode
case "$MODE" in
  ReadOnly|GeneralAvailability|RestrictedTo|DepositsRestrictedTo) ;;
  *) die "Invalid --mode '$MODE'" ;;
esac

# Validate tools
assert_tool didc
assert_tool xxd
assert_tool dfx

[[ -f "$DID_PATH" ]] || die "Candid did not found at: $DID_PATH"

MODE_VARIANT="variant { ${MODE} }"

if [[ -n "$MIN_CONFIRMATIONS" ]]; then
  MIN_CONFIRMATIONS_FIELD="min_confirmations = opt ${MIN_CONFIRMATIONS};"
else
  MIN_CONFIRMATIONS_FIELD="min_confirmations = null;"
fi

if [[ -n "$CHECK_FEE" ]]; then
  CHECK_FEE_FIELD="check_fee = opt ${CHECK_FEE};"
else
  CHECK_FEE_FIELD="check_fee = null;"
fi

if [[ -n "$BTC_CHECKER_PRINCIPAL" ]]; then
  BTC_CHECKER_FIELD="btc_checker_principal = opt principal \"${BTC_CHECKER_PRINCIPAL}\";"
else
  BTC_CHECKER_FIELD="btc_checker_principal = null;"
fi

# kyt_principal and kyt_fee are deprecated; keep them null for mainnet
KYT_FEE_FIELD="kyt_fee = null;"
KYT_PRINCIPAL_FIELD="kyt_principal = null;"

if [[ -n "$GET_UTXOS_CACHE_EXP_SECONDS" ]]; then
  GET_UTXOS_CACHE_FIELD="get_utxos_cache_expiration_seconds = opt ${GET_UTXOS_CACHE_EXP_SECONDS};"
else
  GET_UTXOS_CACHE_FIELD="get_utxos_cache_expiration_seconds = null;"
fi

# Build the Candid value string safely (single line)
CANDID_VALUE="(variant { Init = record { "
CANDID_VALUE+="mode = ${MODE_VARIANT}; "
CANDID_VALUE+="btc_network = variant { Mainnet }; "
CANDID_VALUE+="ledger_id = principal \"${LEDGER_ID}\"; "
CANDID_VALUE+="ecdsa_key_name = \"${ECDSA_KEY_NAME}\"; "
CANDID_VALUE+="retrieve_btc_min_amount = ${RETRIEVE_MIN_AMOUNT}; "
CANDID_VALUE+="max_time_in_queue_nanos = ${QUEUE_NANOS}; "
CANDID_VALUE+="${MIN_CONFIRMATIONS_FIELD} "
CANDID_VALUE+="${CHECK_FEE_FIELD} "
CANDID_VALUE+="${KYT_FEE_FIELD} "
CANDID_VALUE+="${BTC_CHECKER_FIELD} "
CANDID_VALUE+="${KYT_PRINCIPAL_FIELD} "
CANDID_VALUE+="${GET_UTXOS_CACHE_FIELD} "
CANDID_VALUE+="} })"

echo "Encoding init args to: $ARG_OUT_PATH"
echo "  did: $DID_PATH"
echo "  network: $NETWORK"
echo "  ledger_id: $LEDGER_ID"
echo "  mode: $MODE"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "DRY RUN: didc encode -d $DID_PATH -t '(MinterArg)' '$CANDID_VALUE' | xxd -r -p > $ARG_OUT_PATH"
else
  didc encode -d "$DID_PATH" -t '(MinterArg)' "$CANDID_VALUE" | xxd -r -p > "$ARG_OUT_PATH"
fi

if [[ "$SKIP_DEPLOY" -eq 1 ]]; then
  echo "Skipping deploy as requested (--skip-deploy)."
  exit 0
fi

echo "Deploying minter with dfx..."
DFX_CMD=(dfx deploy --network "$NETWORK" minter --argument-file "$ARG_OUT_PATH" --with-cycles "$CYCLES")

if [[ "$DRY_RUN" -eq 1 ]]; then
  printf "DRY RUN: %q " "${DFX_CMD[@]}"; echo
else
  "${DFX_CMD[@]}"
fi

echo "Done."


