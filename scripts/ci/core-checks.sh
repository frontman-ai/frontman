#!/usr/bin/env bash
set -euo pipefail

core=true
marketing=true
if [[ $1 == pull_request ]]; then
  paths=$(mktemp)
  trap 'rm -f "$paths"' EXIT
  git diff --name-only --no-renames -z "$2" "$3" -- > "$paths"
  if [[ -s $paths ]]; then
    core=false
    marketing=false
  fi

  while IFS= read -r -d '' path; do
    case "$path" in
      CHANGELOG.md|\
      apps/frontman_server/lib/frontman_server_web/router.ex|\
      apps/frontman_server/lib/frontman_server_web/controllers/integrations_controller.ex)
        marketing=true ;;
      .changeset/*.md|apps/frontman_server/README.md|\
      apps/frontman_server/lib/*.ex|apps/frontman_server/lib/*.heex|\
      apps/frontman_server/config/*.exs|apps/frontman_server/priv/repo/migrations/*.exs|\
      apps/frontman_server/mix.exs|apps/frontman_server/mix.lock|\
      apps/frontman_server/test/*.ex|apps/frontman_server/test/*.exs|apps/frontman_server/test/browser/*.mjs|\
      test/e2e/tests/*.test.ts|test/e2e/helpers/*.ts|test/e2e/global-setup.ts|test/e2e/vitest.config.ts)
        ;;
      *)
        core=true
        marketing=true
        break ;;
    esac
  done < "$paths"
fi

printf 'core=%s\nmarketing=%s\n' "$core" "$marketing"
