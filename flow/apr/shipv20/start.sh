#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")"
bash export.sh "$1" "$2"
bash post.sh "$1" "$2"
