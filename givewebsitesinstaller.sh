#!/usr/bin/env bash
set -euo pipefail

# Simple installer for Debian/Ubuntu
# Installs: masscan, nmap, jq, golang, and httpx

say() { printf '[*] %s\n' "$*"; }

say "Updating apt and installing core packages..."
sudo apt-get update -y
sudo apt-get install -y nmap jq git build-essential ca-certificates curl golang-go

say "Installing masscan..."
if apt-cache show masscan >/dev/null 2>&1; then
  sudo apt-get install -y masscan
else
  tmp="$(mktemp -d)"
  git clone --depth=1 https://github.com/robertdavidgraham/masscan "$tmp/masscan"
  (cd "$tmp/masscan" && make && sudo install -m 0755 bin/masscan /usr/local/bin/masscan)
  rm -rf "$tmp"
fi

# Ensure Go path and install httpx
GOPATH="${GOPATH:-$(go env GOPATH 2>/dev/null || echo "$HOME/go")}"
mkdir -p "$GOPATH/bin"
export PATH="$GOPATH/bin:$PATH"

say "Installing httpx..."
GO111MODULE=on go install -v github.com/projectdiscovery/httpx/cmd/httpx@latest

say "Verifying installs..."
for c in masscan nmap jq go httpx; do
  if command -v "$c" >/dev/null 2>&1; then
    printf '    OK: %s -> %s\n' "$c" "$(command -v "$c")"
  else
    printf '    MISSING: %s\n' "$c"
  fi
done

say "Done. If needed, add to your shell RC:"
echo "    export PATH=\"\$PATH:$GOPATH/bin\""
