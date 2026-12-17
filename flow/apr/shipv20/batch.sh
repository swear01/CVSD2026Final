#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")"
sha256sum -c batch.sha256
bash pull.sh "$1" "$2"
flock -x /tmp/a1ship_claim_host2.lock bash export.sh "$1" "$2"
bash post.sh "$1" "$2"
