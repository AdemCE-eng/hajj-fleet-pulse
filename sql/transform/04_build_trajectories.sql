BEGIN;

TRUNCATE mob.bus_run;

WITH samples AS (
    SELECT b_id, run_no, min(dt) AS first_device_ms, count(*) AS sample_count,
           array_agg(
               tgeompoint(ST_Transform(geom, 32637), sim_ts) ORDER BY sim_ts
           ) AS metric_instants
    FROM silver.position
    GROUP BY b_id, run_no
)
INSERT INTO mob.bus_run (b_id, run_no, sample_count, traj)
SELECT s.b_id, s.run_no, s.sample_count,
       CASE WHEN r.run_no IS NOT NULL THEN
           -- Compare simulated timestamps using a 30-second wall-clock threshold.
           tgeompointSeqSetGaps(s.metric_instants, make_interval(secs => 30 * r.speed_factor))
       END
FROM samples s
LEFT JOIN LATERAL raw.run_at(s.first_device_ms) r ON r.run_no = s.run_no;

COMMIT;
