#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="${root}/build"
mkdir -p "${out}"

for src in "${root}"/*.sol; do
  solc --bin --abi --optimize -o "${out}" --overwrite "${src}"
done

ls -1 "${out}"
