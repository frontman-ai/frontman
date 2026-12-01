#!/usr/bin/env bash
set -euo pipefail

classifier=$(cd "$(dirname "$0")" && pwd)/core-checks.sh
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q
blob=$(git hash-object -w --stdin </dev/null)

tree() {
  git read-tree --empty
  for path in "$@"; do
    git update-index --add --cacheinfo "100644,$blob,$path"
  done
  git write-tree
}

expect() {
  local description=$1 expected=$2 actual
  shift 2
  actual=$(bash "$classifier" "$@")
  if [[ $actual != "$expected" ]]; then
    printf 'FAIL: %s\nExpected:\n%s\nGot:\n%s\n' "$description" "$expected" "$actual" >&2
    exit 1
  fi
  echo "PASS: $description"
}

full=$'core=true\nmarketing=true'
marketing_only=$'core=false\nmarketing=true'
skip=$'core=false\nmarketing=false'
auth=apps/frontman_server/lib/frontman_server_web/user_auth.ex
empty=$(tree)
narrow=$(tree "$auth" apps/frontman_server/test/frontman_server_web/user_auth_test.exs \
  test/e2e/helpers/auth.ts test/e2e/tests/oauth-start.test.ts .changeset/auth.md)
expect 'auth, server tests, E2E and release note' "$skip" pull_request "$empty" "$narrow"
expect 'main push with the same changes' "$full" push "$empty" "$narrow"
expect 'empty PR diff' "$full" pull_request "$empty" "$empty"

server=apps/frontman_server
work_email=$(tree CHANGELOG.md "$server/README.md" "$server/config/config.exs" \
  "$server/lib/frontman_server/accounts.ex" "$server/lib/frontman_server/accounts/user.ex" \
  "$server/lib/frontman_server/accounts/user_identity.ex" "$server/lib/frontman_server/accounts/workos.ex" \
  "$server/lib/frontman_server_web/controllers/oauth_controller.ex" \
  "$server/lib/frontman_server_web/controllers/user_session_controller.ex" \
  "$server/lib/frontman_server_web/controllers/user_session_html/new.html.heex" \
  "$server/test/frontman_server/accounts_test.exs" \
  "$server/test/frontman_server_web/controllers/connect_handoff_controller_test.exs" \
  "$server/test/frontman_server_web/controllers/user_registration_controller_test.exs" \
  "$server/test/frontman_server_web/controllers/user_session_controller_test.exs" \
  test/e2e/tests/oauth-start.test.ts)
expect 'PR #2284: work-email sign-in with server README and changelog' "$marketing_only" pull_request "$empty" "$work_email"

for path in CHANGELOG.md apps/frontman_server/lib/frontman_server_web/router.ex \
  apps/frontman_server/lib/frontman_server_web/controllers/integrations_controller.ex; do
  expect "marketing reads $path" "$marketing_only" pull_request "$empty" "$(tree "$path" "$auth")"
done

for path in libs/client/src/Client__App.res yarn.lock Makefile .github/workflows/ci.yml \
  apps/frontman_server/assets/package.json test/e2e/fixtures/nextjs/package.json \
  test/otel-compat/run.mjs apps/marketing/astro.config.mjs unknown/file; do
  expect "mixed PR with $path" "$full" pull_request "$empty" "$(tree "$auth" "$path")"
done

expect 'move from a shared path to a narrow path' "$full" pull_request \
  "$(tree libs/client/src/Client__App.res)" "$(tree "$auth")"

if bash "$classifier" pull_request missing-base "$narrow" > output 2> error; then
  echo 'Missing PR base must fail change detection' >&2
  exit 1
fi
[[ ! -s output ]]
echo 'PASS: failed diff emits no decision'
