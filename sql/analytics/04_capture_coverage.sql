-- psql variables capture_start and capture_end delimit the wall-clock capture.
WITH bounds AS (
    SELECT :'capture_start'::timestamptz AS starts_at,
           :'capture_end'::timestamptz AS ends_at
),
snapshots AS MATERIALIZED (
    SELECT s.*
    FROM raw.sim_status s CROSS JOIN bounds b
    WHERE s.observed_at >= b.starts_at AND s.observed_at < b.ends_at
),
runs AS (
    SELECT run_no, window_start, min(observed_at) AS first_run_status_at,
           count(*) AS status_snapshots
    FROM snapshots
    WHERE window_start IS NOT NULL AND run_no > 0
    GROUP BY run_no, window_start
),
received AS (
    SELECT p.run_no, count(*) AS captured_rows, min(p.st) AS first_send_ms,
           max(p.st) AS last_send_ms
    FROM raw.position p CROSS JOIN bounds b
    WHERE p.ingested_at >= b.starts_at AND p.ingested_at < b.ends_at
    GROUP BY p.run_no
),
capture_totals AS (
    SELECT coalesce(sum(captured_rows), 0) AS capture_window_rows,
           coalesce(sum(captured_rows) FILTER (WHERE run_no IS NULL), 0) AS unassigned_capture_rows
    FROM received
)
SELECT r.run_no, to_timestamp(r.window_start / 1000.0) AS run_started_at,
       early.observed_at AS pre_start_status_at,
       r.first_run_status_at, r.status_snapshots,
       coalesce(p.captured_rows, 0) AS captured_rows,
       totals.capture_window_rows, totals.unassigned_capture_rows,
       to_timestamp(p.first_send_ms / 1000.0) AS first_send_at,
       to_timestamp(p.last_send_ms / 1000.0) AS last_send_at,
       round((p.first_send_ms::numeric - r.window_start) / 1000, 3) AS first_send_delay_seconds,
       terminal.observed_at AS finished_status_at, terminal.pending_late,
       terminal.reports_sent AS simulator_reports_sent,
       coalesce(terminal.pending_late = 0, false) AS observed_finished_and_drained
FROM runs r
CROSS JOIN capture_totals totals
LEFT JOIN received p USING (run_no)
LEFT JOIN LATERAL (
    SELECT max(s.observed_at) AS observed_at
    FROM snapshots s
    WHERE s.run_no < r.run_no AND s.payload ->> 'running' = 'false'
      AND s.observed_at < to_timestamp(r.window_start / 1000.0)
) early ON true
LEFT JOIN LATERAL (
    SELECT s.observed_at, (s.payload #>> '{faults,pending}')::integer AS pending_late,
           (s.payload ->> 'reportsSent')::bigint AS reports_sent
    FROM snapshots s
    WHERE s.run_no = r.run_no AND s.window_start = r.window_start
      AND s.payload ->> 'finished' = 'true' AND s.payload ->> 'running' = 'false'
      AND s.payload ->> 'manuallyStopped' IS DISTINCT FROM 'true'
    ORDER BY s.observed_at DESC, s.status_id DESC
    LIMIT 1
) terminal ON true
ORDER BY r.window_start, r.run_no;
