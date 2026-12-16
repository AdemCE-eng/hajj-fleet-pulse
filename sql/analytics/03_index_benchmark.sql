BEGIN;

-- A regular table gives shared-buffer metrics. Roll back the entire benchmark.
CREATE SCHEMA index_benchmark;
CREATE TABLE index_benchmark.position AS TABLE silver.position;
ANALYZE index_benchmark.position;

CREATE TABLE index_benchmark.measurement (
    query_name text NOT NULL,
    indexed boolean NOT NULL,
    sample_no integer NOT NULL,
    plan jsonb NOT NULL
);

CREATE TABLE index_benchmark.index_cost (
    query_name text PRIMARY KEY,
    build_ms numeric NOT NULL,
    size_bytes bigint NOT NULL
);

DO $$
DECLARE
    chosen_bus bigint;
    chosen_run integer;
    gate geometry;
    workload record;
    indexed boolean;
    sample_no integer;
    clock_start timestamptz;
    build_ms numeric;
    plan jsonb;
BEGIN
    SELECT b_id, run_no INTO STRICT chosen_bus, chosen_run
    FROM index_benchmark.position
    GROUP BY b_id, run_no
    ORDER BY count(*) DESC, b_id, run_no
    LIMIT 1;

    -- Choose the entrance with the most nearby reports, with a stable tie-breaker.
    SELECT z.key_point_utm INTO STRICT gate
    FROM mob.zone_metric z
    JOIN ref.zone source USING (zone_id)
    LEFT JOIN index_benchmark.position p
      ON ST_DWithin(ST_Transform(p.geom, 32637), z.key_point_utm, 200)
    WHERE source.kind = 'entrance'
    GROUP BY z.zone_id, z.key_point_utm
    ORDER BY count(p.position_id) DESC, z.zone_id
    LIMIT 1;

    RAISE NOTICE 'Bus %, run % and gate %', chosen_bus, chosen_run, ST_AsEWKT(gate);

    FOR workload IN
        SELECT * FROM (VALUES
            ('bus_run',
             format('SELECT * FROM index_benchmark.position
                     WHERE b_id = %L AND run_no = %L ORDER BY sim_ts', chosen_bus, chosen_run),
             'USING btree (b_id, run_no, sim_ts)'),
            ('gate_200m',
             format('SELECT DISTINCT b_id FROM index_benchmark.position
                     WHERE ST_DWithin(ST_Transform(geom, 32637), ST_GeomFromEWKT(%L), 200)',
                    ST_AsEWKT(gate)),
             'USING gist (ST_Transform(geom, 32637))'),
            ('speed_over_5',
             'SELECT b_id, count(*) FROM index_benchmark.position WHERE sp > 5 GROUP BY b_id',
             'USING btree (sp)')
        ) AS q(name, statement_sql, index_sql)
    LOOP
        FOREACH indexed IN ARRAY ARRAY[false, true]
        LOOP
            IF indexed THEN
                clock_start := clock_timestamp();
                EXECUTE 'CREATE INDEX measured_idx ON index_benchmark.position ' || workload.index_sql;
                build_ms := extract(epoch FROM clock_timestamp() - clock_start) * 1000;

                INSERT INTO index_benchmark.index_cost
                VALUES (workload.name, build_ms, pg_relation_size('index_benchmark.measured_idx'));

                ANALYZE index_benchmark.position;
            END IF;

            FOR sample_no IN 0..5
            LOOP
                EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) ' || workload.statement_sql INTO plan;
                IF sample_no > 0 THEN
                    INSERT INTO index_benchmark.measurement
                    VALUES (workload.name, indexed, sample_no, plan->0);
                END IF;
            END LOOP;
        END LOOP;

        DROP INDEX index_benchmark.measured_idx;
    END LOOP;
END $$;

WITH metrics AS (
    SELECT query_name, indexed, sample_no,
           jsonb_path_query_array(plan->'Plan', 'strict $.**."Node Type"') AS plan_nodes,
           (plan->>'Execution Time')::numeric AS execution_ms,
           (plan->'Plan'->>'Shared Hit Blocks')::integer AS hit_blocks,
           (plan->'Plan'->>'Shared Read Blocks')::integer AS read_blocks
    FROM index_benchmark.measurement
)
SELECT m.query_name, m.indexed, count(*) AS measured_runs,
       string_agg(DISTINCT m.plan_nodes::text, ' / ') AS plan_nodes,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY m.execution_ms)::numeric, 3) AS median_execution_ms,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY m.hit_blocks) AS median_shared_hits,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY m.read_blocks) AS median_shared_reads,
       CASE WHEN m.indexed THEN round(c.build_ms, 3) END AS index_build_ms,
       CASE WHEN m.indexed THEN c.size_bytes END AS index_size_bytes
FROM metrics m
JOIN index_benchmark.index_cost c USING (query_name)
GROUP BY m.query_name, m.indexed, c.build_ms, c.size_bytes
ORDER BY m.query_name, m.indexed;

ROLLBACK;
