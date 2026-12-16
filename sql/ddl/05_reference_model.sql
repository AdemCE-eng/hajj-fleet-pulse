BEGIN;

CREATE TABLE IF NOT EXISTS ref.company (
    company_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

CREATE TABLE IF NOT EXISTS ref.office (
    office_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    company_id bigint NOT NULL REFERENCES ref.company,
    office_number text NOT NULL CHECK (btrim(office_number) <> ''),
    UNIQUE (company_id, office_number)
);

CREATE TABLE IF NOT EXISTS ref.carrier (
    carrier_code text PRIMARY KEY CHECK (btrim(carrier_code) <> ''),
    name text NOT NULL CHECK (btrim(name) <> '')
);

CREATE TABLE IF NOT EXISTS ref.bus (
    b_id bigint PRIMARY KEY CHECK (b_id > 0),
    company_id bigint REFERENCES ref.company,
    carrier_code text REFERENCES ref.carrier,
    plate text,
    category text,
    seats integer CHECK (seats >= 0),
    synthetic boolean NOT NULL,
    CHECK (synthetic OR (company_id IS NOT NULL AND carrier_code IS NOT NULL
                         AND plate IS NOT NULL AND category IS NOT NULL AND seats IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS ref.plan_type (
    plan_type_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

CREATE TABLE IF NOT EXISTS ref.transport_type (
    transport_type_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name text NOT NULL UNIQUE CHECK (btrim(name) <> '')
);

CREATE TABLE IF NOT EXISTS ref.plan (
    plan_id uuid PRIMARY KEY,
    office_id bigint NOT NULL REFERENCES ref.office,
    plan_type_id bigint NOT NULL REFERENCES ref.plan_type,
    transport_type_id bigint NOT NULL REFERENCES ref.transport_type,
    period text NOT NULL,
    number_of_buses integer NOT NULL CHECK (number_of_buses > 0),
    allocated_haj integer NOT NULL CHECK (allocated_haj >= 0),
    timing_start_at time NOT NULL,
    timing_start_at_hijri integer NOT NULL CHECK (timing_start_at_hijri BETWEEN 1 AND 30),
    timing_end_at time NOT NULL,
    timing_end_at_hijri integer NOT NULL CHECK (timing_end_at_hijri BETWEEN 1 AND 30),
    path_geom geometry(LineString, 4326),
    internal_path geometry(LineString, 4326),
    updated_at timestamp NOT NULL
);

CREATE TABLE IF NOT EXISTS ref.zone (
    zone_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    kind text NOT NULL CHECK (kind IN ('parking', 'pickup', 'entrance', 'dropoff')),
    name text NOT NULL CHECK (btrim(name) <> ''),
    geom geometry(Geometry, 4326) NOT NULL CHECK (NOT ST_IsEmpty(geom)),
    key_point geometry(Point, 4326) NOT NULL CHECK (NOT ST_IsEmpty(key_point)),
    geometry_key bytea GENERATED ALWAYS AS (
        sha256(ST_AsEWKB(ST_Normalize(geom)) || ST_AsEWKB(key_point))
    ) STORED,
    UNIQUE (kind, name, geometry_key)
);

CREATE TABLE IF NOT EXISTS ref.plan_zone (
    plan_id uuid NOT NULL REFERENCES ref.plan,
    zone_id bigint NOT NULL REFERENCES ref.zone,
    role text NOT NULL CHECK (role IN ('departure_parking', 'return_parking', 'pickup', 'entrance', 'dropoff')),
    PRIMARY KEY (plan_id, role)
);

CREATE TABLE IF NOT EXISTS ref.bus_plan_assignment (
    b_id bigint PRIMARY KEY REFERENCES ref.bus,
    plan_id uuid NOT NULL REFERENCES ref.plan
);

-- The simulator averages exterior vertices and skips the repeated closing vertex.
CREATE OR REPLACE FUNCTION ref.area_vertex_mean(area geometry)
RETURNS geometry
LANGUAGE sql IMMUTABLE STRICT AS $$
    SELECT ST_SetSRID(ST_MakePoint(avg(ST_X(v.geom)), avg(ST_Y(v.geom))), ST_SRID(area))
    FROM ST_Dump(area) AS polygon
    CROSS JOIN LATERAL (SELECT ST_ExteriorRing(polygon.geom) AS geom) AS ring
    CROSS JOIN LATERAL ST_DumpPoints(ring.geom) AS v
    WHERE v.path[1] < ST_NPoints(ring.geom)
$$;

COMMIT;
