#!/bin/sh
# Build and install Parvaz, then start the setup web page.
# Run from the project folder: sudo ./install.sh
set -eu

BIN_DIR="${PARVAZ_BIN_DIR:-/usr/local/bin}"
DATA_DIR="${PARVAZ_DATA_DIR:-/etc/parvaz}"
SETUP_LISTEN="${PARVAZ_SETUP_LISTEN:-0.0.0.0:8088}"
BIN="$BIN_DIR/parvaz"

need_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "Run this script with sudo: sudo ./install.sh" >&2
    exit 1
  fi
}

if [ ! -d "$BIN_DIR" ]; then
  mkdir -p "$BIN_DIR" 2>/dev/null || need_root
fi
if [ ! -w "$BIN_DIR" ]; then
  need_root
fi
if [ ! -d "$DATA_DIR" ]; then
  mkdir -p "$DATA_DIR" 2>/dev/null || need_root
fi
if [ ! -w "$DATA_DIR" ]; then
  need_root
fi
chmod 700 "$DATA_DIR"

TMP_BIN="$(mktemp)"
cleanup() { rm -f "$TMP_BIN"; }
trap cleanup EXIT

if command -v go >/dev/null 2>&1 && [ -f go.mod ]; then
  echo "Building Parvaz..."
  go build -o "$TMP_BIN" ./cmd/parvaz
elif [ -f ./parvaz ]; then
  cp ./parvaz "$TMP_BIN"
  chmod +x "$TMP_BIN"
else
  echo "No Go compiler and no prebuilt ./parvaz binary found." >&2
  echo "Install Go, or copy a parvaz binary for this server into this folder." >&2
  exit 1
fi

install -m 755 "$TMP_BIN" "$BIN"

# Stop an older setup page, if one is running.
if [ -f "$DATA_DIR/setup.pid" ]; then
  OLD_PID="$(cat "$DATA_DIR/setup.pid" 2>/dev/null || true)"
  if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
    kill "$OLD_PID" 2>/dev/null || true
    sleep 0.5
  fi
fi

LOG="$DATA_DIR/setup.log"
: > "$LOG"
nohup "$BIN" setup -dir "$DATA_DIR" -listen "$SETUP_LISTEN" >"$LOG" 2>&1 &
PID=$!
echo "$PID" > "$DATA_DIR/setup.pid"

# Wait for the setup page URL.
i=0
while [ "$i" -lt 50 ]; do
  if grep -q "Parvaz setup UI:" "$LOG" 2>/dev/null; then
    break
  fi
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "The setup page failed to start:" >&2
    cat "$LOG" >&2
    exit 1
  fi
  sleep 0.1
  i=$((i + 1))
done

echo
echo "Parvaz is installed at $BIN"
if grep -q "Parvaz setup UI:" "$LOG" 2>/dev/null; then
  sed 's/^Parvaz setup UI: /Open this URL in your browser: /' "$LOG"
else
  echo "The setup page did not print a URL. Check $LOG" >&2
  exit 1
fi
echo
echo "Use the page to set ports, users, and the certificate, then click Start server."
echo "Setup page log: $LOG"
