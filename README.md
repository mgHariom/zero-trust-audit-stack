# Hardened Zero-Trust 3-Tier Web Architecture

A security-hardened, 3-tier web stack (**Nginx → FastAPI → PostgreSQL**) built with Docker Compose to demonstrate defense-in-depth, Zero-Trust networking, and container runtime hardening.

## Architecture Overview

```mermaid
flowchart LR
    Client["Client"]

    subgraph frontend ["frontend (bridge)"]
        Nginx["Nginx<br/>(:80/:443)"]
        FastAPI["FastAPI<br/>(:8000)"]
    end

    subgraph backend ["backend (internal: true)"]
        DB[("PostgreSQL<br/>(:5432)")]
    end

    Client -->|"HTTPS (Edge TLS)"| Nginx
    Nginx -->|"mTLS (CERT_REQ=2)"| FastAPI
    FastAPI -->|"app_user (R/I only)"| DB
```

- **`frontend` network:** Connects `nginx` and `api` only.
- **`backend` network (`internal: true`):** Isolates `db` completely from external access and from `nginx`.

## Security Controls Implemented

| Layer | Control | Implementation |
|---|---|---|
| **Network** | Micro-segmentation | Split `frontend` and `backend` (`internal: true`) Docker networks |
| **Identity** | 2-Tier Private PKI & mTLS | Root CA → Intermediate CA → Leaf certs; Nginx presents client cert; Uvicorn enforces `--ssl-cert-reqs 2` |
| **Secrets** | Docker Secrets | Credentials mounted in memory via `/run/secrets/`; zero plaintext passwords in Compose or `docker inspect` |
| **Database** | Least-Privilege RBAC | `app_user` restricted to `SELECT` and `INSERT` on `audit_events` (append-only; no `DROP`/`DELETE`/`UPDATE`) |
| **Edge Proxy** | Hardened Nginx | HTTP → HTTPS redirect, `server_tokens off`, `client_max_body_size 16k`, 10r/s rate limiting (`burst=20`, HTTP 429), HSTS, CSP, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy` |
| **Runtime** | Kernel & Container Hardening | Multi-stage **Distroless** Python 3.11 (`nonroot`, UID 65532), `cap_drop: [ALL]`, `no-new-privileges:true`, `read_only: true` root filesystems with minimal `tmpfs` mounts |

## Repository Structure

```text
secure-3tier-arch/
├── api/
│   ├── Dockerfile          # Multi-stage build (python:3.11-slim-bookworm -> distroless nonroot)
│   ├── main.py             # FastAPI app reading credentials from /run/secrets/
│   └── requirements.txt    # Uses psycopg[binary] for Distroless compatibility
├── db/
│   ├── 01-init.sql         # audit_events schema
│   └── 02-init-roles.sh    # Creates least-privilege app_user from Docker secret
├── nginx/
│   └── nginx.conf          # Edge TLS, mTLS upstream, rate limiting, security headers
├── scripts/
│   └── generate_certs.sh   # Generates Root CA, Intermediate CA, and leaf certs
├── certs/                  # Git-ignored private PKI artifacts
├── secrets/                # Git-ignored secret files
├── docker-compose.yml      # Segmented, hardened service definitions
└── .gitignore
```

## Quick Start

### 1. Generate the Private PKI

```bash
chmod +x scripts/generate_certs.sh
./scripts/generate_certs.sh
```

### 2. Generate URL-Safe Docker Secrets

```bash
mkdir -p secrets
openssl rand -hex 24 > secrets/postgres_password.txt
openssl rand -hex 24 > secrets/app_db_password.txt
chmod 644 secrets/*.txt
```

### 3. Deploy the Stack

```bash
docker compose up -d --build
```

## Verification & Negative Tests

Run these checks to confirm every security boundary is enforced.

### Edge TLS & Security Headers

```bash
# HTTP redirects to HTTPS (expect 301)
curl -i http://localhost/health

# HTTPS with Private Root CA succeeds (expect 200 OK + hardened headers)
curl -i --cacert ./certs/root/ca.crt https://localhost/health
```

### mTLS & Network Isolation

```bash
# Rogue container on 'frontend' without a client cert is rejected
docker run --rm --network secure-3tier-arch_frontend curlimages/curl:latest \
  -k https://api:8000/health

# Nginx cannot reach PostgreSQL directly
docker exec audit_nginx sh -c "nc -zv -w 2 db 5432"
```

### Least-Privilege Database & Rate Limiting

```bash
# Append-only INSERT works under app_user (expect 201 Created)
curl -i --cacert ./certs/root/ca.crt -X POST https://localhost/events \
  -H "Content-Type: application/json" \
  -d '{"source": "waf", "severity": "MEDIUM", "message": "Rate limit rule triggered"}'

# DROP TABLE fails under app_user (expect permission denied)
docker exec audit_db psql -U app_user -d auditdb -c "DROP TABLE audit_events;"

# Concurrent burst triggers HTTP 429
for i in $(seq 1 30); do
  curl -s -o /dev/null -w "%{http_code} " --cacert ./certs/root/ca.crt https://localhost/health &
done; wait; echo ""
```

### Container Runtime Hardening

```bash
# Distroless API has no shell (expect executable file not found)
docker exec audit_api sh

# Immutable root filesystem (expect Read-only file system)
docker exec audit_nginx sh -c "touch /etc/nginx/hacked"

# Inspect dropped capabilities, non-root user, and security_opt
docker inspect audit_api --format \
  'User={{.Config.User}} ReadOnly={{.HostConfig.ReadonlyRootfs}} CapDrop={{.HostConfig.CapDrop}} SecOpt={{.HostConfig.SecurityOpt}}'
```

## Development Notes

- **Secret Permissions in Local Compose:** `chmod 644 secrets/*.txt` allows non-root containers to read bind-mounted secrets on local Docker Compose. In production (Docker Swarm / Kubernetes), mount secrets via orchestrator-managed `tmpfs` owned by the container UID with `0400` permissions.
- **Distroless + psycopg:** The builder stage uses `python:3.11-slim-bookworm` to match the Python 3.11 runtime inside `gcr.io/distroless/python3-debian12:nonroot`, paired with `psycopg[binary]` so `libpq` is bundled without modifying the base image.
- **PostgreSQL Capabilities:** `DAC_OVERRIDE` is included alongside `CHOWN`, `FOWNER`, `SETGID`, and `SETUID` so the official Alpine entrypoint can initialize `/var/lib/postgresql/data`.

## Progression History

1. **Stage 1 — Foundation:** Basic 3-tier connectivity (`nginx → api → db`).
2. **Stage 2 — Network & Identity:** 2-tier private PKI, network segmentation, and internal mTLS.
3. **Stage 3 — AppSec & Data Layer:** Docker Secrets, least-privilege `app_user` RBAC, Nginx security headers, and rate limiting.
4. **Stage 4 — Kernel & Runtime Hardening:** Distroless Python 3.11 API, `cap_drop: [ALL]`, `no-new-privileges`, and `read_only: true` filesystems.
