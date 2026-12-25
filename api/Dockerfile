# --- Stage 1: Builder ---
FROM python:3.11-slim-bookworm AS builder

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --target=/app/deps -r requirements.txt

# --- Stage 2: Distroless Runtime (no shell, non-root UID 65532) ---
FROM gcr.io/distroless/python3-debian12:nonroot

WORKDIR /app
ENV PYTHONPATH=/app/deps \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

COPY --from=builder /app/deps /app/deps
COPY main.py .

EXPOSE 8000
CMD [ \
  "-m", "uvicorn", "main:app", \
  "--host", "0.0.0.0", \
  "--port", "8000", \
  "--ssl-keyfile", "/certs/api/api.key", \
  "--ssl-certfile", "/certs/api/fullchain.crt", \
  "--ssl-ca-certs", "/certs/ca-chain.crt", \
  "--ssl-cert-reqs", "2" \
]
