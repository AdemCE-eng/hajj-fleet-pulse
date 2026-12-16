BEGIN;

CREATE TABLE IF NOT EXISTS mob.bus_run (
    b_id bigint NOT NULL REFERENCES ref.bus_plan_assignment (b_id),
    run_no integer NOT NULL CHECK (run_no > 0),
    sample_count bigint NOT NULL CHECK (sample_count > 0),
    traj tgeompoint NOT NULL CHECK (srid(traj) = 32637),
    PRIMARY KEY (b_id, run_no)
);

CREATE INDEX IF NOT EXISTS bus_run_traj_gix ON mob.bus_run USING gist (traj);

COMMIT;
