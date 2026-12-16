BEGIN;

CREATE TABLE IF NOT EXISTS ref.source_plan (
    plan_id uuid PRIMARY KEY,
    owner_company_name text,
    owner_office_number text,
    plan_type_name text,
    period text,
    transport_type_name text,
    number_of_buses integer,
    allocated_haj integer,
    timing_start_at time,
    timing_start_at_hijri integer,
    timing_end_at time,
    timing_end_at_hijri integer,
    get_parking_name text,
    get_parking_geom geometry(MultiPolygon, 4326),
    set_parking_name text,
    set_parking_geom geometry(MultiPolygon, 4326),
    start_point_name text,
    start_point_geom geometry(Point, 4326),
    entrance_name text,
    entrance_point_geom geometry(Point, 4326),
    entrance_polygon geometry(Polygon, 4326),
    end_point_name text,
    end_geom geometry(MultiPolygon, 4326),
    path_geom geometry(LineString, 4326),
    internal_path geometry(LineString, 4326),
    updated_at timestamp
);

CREATE TABLE IF NOT EXISTS ref.source_bus (
    service_company text,
    bus_id bigint PRIMARY KEY,
    carrier_code text,
    carrier_name_en text,
    plate text,
    category text,
    seats integer
);

COMMIT;
