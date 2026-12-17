#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
arm=$1
seed=$2
key=$arm$seed
mkdir "runs/$key"
hapi job run "$HAPI_SESSION_ID" "ship$key" --progress unknown --label "$key TA SI + A76 2.90 hold QN and PAT0 1580 to 1660" --detach --detach-log "$PWD/runs/$key/job.log" --wake-on-terminal --wake-prompt "Inspect exp/a1/si/ship/runs/$key/{job.log,sta.json,sim.log,physical.log,sim/results.tsv}. Recover missing steps only. If floor below 1700 move to seal path per MAIN. Report to 759f8d5d-60ce-48ac-a9bb-67cceebfc174 and ledger. No duplicate draws." -- bash "$PWD/batch.sh" "$arm" "$seed"
