#!/usr/bin/env bash
set -euo pipefail

# Interactive Masscan -> httpx -> (optional) nmap pipeline
# Usage:
#   ./scan_iprange.sh                 # will prompt for values
#   ./scan_iprange.sh 1.2.3.0/24 80,443 1000 /path/to/outdir

ARG_TARGET="${1:-}"
ARG_PORTS="${2:-}"
ARG_RATE="${3:-}"
ARG_OUTDIR="${4:-}"

prompt() {
  local var="$1" def="$2" msg="$3"
  read -r -p "$msg [$def]: " input
  printf '%s' "${var:-${input:-$def}}"
}

TARGET="$(prompt "$ARG_TARGET" "127.0.0.1" "Target IP or CIDR")"
PORTS="$(prompt "$ARG_PORTS" "80,443" "Ports (comma-separated)")"
RATE="$(prompt "$ARG_RATE" "1000" "Masscan rate (packets/sec)")"
OUTDIR="$(prompt "$ARG_OUTDIR" "scan-output" "Output directory")"

OUTDIR="$(realpath -m "$OUTDIR")"
mkdir -p "$OUTDIR"

MS_OUT="$OUTDIR/masscan.out"
IPPORTS="$OUTDIR/ipports.txt"
HTTP_OK="$OUTDIR/http_200.txt"
NMAP_DIR="$OUTDIR/nmap-details.per-host"

DESKTOP_OUT_DIR="$HOME/Desktop"
mkdir -p "$DESKTOP_OUT_DIR"

echo "[*] Target: $TARGET  Ports: $PORTS  Rate: $RATE  Output: $OUTDIR"
echo

# dependency check
for cmd in masscan httpx; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[!] '$cmd' not found in PATH. Install it and re-run."
    exit 1
  fi
done

# run masscan (use sudo if not root)
echo "[*] Running masscan (may require sudo)..."
if (( EUID == 0 )); then
  masscan "$TARGET" -p"$PORTS" --rate "$RATE" -oL "$MS_OUT"
else
  sudo masscan "$TARGET" -p"$PORTS" --rate "$RATE" -oL "$MS_OUT"
fi

# parse masscan -> ip:port
awk '
/([0-9]{1,3}\.){3}[0-9]{1,3}/ && /tcp/ {
  ip=""; port="";
  for(i=1;i<=NF;i++){
    if($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) ip=$i;
    if($i ~ /^[0-9]+\/tcp$/){ split($i,a,"/"); port=a[1] }
    else if($i ~ /^[0-9]+$/ && $(i+1) ~ /tcp/) port=$i
  }
  if(ip && port) print ip ":" port
}
' "$MS_OUT" | sort -u > "$IPPORTS" || true

if [[ ! -s "$IPPORTS" ]]; then
  echo "[!] No open ports found or parsing produced no results. ($IPPORTS)"
  exit 0
fi

echo "[*] Discovered IP:PORT (first 20):"
head -n 20 "$IPPORTS" || true
echo

echo "[*] Probing HTTP(s) with httpx (live streaming HTTP 200s)..."
# Use tee to stream and save simultaneously
httpx -list "$IPPORTS" -mc 200 -threads 50 -timeout 5 -retries 1 -silent | tee "$HTTP_OK" || true

if [[ -s "$HTTP_OK" ]]; then
  TS="$(date +'%Y%m%d-%H%M%S')"
  cp "$HTTP_OK" "$DESKTOP_OUT_DIR/http_200_${TS}.txt"
  echo
  echo "[*] HTTP 200 results saved:"
  echo "    - $HTTP_OK"
  echo "    - $DESKTOP_OUT_DIR/http_200_${TS}.txt"
  echo

  if command -v nmap >/dev/null 2>&1; then
    echo "[*] Running nmap -sV per host (this may be slow)..."
    mkdir -p "$NMAP_DIR"
    while IFS=: read -r ip port; do
      out="$NMAP_DIR/nmap.${ip}.${port}.nmap"
      echo "[*] nmap -sV -p $port $ip -> $out"
      nmap -sV -p "$port" "$ip" -oN "$out" || true
    done < "$HTTP_OK"
    echo "[*] Nmap per-host output: $NMAP_DIR"
  else
    echo "[*] nmap not installed; skipping nmap step."
  fi
else
  echo "[*] No HTTP 200 responses found (file: $HTTP_OK is empty)."
fi

echo "[*] Done."
