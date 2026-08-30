#!/usr/bin/env bash

set -euo pipefail

export LD_LIBRARY_PATH="/app/unity_discussions/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

# The app already runs inside Flatpak's sandbox. Letting WebKit spawn an
# additional bubblewrap sandbox for its WebProcess can crash WPE under Flatpak.
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1

cd /app/unity_discussions
exec /app/unity_discussions/unity_discussions "$@"
