#!/usr/bin/env bash

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)" || exit
exec docker compose -f "$script_dir/../scanners/kics/compose.yml" run --rm kics
