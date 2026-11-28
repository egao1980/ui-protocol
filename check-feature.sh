#!/usr/bin/env bash
# team-solve verdict for ui-protocol U0 (brief: cl-stack docs/capabilities/ui.md,
# "check-feature.sh"). Run from the checkout root. Dependencies come from GHCR
# through cl-repo; the test-op runs ui-protocol/tests (Rove).
set -euo pipefail
cd "$(dirname -- "$0")"
exec cl-repo test --system ui-protocol "$@"
