BEGIN;

-- Build both outputs from the same snapshot and publish them together.
TRUNCATE silver.position, dq.rejected_position;

CREATE TEMP TABLE screened_positions ON COMMIT DROP AS
SELECT p.position_id, p.b_id, p.st, p.dt, p.lt, p.ln, p.sp, p.ang,
       c.run_no, c.sim_ts, p.payload,
       CASE
           WHEN p.b_id IS NULL OR p.st IS NULL OR p.dt IS NULL OR p.lt IS NULL
             OR p.ln IS NULL OR p.sp IS NULL OR p.ang IS NULL THEN 'missing_field'
           WHEN p.lt NOT BETWEEN -90 AND 90 OR p.ln NOT BETWEEN -180 AND 180
             THEN 'coordinate_out_of_range'
           WHEN p.lt = 0 AND p.ln = 0 THEN 'zero_position'
           WHEN p.sp < 0 OR p.sp >= 'Infinity'::real THEN 'invalid_speed'
           WHEN p.ang NOT BETWEEN 0 AND 359 THEN 'invalid_heading'
           WHEN a.b_id IS NULL THEN 'unknown_bus'
       END AS reason
FROM raw.position p
LEFT JOIN raw.position_clock c USING (position_id)
LEFT JOIN ref.bus_plan_assignment a ON a.b_id = p.b_id;

CREATE TEMP TABLE ranked_positions ON COMMIT DROP AS
SELECT p.*,
       row_number() OVER (PARTITION BY b_id, dt ORDER BY position_id) AS device_rank,
       row_number() OVER (PARTITION BY b_id, dt, payload ORDER BY position_id) AS payload_rank
FROM screened_positions p
WHERE reason IS NULL;

CREATE TEMP TABLE evaluated_positions ON COMMIT DROP AS
WITH candidates AS MATERIALIZED (
    SELECT p.position_id, p.b_id, p.run_no, p.st, p.dt, p.sim_ts, p.sp, p.ang,
           server_run.run_no AS server_run_no,
           p.st - p.dt AS delay_ms,
           ST_SetSRID(ST_MakePoint(p.ln, p.lt), 4326) AS geom
    FROM ranked_positions p
    LEFT JOIN LATERAL raw.run_at(p.st) AS server_run ON true
    WHERE p.device_rank = 1
),
clock_baselines AS (
    SELECT b_id, server_run_no,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY delay_ms) AS median_delay_ms
    FROM candidates
    WHERE server_run_no IS NOT NULL
    GROUP BY b_id, server_run_no
    HAVING count(*) >= 5
),
timing AS MATERIALIZED (
    SELECT c.*,
           CASE
               WHEN c.delay_ms < -2000 OR b.median_delay_ms > 45000 THEN 'clock_skew'
               WHEN c.delay_ms > 45000 THEN 'late_arrival'
               WHEN c.run_no IS NULL THEN 'unknown_run'
           END AS timing_reason
    FROM candidates c
    LEFT JOIN clock_baselines b USING (b_id, server_run_no)
),
arrival_order AS MATERIALIZED (
    SELECT t.*,
           max(dt) OVER (
               PARTITION BY b_id, run_no ORDER BY position_id
               ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
           ) AS prior_max_dt
    FROM timing t
    WHERE timing_reason IS NULL
),
neighbors AS (
    SELECT a.*,
           lag(geom) OVER track AS prev_geom, lead(geom) OVER track AS next_geom,
           lag(sim_ts) OVER track AS prev_ts, lead(sim_ts) OVER track AS next_ts
    FROM arrival_order a
    WHERE prior_max_dt IS NULL OR dt >= prior_max_dt
    WINDOW track AS (PARTITION BY b_id, run_no ORDER BY sim_ts)
),
segments AS (
    SELECT n.*,
           ST_DistanceSphere(prev_geom, geom) AS inbound_m,
           ST_DistanceSphere(geom, next_geom) AS outbound_m,
           ST_DistanceSphere(prev_geom, next_geom) AS bypass_m
    FROM neighbors n
)
SELECT position_id, b_id, run_no, st, dt, sim_ts, sp, ang, geom,
       CASE
           -- A displaced middle point distorts both segments, but its neighbors connect normally.
           WHEN inbound_m > 100 AND outbound_m > 100
            AND inbound_m * 3.6 / nullif(extract(epoch FROM sim_ts - prev_ts), 0) > 150
            AND outbound_m * 3.6 / nullif(extract(epoch FROM next_ts - sim_ts), 0) > 150
            AND bypass_m * 3.6 / nullif(extract(epoch FROM next_ts - prev_ts), 0) <= 150
           THEN 'gps_jump'
       END AS reason
FROM segments
UNION ALL
SELECT position_id, b_id, run_no, st, dt, sim_ts, sp, ang, geom, 'out_of_order'
FROM arrival_order
WHERE dt < prior_max_dt
UNION ALL
SELECT position_id, b_id, run_no, st, dt, sim_ts, sp, ang, geom, timing_reason
FROM timing
WHERE timing_reason IS NOT NULL;

INSERT INTO dq.rejected_position (position_id, reason)
SELECT position_id, reason
FROM screened_positions
WHERE reason IS NOT NULL
UNION ALL
SELECT position_id,
       CASE WHEN payload_rank > 1 THEN 'exact_duplicate' ELSE 'repeated_device_time' END
FROM ranked_positions
WHERE device_rank > 1
UNION ALL
SELECT position_id, reason
FROM evaluated_positions
WHERE reason IS NOT NULL;

INSERT INTO silver.position (position_id, b_id, run_no, st, dt, sim_ts, sp, ang, geom)
SELECT position_id, b_id, run_no, st, dt, sim_ts, sp, ang, geom
FROM evaluated_positions
WHERE reason IS NULL;

COMMIT;
