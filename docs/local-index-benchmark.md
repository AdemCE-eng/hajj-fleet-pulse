# Local index benchmark

The benchmark copied **6,330** cleaned positions into an unindexed table. The source had three B-tree indexes from its primary and unique constraints. Each query used the same parameters before and after its index was built, with one warm-up and five measured executions per condition. The benchmark rolled back the test tables and indexes.

| Query | Plan before → after | Median execution before → after (ms) | Median shared hits before → after | Index build (ms) | Index size (KiB) |
|---|---|---:|---:|---:|---:|
| Bus 100277 in run 1, ordered by time | Sequential scan and sort → B-tree index scan | 0.222 → 0.018 | 128 → 3 | 3.450 | 272 |
| Distinct buses within 200 m of the selected entrance | Sequential scan and sort → GiST bitmap index and heap scans, then sort | 5.401 → 0.077 | 128 → 24 | 10.539 | 248 |
| Reports per bus with speed above 5 km/h | Sequential scan and aggregate in both cases | 1.068 → 1.166 | 128 → 128 | 1.939 | 160 |

Median shared blocks read was **0 in all six conditions**. The table was already cached during these measurements. The [CSV](local-index-benchmark.csv) records all six conditions, including the exact index sizes in bytes.

The composite B-tree found the bus and run and returned the rows in time order. The GiST index narrowed the candidates using the same projected geometry expression as the distance filter. The speed condition matched **6,187 of 6,330 rows (97.7%)**, so PostgreSQL chose the sequential scan in both runs. The small difference in measured time for that query does not establish an index penalty for reads because the planner used the same plan.

Indexes take space and add work when new rows are inserted into the indexed table. Each entry requires maintenance and can add I/O and WAL writes. The projected GiST index must also compute the indexed geometry. In this pipeline, these candidate indexes would affect writes to the cleaned layer. The GPS receiver inserts into the raw layer. Rerun the benchmark on the full capture before applying these findings at production scale.
