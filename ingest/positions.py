"""Capture a bounded sample from the local simulator into PostgreSQL."""
import argparse
import json
import os
from time import monotonic

import psycopg
from psycopg.types.json import Jsonb
from websockets.exceptions import ConnectionClosed
from websockets.sync.client import connect


def save_batch(db, records):
    send_times = [r["st"] for r in records if r.get("st") is not None]
    with db.transaction(), db.cursor() as cursor:
        cursor.execute(
            """INSERT INTO raw.load_audit (row_count, first_st, last_st)
               VALUES (%s, %s, %s) RETURNING batch_id""",
            (len(records), min(send_times, default=None), max(send_times, default=None)),
        )
        batch_id = cursor.fetchone()[0]
        with cursor.copy(
            """COPY raw.position (batch_id, b_id, st, dt, lt, ln, sp, ang, payload)
               FROM STDIN"""
        ) as stream:
            for record in records:
                fields = [record.get(key) for key in ("bId", "st", "dt", "lt", "ln", "sp", "ang")]
                stream.write_row((batch_id, *fields, Jsonb(record)))
    print(f"Batch {batch_id}: saved {len(records)} positions", flush=True)


def capture(db, socket, seconds):
    records = []
    end = monotonic() + seconds
    flush_at = min(monotonic() + 1, end)
    while monotonic() < end:
        try:
            frame = json.loads(socket.recv(timeout=max(0, flush_at - monotonic())))
            records.extend(frame["positions"].values())
        except TimeoutError:
            pass
        except (KeyboardInterrupt, ConnectionClosed):
            if records:
                save_batch(db, records)
            raise
        if monotonic() >= flush_at:
            if records:
                save_batch(db, records)
                records.clear()
            flush_at = min(monotonic() + 1, end)
    if records:
        save_batch(db, records)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=int, default=10)
    args = parser.parse_args()
    if args.seconds <= 0:
        parser.error("--seconds must be positive")
    dsn = os.getenv("DATABASE_URL", "postgresql://student:student@127.0.0.1:5433/transit")
    with psycopg.connect(dsn) as db, connect("ws://127.0.0.1:8080/ws/positions") as socket:
        capture(db, socket, args.seconds)
