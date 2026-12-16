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
           WHEN c.run_no IS NULL THEN 'unknown_run'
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

INSERT INTO dq.rejected_position (position_id, reason)
SELECT position_id, reason
FROM screened_positions
WHERE reason IS NOT NULL
UNION ALL
SELECT position_id,
       CASE WHEN payload_rank > 1 THEN 'exact_duplicate' ELSE 'repeated_device_time' END
FROM ranked_positions
WHERE device_rank > 1;

INSERT INTO silver.position (position_id, b_id, run_no, st, dt, sim_ts, sp, ang, geom)
SELECT position_id, b_id, run_no, st, dt, sim_ts, sp, ang,
       ST_SetSRID(ST_MakePoint(ln, lt), 4326)
FROM ranked_positions
WHERE device_rank = 1;

COMMIT;
