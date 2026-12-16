BEGIN;

CREATE TABLE IF NOT EXISTS ref.bus_plan (
    b_id bigint PRIMARY KEY,
    plan_id uuid NOT NULL REFERENCES ref.source_plan (plan_id),
    synthetic boolean NOT NULL
);

COMMIT;
