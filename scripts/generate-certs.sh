#!/usr/bin/env bash
set -euo pipefail
CERT_DIR="$(dirname "$0")/../certs"
mkdir -p "$CERT_DIR"
if [ ! -f "$CERT_DIR/localhost.pem" ]; then
  mkcert -cert-file "$CERT_DIR/localhost.pem" -key-file "$CERT_DIR/localhost-key.pem" localhost 127.0.0.1
  echo "Certificates generated in certs/"
else
  echo "Certificates already exist in certs/, skipping."
fi
