# Hajj Fleet Pulse: student kit

This folder contains everything you need for the project. The full specification is in [ASSIGNMENT.md](ASSIGNMENT.md); `Hajj-Fleet-Pulse-Handout.pdf` is the same document as a PDF.

## Team

| Member | Student ID |
|---|---|
| Adem Kmal Guedri | 446016456 |
| Mahmood Ali Alekentar | 44610765 |
| Abdulaziz Mohammed Ghabrah | 446002442 |

## Local-results submission

The instructor's shared simulator URL, credentials and start time were unavailable when this submission was prepared. The project includes results from a local GPS sample, a fault-profile replay and a separate end-to-end rehearsal. The [report PDF](docs/report.pdf) identifies which data each result uses. The [demo guide](docs/demo.md) explains how to present the local evidence.

## Contents

| Path | What it is |
|---|---|
| `ASSIGNMENT.md`, `Hajj-Fleet-Pulse-Handout.pdf` | The project specification |
| `docker-compose.yml` | Starts the simulator (`sim`) and the database (`db`) |
| `simulator/` | Source code of the bus simulator. You may read it, but do not change it for graded work |
| `data/` | Reference data: `plans.csv` (with plan versions for the optional SCD Type 2 extension), `buses.csv` and `directions-cache.json` (road routes the simulator uses for legs without an approved route) |
| `sql/00-init.sql` | Runs once when the database is created: MobilityDB extension and empty schemas |
| `tools/peek.py` | A small script that checks the stream is working |

## Requirements

- Docker Desktop (or Docker Engine with the Compose plugin), with at least 4 GB of memory for Docker.
- Python 3.11 or newer for your ingester.
- A SQL client such as `psql`, DBeaver or pgAdmin.

On Apple Silicon Macs the database image runs under emulation. It works, but heavy queries are slower. Filter the simulator to one company while you develop (see below).

## Quick start

```bash
docker compose up -d --build
curl localhost:8080/status
```

Check the stream (needs `pip install websockets`):

```bash
python tools/peek.py --seconds 10
```

Connect to the database:

```bash
psql postgresql://student:student@localhost:5433/transit
```

The `data/` folder is mounted read-only in the database container at `/data`, so you can load the CSVs with `COPY ... FROM '/data/plans.csv'`.

Stop everything with `docker compose down`. Add `-v` to also delete the database volume and start from an empty database next time.

## Capture a local GPS sample

With both Compose services running, use PowerShell from the project root:

```powershell
python -m venv .venv  # first setup only
.\.venv\Scripts\python -m pip install -r ingest/requirements.txt
Get-Content -Raw sql/ddl/01_raw_positions.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
Get-Content -Raw sql/ddl/02_sim_status.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
.\.venv\Scripts\python ingest/positions.py --seconds 10
docker compose exec -T db psql -U student -d transit -c "SELECT batch_id, row_count, loaded_at FROM raw.load_audit ORDER BY batch_id DESC LIMIT 10;"
```

Each position in a frame becomes one row in `raw.position`, including its original JSON fields in `payload`. The script groups about one second of readings into a batch. Each batch and its audit entry commit in one database transaction. Set `DATABASE_URL` if you use a different database port.

At startup and every minute during capture, the consumer saves the local simulator's status in `raw.sim_status`. Each position uses the latest observed run start at or before its device time (`dt`). When a new run is first observed, the consumer also corrects positions already saved for that window. A missing device time or a time before the first known window leaves the run unknown. Keep one simulator's history per database.

Query `raw.position_clock` to see the device timestamp in milliseconds alongside the simulated timestamp. The conversion uses the matched window's start and speed factor. For example, at 10×, two real seconds since the start correspond to twenty simulated seconds.

If the WebSocket disconnects, the consumer writes the readings already buffered and logs the interruption with a timestamp. It retries after 1, 2, 4 seconds and so on, up to 30 seconds between attempts. Receiving a frame resets the delay. Reconnection resumes the live stream, so readings sent while disconnected may be missing.

## Load the reference CSVs

Run these commands from the project root with the database service running.

```powershell
Get-Content -Raw sql/ddl/03_reference_sources.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
Get-Content -Raw sql/transform/01_load_reference_sources.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
```

The loader copies the course CSVs into temporary tables, converts WKT to PostGIS geometries with SRID 4326, and saves the results in `ref.source_plan` and `ref.source_bus`. Empty geometries stay null. Drop-off polygons use a common MultiPolygon type. Loading the same course files again skips IDs already present. These source tables preserve the CSV layout for the later relational model.

After loading the CSVs, import the simulator's bus-to-plan assignments.

```powershell
Get-Content -Raw sql/ddl/04_bus_plan.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
.\.venv\Scripts\python ingest/bus_plans.py
```

The loader reads up to 5,000 assignments per page and writes `ref.bus_plan` after all pages have been read. Rerunning it updates assignments for bus IDs returned by the API. Join GPS readings to this table on `b_id`, then join to the source plans on `plan_id`. Use `--page-size 500` to exercise pagination locally. For an authenticated simulator, set `SIM_API_TOKEN` in the process environment and pass its HTTP base URL with `--sim-url`.

We used Codex to help run Docker, understand the data, develop and test the pipeline, and draft the first version of the report and demo notes. We used Claude to restructure and redesign the report, draw its diagrams, and prepare the presentation slides.

## Build the normalized reference model

After importing both CSV files and the simulator assignments, run the model DDL and loader.

```powershell
Get-Content -Raw sql/ddl/05_reference_model.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
Get-Content -Raw sql/transform/02_load_reference_model.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
```

The [ER diagram](docs/er-diagram.png) (also as [SVG](docs/er-diagram.svg) and [Mermaid source](docs/reference-erd.md)) shows how plans, buses and shared zones connect. Use `ref.bus_plan_assignment` to look up a GPS bus ID, and `ref.plan_zone` to look up a plan's zones by role.

## Report ingestion counts

Use the actual start and end of the capture, with a time zone offset. The following PowerShell example reproduces the [local sample report](docs/local-ingestion-rate.csv).

```powershell
$reportStart = '2026-12-16 14:22:47.526813+00'
$reportEnd = '2026-12-16 14:23:51+00'
Get-Content -Raw sql/analytics/01_ingestion_rate.sql |
    docker compose exec -T db psql -X --csv -v ON_ERROR_STOP=1 -U student -d transit `
        -v "capture_start=$reportStart" -v "capture_end=$reportEnd"
```

Sum the committed batch counts by database load minute. The estimate uses the latest observed active fleet size and configured reporting interval for each part of the minute. The course default is one reading per bus per five seconds. Partial minutes use the seconds inside the capture window. Minutes with no committed batches still show zero, and minutes without full status coverage leave the estimate blank. A pre-start idle snapshot stops counting at the next run's known start. The estimate can differ from received rows because the active fleet can change between status polls.

## Clean GPS readings

After building the normalized reference model and capturing readings, run the cleaning DDL and transform.

```powershell
Get-Content -Raw sql/ddl/06_position_quality.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
Get-Content -Raw sql/transform/03_clean_positions.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
docker compose exec -T db psql -U student -d transit -c "SELECT * FROM dq.summary ORDER BY ingest_hour, reason;"
```

The transform rebuilds `silver.position` and `dq.rejected_position` together from the historical raw readings. Each reading has one outcome and each rejected reading has one primary reason. Missing or invalid values and unknown buses are screened first. Among the remaining rows for the same bus and device time, the earliest raw row wins. An identical JSON payload is an exact duplicate. A different payload at the same device time is a repeated timestamp. Accepted rows have a simulation timestamp and a WGS84 point.

- A record is late when send time exceeds device time by more than 45 seconds. The local clean sample had a 0.5-second delay, and the course fault profile schedules late reports at 60 seconds or more.
- A device time more than 2 seconds ahead of send time indicates clock skew. A device that consistently runs behind is flagged when the median delay for its bus and server run exceeds 45 seconds across at least 5 readings. Persistent transport delay can produce the same pattern.
- After the timing checks, a device time below the largest device time already received for that bus and run is out of order. Rows without a known device-time run are rejected separately.
- An isolated GPS jump has inbound and outbound segments longer than 100 m and faster than 150 km/h, while the segment directly between its neighbors stays within 150 km/h. The clean local sample's 99th-percentile segment speed was about 70 km/h. Speed uses simulated time. The rule needs a point on each side, so endpoint jumps and consecutive bad points can escape it.

The [local data quality report](docs/data-quality-report.md) compares these rules with the simulator's fault log.

## Build MobilityDB trajectories

After cleaning the GPS readings, build one trajectory per bus and simulator run.

```powershell
Get-Content -Raw sql/ddl/07_bus_trajectories.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
Get-Content -Raw sql/transform/04_build_trajectories.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
docker compose exec -T db psql -U student -d transit -c "SELECT b_id, run_no, sample_count, numsequences(traj), length(traj) AS meters FROM mob.bus_run LIMIT 10;"
```

The loader projects GPS points to UTM zone 37N (EPSG:32637), orders them by simulated time and rebuilds `mob.bus_run` in one transaction. A gap above 30 seconds on the wall clock splits the trajectory into sequences. This threshold is six times the five-second mean reporting interval. At 10× speed it corresponds to five simulated minutes. Length sums the observed segments and excludes the straight line across each split. A single reading remains a valid trajectory with zero measured distance. `sample_count` counts the source readings, including points MobilityDB can simplify.

## Calculate zone visits

After loading the reference model and building the trajectories, create and refresh the visit views.

```powershell
Get-Content -Raw sql/ddl/08_zone_visits.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
Get-Content -Raw sql/transform/05_build_zone_visits.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
docker compose exec -T db psql -U student -d transit -c "SELECT b_id, role, enter_ts, exit_ts, dwell FROM mob.zone_visit ORDER BY b_id, enter_ts LIMIT 10;"
```

Each trajectory is compared with the zones assigned to its plan. In UTM metres, the visit area includes a 30 m buffer around the mapped zone and a 50 m buffer around its stop point when that point falls outside the mapped zone. Each row gives the start, end and duration of one observed period inside the visit area, in simulated time. If tracking begins or ends inside a zone, the record can be a partial visit. A single observation inside a zone has zero measured dwell. GPS gaps remain gaps in the visits.

Parking roles can share the same zone and therefore the same observed periods. Preserve the roles when analysing departure and return. Count coincident periods once when reporting total parking dwell.

## Analyze bus and plan speed

After rebuilding trajectories and zone visits, install the speed views.

```powershell
Get-Content -Raw sql/analytics/02_bus_and_plan_speed.sql | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U student -d transit
docker compose exec -T db psql -U student -d transit -c "SELECT * FROM mob.slowest_plan_speed ORDER BY run_no, speed_rank;"
```

`mob.bus_speed` gives distance in metres and time-weighted average speed in km/h. A track with no measured time interval has a null average speed. `mob.plan_speed` averages the available bus speeds per plan and run. `mob.slowest_plan_speed` ranks five plans per run and sums measured dwell per zone type. Overlapping visits of the same type for a bus count once, including shared departure and return parking. Different zone types can overlap, so their durations should be read separately. See the [local sample analysis](docs/local-speed-analysis.md) for an example.

## Benchmark query indexes

After loading the cleaned positions and refreshing the zone views, run the benchmark.

```powershell
Get-Content -Raw sql/analytics/03_index_benchmark.sql |
    docker compose exec -T db psql -X -q --csv -v ON_ERROR_STOP=1 -U student -d transit
```

It copies the cleaned positions without indexes, picks a bus and gate once, and holds both inputs fixed for the comparison. Each condition uses `EXPLAIN (ANALYZE, BUFFERS)` with one warm-up followed by five timed executions. The test schema is rolled back. The [local benchmark results](docs/local-index-benchmark.md) include plans, timings, buffer use and index costs.

## Report and demo

The [six-page report PDF](docs/report.pdf) covers the architecture, reference model with its ER diagram, data quality, trajectories, the speed and index analyses, and a reflection. Its editable [HTML source](docs/report.html) prints on A4. The [PowerPoint slides](docs/demo.pptx) include speaker notes, and the [ten-minute demo guide](docs/demo.md) includes timings and read-only queries. The [local load audit CSV](docs/local-load-audit.csv) contains all batch records for the 6,330 readings in the original local capture.

The [end-to-end rehearsal](docs/local-rehearsal.md) records a separate, accelerated local capture that reconciled with the simulator's final count.

## Simulator settings

The defaults suit the project: 10× simulated speed and one report per bus every 5 seconds on average. You can change settings in a `.env` file next to `docker-compose.yml`, then run `docker compose up -d` again:

```
SIM_SPEED_FACTOR=10
REPORT_MEAN_SEC=5
REPORT_SEED=2901
```

You can also change most settings at runtime with `PUT /config`, or restart a run on a subset of plans with `POST /simulator/start` (see section 3.4 and the hints in the specification). Runtime changes are lost when the container restarts.

### Practising with data-quality faults

Your local simulator sends clean data by default. To practise the data-quality milestone, start it with the course fault profile, which injects duplicates, late and out-of-order records, GPS jumps, nulls and the other fault types at low rates:

```bash
SIM_CONFIG_FILE=/config/course.json docker compose up -d sim
```

The graded ingestion run uses your instructor's shared simulator, with its own fault settings. Prepare the separate `transit_graded` database with the command below. It installs the extensions, creates the raw tables, and loads the reference CSVs. Rerunning it keeps any existing capture data. Set `SIM_API_TOKEN` in the process environment, then start the consumer before the instructor begins the feed.

```powershell
.\tools\prepare_graded_db.ps1
$env:DATABASE_URL = 'postgresql://student:student@127.0.0.1:5433/transit_graded'
.\.venv\Scripts\python ingest/positions.py --continuous --sim-url https://your-course-simulator
```

Use the HTTP(S) base URL supplied by your instructor. The consumer sends the token in the Authorization header for both status requests and the WebSocket. When the status first reports that a run has ended, the consumer logs it and keeps listening for late readings. Press Ctrl+C after the feed has drained. The shared instance is read-only and returns `403` for configuration and simulator control requests.

Import assignments from that same simulator with `ingest/bus_plans.py --sim-url`, using the same database and token environment variables. After capture, rebuild the analysis and export the evidence. Use the actual wall-clock capture boundaries with an explicit UTC offset.

```powershell
.\tools\export_run_results.ps1 -CaptureStart '<start ISO 8601>' -CaptureEnd '<end ISO 8601>'
```

The script exports capture coverage, ingestion rate, load audit, quality counts, bus and plan speeds, slowest plans and index measurements to `logs/transit_graded-results/`. Check `capture-coverage.csv` for pre-start status, the first and last assigned send times, and a finished snapshot with zero pending late readings. For a single-run capture, compare the capture-window total with the final simulator count. The file also shows how many readings could not be assigned to a run, and repeats both window totals on each run row. Check the receiver log for disconnects. These observations help assess coverage; the final status alone cannot prove that every reading arrived. Use the outputs to update the report and rerender its PDF.

## Troubleshooting

| Problem | Fix |
|---|---|
| Port 5433 or 8080 already in use | Set `DB_HOST_PORT` in `.env` to change the database host port, or change the simulator host port in `docker-compose.yml` |
| `/status` shows `activeBuses: 0` | The run has not started yet, or it has finished (`"finished": true`). The feed runs once; start it again with `curl -X POST localhost:8080/simulator/start -H 'content-type: application/json' -d '{}'`. Check `docker compose logs sim` |
| The database has no `mobilitydb` extension | The init script runs only on an empty volume. Run `docker compose down -v` and start again |
| Arabic text looks garbled | Use UTF-8 everywhere: `SET client_encoding = 'UTF8';` and `encoding="utf-8"` in Python |
