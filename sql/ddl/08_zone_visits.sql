BEGIN;

CREATE MATERIALIZED VIEW IF NOT EXISTS mob.zone_metric AS
WITH projected AS (
    SELECT zone_id,
           ST_MakeValid(ST_Transform(geom, 32637)) AS geom_utm,
           ST_Transform(key_point, 32637) AS key_point_utm
    FROM ref.zone
)
SELECT zone_id, geom_utm, key_point_utm,
       CASE WHEN ST_Covers(geom_utm, key_point_utm)
           THEN ST_Buffer(geom_utm, 30)
           ELSE ST_Union(ST_Buffer(geom_utm, 30), ST_Buffer(key_point_utm, 50))
       END AS visit_geom
FROM projected
WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS zone_metric_id_idx ON mob.zone_metric (zone_id);

CREATE MATERIALIZED VIEW IF NOT EXISTS mob.zone_visit AS
SELECT r.b_id, r.run_no, a.plan_id, pz.zone_id, pz.role,
       lower(v.period) AS enter_ts, upper(v.period) AS exit_ts,
       duration(v.period) AS dwell,
       lowerinc(v.period) AS enter_inclusive, upperinc(v.period) AS exit_inclusive
FROM mob.bus_run r
JOIN ref.bus_plan_assignment a USING (b_id)
JOIN ref.plan_zone pz USING (plan_id)
JOIN mob.zone_metric z USING (zone_id)
CROSS JOIN LATERAL unnest(
    spans(whenTrue(tIntersects(r.traj, z.visit_geom)))
) AS v(period)
WHERE r.traj && stbox(z.visit_geom)
WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS zone_visit_bus_role_time_idx
    ON mob.zone_visit (b_id, run_no, role, enter_ts);
CREATE INDEX IF NOT EXISTS zone_visit_plan_idx ON mob.zone_visit (plan_id, run_no, role);

COMMIT;
