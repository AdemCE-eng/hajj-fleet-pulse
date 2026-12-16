"""Capture simulator GPS readings into PostgreSQL."""
import argparse
import json
import logging
import os
from contextlib import ExitStack
from time import monotonic, sleep
from urllib.error import URLError
from urllib.parse import urlsplit, urlunsplit
from urllib.request import Request, urlopen

import psycopg
from psycopg.types.json import Jsonb
from websockets.exceptions import ConnectionClosed, InvalidHandshake
from websockets.sync.client import connect


def poll_status(db, status_url, headers):
    with urlopen(Request(status_url, headers=headers), timeout=3) as response:
        status = json.load(response)
    start = status["windowStart"]
    with db.transaction(), db.cursor() as cursor:
        cursor.execute("SELECT EXISTS (SELECT 1 FROM raw.sim_status WHERE window_start = %s)", (start,))
        known = cursor.fetchone()[0]
        cursor.execute(
            """INSERT INTO raw.sim_status (run_no, window_start, speed_factor, payload)
               VALUES (%s, %s, %s, %s)""",
            (status["runs"], start, status["speedFactor"], Jsonb(status)),
        )
        if start is not None and not known:
            # Fix earlier batches captured before this run was first observed.
            cursor.execute(
                """UPDATE raw.position SET run_no = %s
                   WHERE dt >= %s AND run_no IS DISTINCT FROM %s
                     AND NOT EXISTS (SELECT 1 FROM raw.sim_status s
                                     WHERE s.window_start > %s AND s.window_start <= dt)""",
                (status["runs"], start, status["runs"], start),
            )
    return status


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
        cursor.execute(
            """UPDATE raw.position AS p
               SET run_no = (SELECT r.run_no FROM raw.run_at(p.dt) AS r)
               WHERE p.batch_id = %s""",
            (batch_id,),
        )
    print(f"Batch {batch_id}: saved {len(records)} positions", flush=True)


def capture(db, seconds, ws_url, status_url, headers):
    records = []
    end = float("inf") if seconds is None else monotonic() + seconds
    next_poll = retry_at = monotonic()
    flush_at = min(next_poll + 1, end)
    retry_delay = 1
    socket = None
    last_finished_run = None
    with ExitStack() as connection:
        while monotonic() < end:
            if monotonic() >= next_poll:
                try:
                    status = poll_status(db, status_url, headers)
                    if status.get("finished") and status["runs"] != last_finished_run:
                        logging.info("Simulator run %s finished. Listening for late readings.",
                                     status["runs"])
                        last_finished_run = status["runs"]
                    next_poll = monotonic() + 60
                except (URLError, TimeoutError) as error:
                    logging.warning("Status unavailable: %s. Retrying in 5 seconds.", error)
                    next_poll = monotonic() + 5

            if monotonic() >= flush_at and records:
                save_batch(db, records)
                records.clear()
                flush_at = min(monotonic() + 1, end)

            if socket is None:
                now = monotonic()
                if now >= end:
                    break
                if now < retry_at:
                    sleep(max(0, min(retry_at, next_poll, end) - now))
                    continue
                try:
                    socket = connection.enter_context(
                        connect(ws_url, additional_headers=headers,
                                open_timeout=min(5, end - now), close_timeout=1)
                    )
                except (OSError, TimeoutError, InvalidHandshake) as error:
                    logging.warning("WebSocket connection failed (%s). Retrying in %s seconds.",
                                    type(error).__name__, retry_delay)
                    retry_at = monotonic() + retry_delay
                    retry_delay = min(retry_delay * 2, 30)
                    continue
                logging.info("WebSocket connected")

            wake_at = min(flush_at if records else end, next_poll, end)
            try:
                frame = json.loads(socket.recv(timeout=max(0, wake_at - monotonic())))
            except TimeoutError:
                continue
            except KeyboardInterrupt:
                logging.info("Capture interrupted")
                break
            except ConnectionClosed as error:
                logging.warning("WebSocket disconnected (%s). Retrying in %s seconds.",
                                error, retry_delay)
                connection.close()
                socket = None
                if records:
                    save_batch(db, records)
                    records.clear()
                retry_at = monotonic() + retry_delay
                retry_delay = min(retry_delay * 2, 30)
                continue

            retry_delay = 1
            positions = frame["positions"]
            if positions and not records:
                flush_at = min(monotonic() + 1, end)
            records.extend(positions.values())
    if records:
        save_batch(db, records)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    duration = parser.add_mutually_exclusive_group()
    duration.add_argument("--seconds", type=int, default=10)
    duration.add_argument("--continuous", action="store_true")
    parser.add_argument("--sim-url", default="http://127.0.0.1:8080")
    args = parser.parse_args()
    if args.seconds <= 0:
        parser.error("--seconds must be positive")
    origin = urlsplit(args.sim_url.rstrip("/"))
    if (origin.scheme not in ("http", "https") or not origin.hostname
            or origin.username or origin.query or origin.fragment):
        parser.error("--sim-url must be an HTTP(S) base URL without credentials, query or fragment")
    ws_scheme = "wss" if origin.scheme == "https" else "ws"
    ws_url = urlunsplit((ws_scheme, origin.netloc, origin.path + "/ws/positions", "", ""))
    status_url = urlunsplit((origin.scheme, origin.netloc, origin.path + "/status", "", ""))
    token = os.getenv("SIM_API_TOKEN")
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    dsn = os.getenv("DATABASE_URL", "postgresql://student:student@127.0.0.1:5433/transit")
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    try:
        with psycopg.connect(dsn) as db:
            capture(db, None if args.continuous else args.seconds, ws_url, status_url, headers)
    except KeyboardInterrupt:
        logging.info("Capture interrupted")
