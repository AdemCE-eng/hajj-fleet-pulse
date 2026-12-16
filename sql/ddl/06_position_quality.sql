BEGIN;

CREATE TABLE IF NOT EXISTS silver.position (
    position_id bigint PRIMARY KEY REFERENCES raw.position,
    b_id bigint NOT NULL REFERENCES ref.bus_plan_assignment (b_id),
    run_no integer NOT NULL,
    st bigint NOT NULL,
    dt bigint NOT NULL,
    sim_ts timestamptz NOT NULL,
    sp real NOT NULL CHECK (sp >= 0 AND sp < 'Infinity'::real),
    ang smallint NOT NULL CHECK (ang BETWEEN 0 AND 359),
    geom geometry(Point, 4326) NOT NULL,
    UNIQUE (b_id, dt),
    UNIQUE (b_id, run_no, sim_ts)
);

CREATE TABLE IF NOT EXISTS dq.rejected_position (
    position_id bigint PRIMARY KEY REFERENCES raw.position,
    reason text NOT NULL CHECK (btrim(reason) <> '')
);

CREATE OR REPLACE VIEW dq.summary AS
SELECT date_trunc('hour', p.ingested_at) AS ingest_hour, r.reason,
       count(*) AS rejected_rows
FROM dq.rejected_position r
JOIN raw.position p USING (position_id)
GROUP BY 1, 2;

COMMIT;
