#!/usr/bin/env bash
set -euo pipefail

CERT_DIR="$(cd "$(dirname "$0")/.." && pwd)/certs"
rm -rf "$CERT_DIR"
mkdir -p "$CERT_DIR"/{root,intermediate,nginx,api,client}

echo "[1/5] Generating Root CA..."
openssl genrsa -out "$CERT_DIR/root/ca.key" 4096
openssl req -x509 -new -nodes -key "$CERT_DIR/root/ca.key" -sha256 -days 3650 \
  -subj "/C=IN/ST=Karnataka/L=Bengaluru/O=ZeroTrustLab/CN=Lab Root CA" \
  -out "$CERT_DIR/root/ca.crt"

echo "[2/5] Generating Intermediate CA..."
openssl genrsa -out "$CERT_DIR/intermediate/intermediate.key" 4096
openssl req -new -key "$CERT_DIR/intermediate/intermediate.key" \
  -subj "/C=IN/ST=Karnataka/L=Bengaluru/O=ZeroTrustLab/CN=Lab Intermediate CA" \
  -out "$CERT_DIR/intermediate/intermediate.csr"

cat > "$CERT_DIR/intermediate/ext.cnf" <<EXT
basicConstraints = critical, CA:true, pathlen:0
keyUsage = critical, digitalSignature, cRLSign, keyCertSign
EXT

openssl x509 -req -in "$CERT_DIR/intermediate/intermediate.csr" \
  -CA "$CERT_DIR/root/ca.crt" -CAkey "$CERT_DIR/root/ca.key" -CAcreateserial \
  -out "$CERT_DIR/intermediate/intermediate.crt" -days 1825 -sha256 \
  -extfile "$CERT_DIR/intermediate/ext.cnf"

# Full trust chain (Intermediate + Root)
cat "$CERT_DIR/intermediate/intermediate.crt" "$CERT_DIR/root/ca.crt" > "$CERT_DIR/ca-chain.crt"

echo "[3/5] Generating Nginx Server Certificate (Edge TLS)..."
openssl genrsa -out "$CERT_DIR/nginx/nginx.key" 2048
openssl req -new -key "$CERT_DIR/nginx/nginx.key" \
  -subj "/CN=localhost" -out "$CERT_DIR/nginx/nginx.csr"

cat > "$CERT_DIR/nginx/ext.cnf" <<EXT
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost, IP:127.0.0.1
EXT

openssl x509 -req -in "$CERT_DIR/nginx/nginx.csr" \
  -CA "$CERT_DIR/intermediate/intermediate.crt" -CAkey "$CERT_DIR/intermediate/intermediate.key" -CAcreateserial \
  -out "$CERT_DIR/nginx/nginx.crt" -days 365 -sha256 \
  -extfile "$CERT_DIR/nginx/ext.cnf"

# Fullchain served by Nginx
cat "$CERT_DIR/nginx/nginx.crt" "$CERT_DIR/intermediate/intermediate.crt" > "$CERT_DIR/nginx/fullchain.crt"

echo "[4/5] Generating FastAPI Server Certificate (Internal TLS)..."
openssl genrsa -out "$CERT_DIR/api/api.key" 2048
openssl req -new -key "$CERT_DIR/api/api.key" \
  -subj "/CN=api" -out "$CERT_DIR/api/api.csr"

cat > "$CERT_DIR/api/ext.cnf" <<EXT
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:api
EXT

openssl x509 -req -in "$CERT_DIR/api/api.csr" \
  -CA "$CERT_DIR/intermediate/intermediate.crt" -CAkey "$CERT_DIR/intermediate/intermediate.key" -CAcreateserial \
  -out "$CERT_DIR/api/api.crt" -days 365 -sha256 \
  -extfile "$CERT_DIR/api/ext.cnf"

cat "$CERT_DIR/api/api.crt" "$CERT_DIR/intermediate/intermediate.crt" > "$CERT_DIR/api/fullchain.crt"

echo "[5/5] Generating Nginx Client Certificate (mTLS)..."
openssl genrsa -out "$CERT_DIR/client/nginx-client.key" 2048
openssl req -new -key "$CERT_DIR/client/nginx-client.key" \
  -subj "/CN=nginx-proxy" -out "$CERT_DIR/client/nginx-client.csr"

cat > "$CERT_DIR/client/ext.cnf" <<EXT
basicConstraints = CA:FALSE
keyUsage = digitalSignature
extendedKeyUsage = clientAuth
EXT

openssl x509 -req -in "$CERT_DIR/client/nginx-client.csr" \
  -CA "$CERT_DIR/intermediate/intermediate.crt" -CAkey "$CERT_DIR/intermediate/intermediate.key" -CAcreateserial \
  -out "$CERT_DIR/client/nginx-client.crt" -days 365 -sha256 \
  -extfile "$CERT_DIR/client/ext.cnf"

# Ensure readable by container processes for Stage 2
chmod -R a+rX "$CERT_DIR"
echo "Done. Certificates written to $CERT_DIR"
