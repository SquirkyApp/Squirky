#!/bin/bash
# Run from a checkout or an exported source tree. No personal configuration.
set -euo pipefail
cd "$(dirname "$0")/.."
checks=(scripts/check-*.sh)
failed=()
for check in "${checks[@]}"; do
  printf '\n== %s ==\n' "$check"
  if ! bash "$check"; then failed+=("$check"); fi
done
if (( ${#failed[@]} )); then
  printf 'FAILED %s\n' "${failed[@]}" >&2
  exit 1
fi
echo "Passed ${#checks[@]} suites. Live hardware and distribution checks are separate."
