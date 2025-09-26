#!/bin/bash

# Get the directory of this script
SCRIPT_DIR=$(dirname "$0")

echo "creating minter canister"
dfx canister create ckbtc_minter

MINTER=$(dfx canister id ckbtc_minter)

# Deploy Token A with error checking
echo "Deploying trioBTC ledger token"
"$SCRIPT_DIR/deploy_token.sh" icrc1_ledger "trioBTC" "Trio BTC" $MINTER
if [ $? -ne 0 ]; then
  echo "trioBTC ledger token deployment failed."
  exit 1
fi

LEDGER=$(dfx canister id icrc1_ledger)
echo "deployed ledger with id: $LEDGER"

# ckBTC minter network
NETWORK="Regtest"

if [ "$NETWORK" == "Regtest" ]; then
    JSON_RPC_URL="http://ic-btc-integration:QPQiNaph19FqUsCrBRN0FII7lyM26B51fAMeBQzCb-E=@localhost:18444"
fi

CHECKER_NETWORK=""
if [ "$NETWORK" == "Regtest" ]; then
    CHECKER_NETWORK="regtest = record { json_rpc_url = \"$JSON_RPC_URL\" }"
    # CHECKER_NETWORK="testnet"
elif [ "$NETWORK" == "Testnet" ]; then
    CHECKER_NETWORK="testnet"
else
    CHECKER_NETWORK="mainnet"
fi

# Deploy btc_checker
echo "deploying btc_checker"
dfx deploy --argument "(opt variant {
    InitArg = record { 
        btc_network = variant {$CHECKER_NETWORK} ; 
        check_mode = variant {AcceptAll} ;
        num_subnet_nodes = 1 ;
    }
})" btc_checker
BTC_CHECKER_PRINCIPAL=$(dfx canister id btc_checker)
echo "deployed btc_checker with id: $BTC_CHECKER_PRINCIPAL"

RETREIVE_MIN_AMOUNT="1000"
MIN_CONFIRMATIONS="1"
QUEUE_NANOS="1000000000"
ECDSA_KEY_NAME="key_1"
CHECK_FEE="100"

echo "deploying ckbtc_minter"
dfx deploy ckbtc_minter --argument "(variant { 
    Init = record { 
        btc_network = variant {$NETWORK} ; 
        ledger_id = principal \"$LEDGER\"; 
        ecdsa_key_name = \"$ECDSA_KEY_NAME\"; 
        min_confirmations = opt $MIN_CONFIRMATIONS; 
        retrieve_btc_min_amount = $RETREIVE_MIN_AMOUNT;
        max_time_in_queue_nanos = $QUEUE_NANOS;
        check_fee = opt $CHECK_FEE; 
        btc_checker_principal = opt principal \"$BTC_CHECKER_PRINCIPAL\";
        mode = variant { GeneralAvailability };
    }
})"

echo "Done."