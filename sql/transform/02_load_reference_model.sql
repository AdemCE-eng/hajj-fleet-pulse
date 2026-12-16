BEGIN;

INSERT INTO ref.company (name)
SELECT owner_company_name FROM ref.source_plan
UNION
SELECT service_company FROM ref.source_bus
ON CONFLICT (name) DO NOTHING;

INSERT INTO ref.office (company_id, office_number)
SELECT DISTINCT c.company_id, p.owner_office_number
FROM ref.source_plan p
JOIN ref.company c ON c.name = p.owner_company_name
ON CONFLICT (company_id, office_number) DO NOTHING;

INSERT INTO ref.carrier (carrier_code, name)
SELECT DISTINCT carrier_code, carrier_name_en FROM ref.source_bus
ON CONFLICT (carrier_code) DO UPDATE SET name = EXCLUDED.name;

INSERT INTO ref.plan_type (name)
SELECT DISTINCT plan_type_name FROM ref.source_plan
ON CONFLICT (name) DO NOTHING;

INSERT INTO ref.transport_type (name)
SELECT DISTINCT transport_type_name FROM ref.source_plan
ON CONFLICT (name) DO NOTHING;

INSERT INTO ref.bus (b_id, company_id, carrier_code, plate, category, seats, synthetic)
SELECT b.bus_id, c.company_id, b.carrier_code, b.plate, b.category, b.seats, false
FROM ref.source_bus b
JOIN ref.company c ON c.name = b.service_company
UNION ALL
SELECT b_id, NULL, NULL, NULL, NULL, NULL, true
FROM ref.bus_plan
WHERE synthetic
ON CONFLICT (b_id) DO UPDATE SET
    company_id = EXCLUDED.company_id, carrier_code = EXCLUDED.carrier_code,
    plate = EXCLUDED.plate, category = EXCLUDED.category,
    seats = EXCLUDED.seats, synthetic = EXCLUDED.synthetic;

INSERT INTO ref.plan (
    plan_id, office_id, plan_type_id, transport_type_id, period, number_of_buses,
    allocated_haj, timing_start_at, timing_start_at_hijri, timing_end_at,
    timing_end_at_hijri, path_geom, internal_path, updated_at
)
SELECT p.plan_id, o.office_id, pt.plan_type_id, tt.transport_type_id, p.period,
       p.number_of_buses, p.allocated_haj, p.timing_start_at, p.timing_start_at_hijri,
       p.timing_end_at, p.timing_end_at_hijri, p.path_geom, p.internal_path, p.updated_at
FROM ref.source_plan p
JOIN ref.company c ON c.name = p.owner_company_name
JOIN ref.office o ON o.company_id = c.company_id AND o.office_number = p.owner_office_number
JOIN ref.plan_type pt ON pt.name = p.plan_type_name
JOIN ref.transport_type tt ON tt.name = p.transport_type_name
ON CONFLICT (plan_id) DO NOTHING;

-- Match the parking and drop-off points used by the course simulator.
CREATE TEMP TABLE plan_zones_to_load ON COMMIT DROP AS
SELECT p.plan_id, z.role, z.kind, z.name, z.geom, z.key_point
FROM ref.source_plan p
CROSS JOIN LATERAL (VALUES
    ('departure_parking', 'parking', p.get_parking_name,
      p.get_parking_geom, ref.area_vertex_mean(p.get_parking_geom)),
    ('return_parking', 'parking', p.set_parking_name,
      p.set_parking_geom, ref.area_vertex_mean(p.set_parking_geom)),
    ('pickup', 'pickup', p.start_point_name, p.start_point_geom, p.start_point_geom),
    ('entrance', 'entrance', p.entrance_name, coalesce(p.entrance_polygon, p.entrance_point_geom),
      coalesce(p.entrance_point_geom, ref.area_vertex_mean(p.entrance_polygon))),
    ('dropoff', 'dropoff', p.end_point_name, p.end_geom, ref.area_vertex_mean(p.end_geom))
) AS z(role, kind, name, geom, key_point)
WHERE z.geom IS NOT NULL;

INSERT INTO ref.zone (kind, name, geom, key_point)
SELECT kind, name, geom, key_point FROM plan_zones_to_load
ON CONFLICT (kind, name, geometry_key) DO NOTHING;

INSERT INTO ref.plan_zone (plan_id, zone_id, role)
SELECT p.plan_id, z.zone_id, p.role
FROM plan_zones_to_load p
JOIN ref.zone z ON z.kind = p.kind AND z.name = p.name
               AND z.geometry_key = sha256(ST_AsEWKB(ST_Normalize(p.geom)) || ST_AsEWKB(p.key_point))
ON CONFLICT (plan_id, role) DO UPDATE SET zone_id = EXCLUDED.zone_id;

INSERT INTO ref.bus_plan_assignment (b_id, plan_id)
SELECT b_id, plan_id FROM ref.bus_plan
ON CONFLICT (b_id) DO UPDATE SET plan_id = EXCLUDED.plan_id;

COMMIT;
