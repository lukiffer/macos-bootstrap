#!/usr/bin/env bash
#
# Prepares a GitHub-hosted macOS runner for the end-to-end run. The runner image comes with Homebrew and many tools, so
# it is not a new Mac. Each step here is an explicit difference from a new Mac, with the reason.

set -eo pipefail

echo "Runner: $(sw_vers -productName) $(sw_vers -productVersion) $(uname -m), $(brew --version | head -n 1)"

# Nothing may ask for confirmation.
echo "HOMEBREW_NO_ASK=1" >> "${GITHUB_ENV:-/dev/null}"
