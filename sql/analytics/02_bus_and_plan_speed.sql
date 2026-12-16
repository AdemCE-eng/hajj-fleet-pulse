BEGIN;

CREATE OR REPLACE VIEW mob.bus_speed AS
SELECT r.b_id, r.run_no, a.plan_id, r.sample_count,
       duration(r.traj) AS observed_duration,
       length(r.traj) AS distance_m,
       twAvg(speed(r.traj)) * 3.6 AS avg_kmh
FROM mob.bus_run r
JOIN ref.bus_plan_assignment a USING (b_id);

CREATE OR REPLACE VIEW mob.plan_speed AS
WITH totals AS (
    SELECT plan_id, run_no, count(*) AS observed_buses,
           count(avg_kmh) AS buses_with_speed,
           sum(observed_duration) AS observed_bus_time,
           sum(distance_m) / 1000 AS total_km,
           avg(avg_kmh) AS avg_kmh
    FROM mob.bus_speed
    GROUP BY plan_id, run_no
)
SELECT t.*, c.name AS company, o.office_number, pt.name AS plan_type,
       p.period, z.name AS pickup
FROM totals t
JOIN ref.plan p USING (plan_id)
JOIN ref.office o USING (office_id)
JOIN ref.company c USING (company_id)
JOIN ref.plan_type pt USING (plan_type_id)
LEFT JOIN ref.plan_zone pz ON pz.plan_id = p.plan_id AND pz.role = 'pickup'
LEFT JOIN ref.zone z USING (zone_id);

CREATE OR REPLACE VIEW mob.slowest_plan_speed AS
WITH ranked AS (
    SELECT p.*, row_number() OVER (PARTITION BY run_no ORDER BY avg_kmh, plan_id) AS speed_rank
    FROM mob.plan_speed p
    WHERE avg_kmh IS NOT NULL
),
slowest AS MATERIALIZED (
    SELECT * FROM ranked WHERE speed_rank <= 5
),
bus_zone_times AS (
    SELECT v.run_no, v.plan_id, v.b_id,
           CASE WHEN role IN ('departure_parking', 'return_parking') THEN 'parking'
                ELSE role END AS zone_kind,
           duration(spanUnion(span(enter_ts, exit_ts, enter_inclusive, exit_inclusive))) AS dwell
    FROM mob.zone_visit v
    JOIN slowest s USING (run_no, plan_id)
    GROUP BY v.run_no, v.plan_id, v.b_id, zone_kind
),
plan_zone_times AS (
    SELECT run_no, plan_id,
           sum(dwell) FILTER (WHERE zone_kind = 'parking') AS parking_time,
           sum(dwell) FILTER (WHERE zone_kind = 'pickup') AS pickup_time,
           sum(dwell) FILTER (WHERE zone_kind = 'entrance') AS entrance_time,
           sum(dwell) FILTER (WHERE zone_kind = 'dropoff') AS dropoff_time
    FROM bus_zone_times
    GROUP BY run_no, plan_id
)
SELECT s.*, z.parking_time, z.pickup_time, z.entrance_time, z.dropoff_time
FROM slowest s
LEFT JOIN plan_zone_times z USING (run_no, plan_id);

COMMIT;
