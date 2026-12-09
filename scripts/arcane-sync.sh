#!/usr/bin/env bash
set -euo pipefail

targets=$(jq -r --argjson changed "$CHANGED_PATHS" '
    . as $config
    | [$changed[] | split("/")[0:3] | join("/") + "/compose.yml"]
    | unique[]
    | . as $path
    | $config.stacks[$path] // empty
    | (.environment_id | @uri) as $environment
    | (.sync_id | @uri) as $sync
    | [$path, "\($config.endpoint | rtrimstr("/"))/agents/\($environment)/gitops/syncs/\($sync)?action=sync"]
    | @tsv
')

if [[ -z "$targets" ]]; then
    exit 0
fi

: "${ARCANE_API_KEY:?Set ARCANE_API_KEY to an Arcane key with gitops:sync}"
status=0
while IFS=$'\t' read -r stack url; do
    echo "Syncing $stack"
    if ! printf 'X-Api-Key: %s\n' "$ARCANE_API_KEY" |
        curl --disable --silent --show-error --fail --connect-timeout 10 --max-time 600 \
            --request POST --header @- "$url" |
        jq -e '.success == true' >/dev/null; then
        echo "Arcane sync failed for $stack. Check the Arcane Activity log." >&2
        status=1
    fi
done <<<"$targets"

exit "$status"
