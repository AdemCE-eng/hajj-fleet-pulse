BEGIN;

CREATE TABLE IF NOT EXISTS raw.sim_status (
    status_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    observed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    run_no integer NOT NULL,
    window_start bigint,
    speed_factor double precision NOT NULL CHECK (speed_factor > 0),
    payload jsonb NOT NULL
);

CREATE INDEX IF NOT EXISTS sim_status_window_idx
    ON raw.sim_status (window_start DESC, status_id DESC);
CREATE INDEX IF NOT EXISTS position_dt_idx ON raw.position (dt);
CREATE INDEX IF NOT EXISTS position_batch_idx ON raw.position (batch_id);

-- Device timestamps determine run membership, including on late arrivals.
CREATE OR REPLACE FUNCTION raw.run_at(device_ms bigint)
RETURNS TABLE (run_no integer, window_start bigint, speed_factor double precision)
LANGUAGE sql STABLE AS $$
    SELECT s.run_no, s.window_start, s.speed_factor
    FROM raw.sim_status AS s
    WHERE s.window_start <= device_ms
    ORDER BY s.window_start DESC, s.status_id DESC
    LIMIT 1
$$;

CREATE OR REPLACE VIEW raw.position_clock AS
SELECT p.position_id, p.b_id, p.dt, r.run_no,
       to_timestamp((r.window_start + (p.dt - r.window_start) * r.speed_factor)
                    / 1000.0) AS sim_ts
FROM raw.position AS p
LEFT JOIN LATERAL raw.run_at(p.dt) AS r ON true;

COMMIT;
