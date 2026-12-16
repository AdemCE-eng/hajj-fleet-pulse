BEGIN;

CREATE TABLE IF NOT EXISTS raw.load_audit (
    batch_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    loaded_at timestamptz NOT NULL DEFAULT now(),
    row_count integer NOT NULL CHECK (row_count > 0),
    first_st bigint,
    last_st bigint
);

CREATE TABLE IF NOT EXISTS raw.position (
    position_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id bigint NOT NULL REFERENCES raw.load_audit,
    b_id bigint,
    st bigint,
    dt bigint,
    lt double precision,
    ln double precision,
    sp real,
    ang smallint,
    run_no integer,
    payload jsonb NOT NULL,
    ingested_at timestamptz NOT NULL DEFAULT now()
);

COMMIT;
