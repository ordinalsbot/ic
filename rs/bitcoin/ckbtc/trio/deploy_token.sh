#!/bin/bash

# Usage: ./deploy_token.sh <canister_name> <token_symbol> <token_name>

CANISTER_NAME=$1
TOKEN_SYMBOL=$2
TOKEN_NAME=$3
MINTER=$4

# export MINTER=$(dfx --identity anonymous identity get-principal)
# export DEFAULT=$(dfx identity get-principal)

dfx deploy $CANISTER_NAME --argument "(variant { Init = \
record { \
     token_symbol = \"$TOKEN_SYMBOL\"; \
     token_name = \"$TOKEN_NAME\"; \
     minting_account = record { owner = principal \"${MINTER}\" }; \
     transfer_fee = 0; \
     metadata = vec {}; \
     initial_balances = vec { }; \
     archive_options = record { \
         num_blocks_to_archive = 1000; \
         trigger_threshold = 2000; \
         controller_id = principal \"${MINTER}\"; \
     }; \
 } \
})"
