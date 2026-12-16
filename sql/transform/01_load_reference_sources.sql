BEGIN;

-- Keep WKT as text until it can be assigned the source coordinate system.
CREATE TEMP TABLE plan_csv (LIKE ref.source_plan) ON COMMIT DROP;
ALTER TABLE plan_csv
    ALTER COLUMN get_parking_geom TYPE text,
    ALTER COLUMN set_parking_geom TYPE text,
    ALTER COLUMN start_point_geom TYPE text,
    ALTER COLUMN entrance_point_geom TYPE text,
    ALTER COLUMN entrance_polygon TYPE text,
    ALTER COLUMN end_geom TYPE text,
    ALTER COLUMN path_geom TYPE text,
    ALTER COLUMN internal_path TYPE text;

CREATE TEMP TABLE bus_csv (LIKE ref.source_bus) ON COMMIT DROP;

COPY plan_csv FROM '/data/plans.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8');
COPY bus_csv FROM '/data/buses.csv' WITH (FORMAT csv, HEADER MATCH, ENCODING 'UTF8');

INSERT INTO ref.source_plan (
    plan_id, owner_company_name, owner_office_number, plan_type_name, period,
    transport_type_name, number_of_buses, allocated_haj, timing_start_at,
    timing_start_at_hijri, timing_end_at, timing_end_at_hijri, get_parking_name,
    get_parking_geom, set_parking_name, set_parking_geom, start_point_name,
    start_point_geom, entrance_name, entrance_point_geom, entrance_polygon,
    end_point_name, end_geom, path_geom, internal_path, updated_at
)
SELECT
    plan_id, owner_company_name, owner_office_number, plan_type_name, period,
    transport_type_name, number_of_buses, allocated_haj, timing_start_at,
    timing_start_at_hijri, timing_end_at, timing_end_at_hijri, get_parking_name,
    ST_GeomFromText(NULLIF(get_parking_geom, ''), 4326),
    set_parking_name, ST_GeomFromText(NULLIF(set_parking_geom, ''), 4326),
    start_point_name, ST_GeomFromText(NULLIF(start_point_geom, ''), 4326),
    entrance_name, ST_GeomFromText(NULLIF(entrance_point_geom, ''), 4326),
    ST_GeomFromText(NULLIF(entrance_polygon, ''), 4326),
    end_point_name, ST_Multi(ST_GeomFromText(NULLIF(end_geom, ''), 4326)),
    ST_GeomFromText(NULLIF(path_geom, ''), 4326),
    ST_GeomFromText(NULLIF(internal_path, ''), 4326),
    updated_at
FROM plan_csv
ON CONFLICT (plan_id) DO NOTHING;

INSERT INTO ref.source_bus (service_company, bus_id, carrier_code, carrier_name_en, plate, category, seats)
SELECT service_company, bus_id, carrier_code, carrier_name_en, plate, category, seats
FROM bus_csv
ON CONFLICT (bus_id) DO NOTHING;

COMMIT;
