-- psql variables capture_start and capture_end are wall-clock timestamps.
-- The capture interval includes its start and excludes its end.
WITH bounds AS (
    SELECT :'capture_start'::timestamptz AS starts_at,
           :'capture_end'::timestamptz AS ends_at
),
minutes AS (
    SELECT minute_start,
           greatest(minute_start, starts_at) AS covered_start,
           least(minute_start + interval '1 minute', ends_at) AS covered_end
    FROM bounds
    CROSS JOIN LATERAL generate_series(
        date_trunc('minute', starts_at), ends_at, interval '1 minute'
    ) AS series(minute_start)
    WHERE starts_at < ends_at AND minute_start < ends_at
),
loaded AS (
    SELECT date_trunc('minute', a.loaded_at) AS minute_start,
           count(*) AS batches,
           sum(a.row_count) AS received_rows
    FROM raw.load_audit a
    CROSS JOIN bounds b
    WHERE a.loaded_at >= b.starts_at AND a.loaded_at < b.ends_at
    GROUP BY 1
),
polled_status AS (
    SELECT observed_at, run_no, payload ->> 'running' AS running,
           lead(observed_at, 1, 'infinity'::timestamptz)
               OVER (ORDER BY observed_at, status_id) AS next_observed_at,
           (payload ->> 'activeBuses')::integer AS active_buses,
           coalesce(nullif((payload #>> '{reporting,meanSec}')::numeric, 0), 5) AS report_interval_seconds
    FROM raw.sim_status
),
status_windows AS (
    SELECT s.observed_at, s.active_buses, s.report_interval_seconds,
           CASE WHEN s.running = 'false' THEN least(s.next_observed_at, (
               SELECT to_timestamp(min(r.window_start) / 1000.0)
               FROM raw.sim_status r
               WHERE r.run_no > s.run_no
                 AND r.window_start >= extract(epoch FROM s.observed_at) * 1000
           )) ELSE s.next_observed_at END AS next_observed_at
    FROM polled_status s
),
minute_status AS (
    SELECT m.minute_start, sum(overlap.seconds) AS status_seconds,
           sum(overlap.seconds * s.active_buses) AS active_bus_seconds,
           sum(overlap.seconds * s.active_buses / s.report_interval_seconds) AS expected_rows
    FROM minutes m
    JOIN status_windows s
      ON s.observed_at < m.covered_end AND s.next_observed_at > m.covered_start
     AND s.next_observed_at > s.observed_at
    CROSS JOIN LATERAL (
        SELECT extract(epoch FROM least(s.next_observed_at, m.covered_end)
                                 - greatest(s.observed_at, m.covered_start)) AS seconds
    ) overlap
    WHERE s.active_buses IS NOT NULL
    GROUP BY m.minute_start
),
estimated AS (
    SELECT m.*, extract(epoch FROM m.covered_end - m.covered_start) AS covered_seconds,
           coalesce(s.status_seconds, 0) AS status_seconds,
           s.active_bus_seconds, s.expected_rows,
           coalesce(l.batches, 0) AS batches,
           coalesce(l.received_rows, 0) AS received_rows
    FROM minutes m
    LEFT JOIN loaded l USING (minute_start)
    LEFT JOIN minute_status s USING (minute_start)
)
SELECT minute_start, covered_start, covered_end, covered_seconds,
       status_seconds,
       round(active_bus_seconds / nullif(status_seconds, 0), 1) AS avg_active_buses,
       batches, received_rows,
       CASE WHEN status_seconds = covered_seconds
            THEN round(expected_rows, 1) END AS expected_rows,
       CASE WHEN status_seconds = covered_seconds
            THEN round(received_rows - expected_rows, 1) END AS row_difference
FROM estimated
ORDER BY minute_start;
