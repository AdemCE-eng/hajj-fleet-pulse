"""Load bus-to-plan assignments from the simulator."""
import argparse
import json
import os
from urllib.parse import urlencode
from urllib.request import Request, urlopen

import psycopg


def fetch_assignments(base_url, page_size, token):
    assignments = {}
    offset = 0
    expected_total = None
    pages = 0
    headers = {"Authorization": f"Bearer {token}"} if token else {}

    while expected_total is None or offset < expected_total:
        query = urlencode({"limit": page_size, "offset": offset})
        request = Request(f"{base_url.rstrip('/')}/buses?{query}", headers=headers)
        with urlopen(request, timeout=15) as response:
            page = json.load(response)
        if expected_total is None:
            expected_total = page["total"]

        items = page["items"]
        if (page["total"] != expected_total or page["offset"] != offset
                or len(items) != min(page_size, expected_total - offset)):
            raise ValueError(f"Inconsistent bus page at offset {offset}")

        for item in items:
            bus_id = item["bId"]
            if bus_id in assignments:
                raise ValueError(f"Duplicate bus ID in simulator listing: {bus_id}")
            assignments[bus_id] = (bus_id, item["planId"], item["synthetic"])

        pages += 1
        offset += len(items)

    return list(assignments.values()), pages


def save_assignments(db, assignments):
    with db.transaction(), db.cursor() as cursor:
        cursor.executemany(
            """INSERT INTO ref.bus_plan (b_id, plan_id, synthetic)
               VALUES (%s, %s, %s)
               ON CONFLICT (b_id) DO UPDATE
               SET plan_id = EXCLUDED.plan_id, synthetic = EXCLUDED.synthetic""",
            assignments,
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sim-url", default="http://127.0.0.1:8080")
    parser.add_argument("--page-size", type=int, default=5000)
    args = parser.parse_args()
    if not 1 <= args.page_size <= 5000:
        parser.error("--page-size must be between 1 and 5000")

    assignments, pages = fetch_assignments(args.sim_url, args.page_size, os.getenv("SIM_API_TOKEN"))
    dsn = os.getenv("DATABASE_URL", "postgresql://student:student@127.0.0.1:5433/transit")
    with psycopg.connect(dsn) as db:
        save_assignments(db, assignments)
    print(f"Loaded {len(assignments)} bus assignments from {pages} page(s).")
