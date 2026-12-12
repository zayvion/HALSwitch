#!/bin/sh
# Bind the app to the exact worker built by its dependency, including both slices.
set -eu
checksum=$(/usr/bin/openssl dgst -sha256 -r "$SCRIPT_INPUT_FILE_0")
digest=${checksum%% *}
test "${#digest}" -eq 64
printf '/// SHA-256 of the matching one-shot worker. Generated at build time.\nlet helperDigest = "%s"\n' "$digest" > "$SCRIPT_OUTPUT_FILE_0"
