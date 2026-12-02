#!/usr/bin/env bash
set -euo pipefail

version=0.21.0
case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) asset=linux-x64; sha=b30ada70855bd1fba843b5d8bf1806140a3a27ca83ff0ab388a77e8aa6abc2ba ;;
  Linux-aarch64) asset=linux-arm64; sha=aeeec5e6b375158347c700749ec948287eff4275cd83a1acd7953db6c28bb953 ;;
  Darwin-arm64) asset=darwin-arm64; sha=9614cadab8545af62ec54956a491ab8a3365f73437441865d8f4d8d61dff2d87 ;;
  Darwin-x86_64) asset=darwin-x64; sha=cac6c3370694df6b77b1c0829d39307266f1c774a651e5c4c7918c91dc17864e ;;
  *) echo "Unsupported WorkOS emulator platform: $(uname -sm)" >&2; exit 1 ;;
esac

cache=node_modules/.cache/workos-emulate
mkdir -p "$cache"
bin="$cache/$version-$asset"
tmp=$(mktemp -d "$cache/run.XXXXXX")
cleanup() {
  if [[ -n ${pid:-} ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
verify() { printf '%s  %s\n' "$sha" "$1" | shasum -a 256 -c -; }
if [[ ! -x $bin ]] || ! verify "$bin"; then
  curl -fsSL --retry 3 "https://github.com/workos/emulate/releases/download/v$version/workos-emulate-$asset" -o "$tmp/bin"
  verify "$tmp/bin"
  chmod +x "$tmp/bin"
  mv "$tmp/bin" "$bin"
fi

"$bin" --host 127.0.0.1 --port 0 --interactive-password --json > "$tmp/ready" &
pid=$!
for ((i=0; i<100; i++)); do
  kill -0 "$pid"
  if [[ -s $tmp/ready ]]; then break; fi
  sleep 0.1
done
[[ -s $tmp/ready ]] || { echo "WorkOS emulator did not start in 10s" >&2; exit 1; }
E2E_WORKOS_BASE_URL=$(jq -er '.url' "$tmp/ready")
WORKOS_API_KEY=$(jq -er '.apiKey' "$tmp/ready")
export E2E_WORKOS_BASE_URL WORKOS_API_KEY WORKOS_CLIENT_ID=client_verified_email_e2e
export E2E_WORKOS_EMAIL="verified-email-$(openssl rand -hex 12)@example.test"
E2E_WORKOS_PASSWORD=$(openssl rand -hex 16)
export E2E_WORKOS_PASSWORD
jq -n '{email: env.E2E_WORKOS_EMAIL, password: env.E2E_WORKOS_PASSWORD, email_verified: false}' |
  curl -fsS --max-time 10 -H "Authorization: Bearer $WORKOS_API_KEY" -H 'Content-Type: application/json' \
    -d @- "$E2E_WORKOS_BASE_URL/user_management/users" | jq -e '.email_verified == false' >/dev/null

unset E2E_OPENAI_ACCESS_TOKEN E2E_OPENAI_REFRESH_TOKEN E2E_OPENAI_ACCOUNT_ID
ca_cert=${NODE_EXTRA_CA_CERTS:-$(mkcert -CAROOT)/rootCA.pem}
[[ -r $ca_cert ]] || { echo "Test CA unreadable: $ca_cert. Run make ssl-setup." >&2; exit 1; }
export NODE_EXTRA_CA_CERTS="$(realpath "$ca_cert")"
npx --no-install vitest run tests/verified-email.test.ts
