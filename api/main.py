import os
from datetime import datetime
from typing import Literal

import psycopg
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

app = FastAPI(title="Audit Log Ingestion Service")

def read_secret(path: str) -> str:
    with open(path, "r", encoding="utf-8") as f:
        return f.read().strip()


DB_USER = os.getenv("DB_USER", "app_user")
DB_PASS = read_secret(os.getenv("DB_PASSWORD_FILE", "/run/secrets/app_db_password"))
DB_HOST = os.getenv("DB_HOST", "db")
DB_NAME = os.getenv("POSTGRES_DB", "auditdb")

DB_URL = f"postgresql://{DB_USER}:{DB_PASS}@{DB_HOST}:5432/{DB_NAME}"

class EventIn(BaseModel):
	source: str = Field(..., min_length=1, max_length=100)
	severity: Literal["LOW", "MEDIUM", "HIGH", "CRITICAL"]
	message: str = Field(..., min_length=1, max_length=2000)

class EventOut(EventIn):
	id: int
	created_at: datetime

@app.get("/health")
def health():
	return {"status" : "ok"}

@app.post("/events", response_model=EventOut, status_code=201)
def create_event(event: EventIn):
	try:
		with psycopg.connect(DB_URL) as conn:
			with conn.cursor() as cur:
				cur.execute(
					"""
					INSERT INTO audit_events (source, severity, message)
					VALUES (%s, %s, %s)
					RETURNING id, source, severity, message, created_at
					""",
					(event.source, event.severity, event.message),
				)
				row = cur.fetchone()
		return EventOut(
			id=row[0],
			source=row[1],
			severity=row[2],
			message=row[3],
			created_at=row[4],
		)
	except Exception as exc:
		raise HTTPException(status_code=500, detail=str(exc))

@app.get("/events", response_model=list[EventOut])
def list_events(limit: int = 20):
        try:
                with psycopg.connect(DB_URL) as conn:
                        with conn.cursor() as cur:
                                cur.execute(
                                        """
                                        SELECT id, source, severity, message, created_at
					FROM audit_events
					ORDER BY created_at DESC
					LIMIT %s
                                        """,
                                        (limit,),
                                )
                                rows = cur.fetchall()
                return [
			EventOut (
                        	id=row[0],
                        	source=row[1],
	                        severity=row[2],
        	                message=row[3],
                	        created_at=row[4],
                	)
			for row in rows
		]
        except Exception as exc:
                raise HTTPException(status_code=500, detail=str(exc))
