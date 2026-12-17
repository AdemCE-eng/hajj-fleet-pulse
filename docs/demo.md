# Ten-minute project demo

The demo has two parts that alternate: the slides in [demo.pptx](demo.pptx) explain each stage, and a PowerShell terminal shows it running on the prepared local database. Keep the report ([report.pdf](report.pdf)), the ER diagram ([er-diagram.png](er-diagram.png)) and the terminal open. Run `docker compose ps` before presenting.

Open by stating that the instructor's shared simulator was not available, so the demo uses the local course simulator, the local capture and the fault-profile replay.

| Time | Slide | Show in the terminal | Explain |
|---|---|---|---|
| 0:00–0:40 | 1 to 2 | | The question the operations room asks, and the four stages we built. |
| 0:40–1:30 | 3 to 4 | | Follow one reading from the simulator through raw capture, quality checks and a MobilityDB trajectory to the analysis. Name the course concept behind each stage. |
| 1:30–3:00 | 5 | `docker compose ps`, simulator status, batch audit query | The batch row count, the transaction that commits a batch with its audit row, and what a reconnect can and cannot recover. |
| 3:00–4:00 | 6 | zone counts per role | How the bus ID reaches its plan, why an office number needs a company, and why many plans share one zone. |
| 4:00–5:30 | 7 to 8 | `SELECT * FROM dq.summary` if it has rows | Exact duplicates versus repeated device times, jump rejections against the fault log, one primary reason per reading, and the `lag` and `lead` rule. |
| 5:30–7:00 | 9 | one trajectory, then its zone visits | Simulated time, distance in metres, why a gap splits the track, and an observed entry time, exit time and dwell. |
| 7:00–8:15 | 10 | | The five slowest plans, the mean of measurable bus speeds, and why only the fourth plan's entrance dwell explains its speed. |
| 8:15–9:15 | 11 | | Composite B-tree and GiST against the sequential scan, why the speed filter gains nothing, and the cost of an index on writes. |
| 9:15–10:00 | 12 to 13 | | A replayable queue and event-time processing for a live deployment, and the status of the instructor's capture. |

## Terminal queries

Run these from the project root. Each query reads the prepared local data.

```powershell
docker compose ps
Invoke-RestMethod http://127.0.0.1:8080/status -NoProxy | Select-Object runs, running, activeBuses, speedFactor
docker compose exec -T db psql -U student -d transit -c "SELECT batch_id, loaded_at, row_count, first_st, last_st FROM raw.load_audit ORDER BY batch_id DESC LIMIT 3;"
docker compose exec -T db psql -U student -d transit -c "SELECT role, count(*) AS links, count(DISTINCT zone_id) AS zones FROM ref.plan_zone GROUP BY role ORDER BY role;"
docker compose exec -T db psql -U student -d transit -c "SELECT b_id, run_no, sample_count, numsequences(traj), round(length(traj)::numeric,1) AS metres FROM mob.bus_run WHERE b_id=100277 AND run_no=1;"
docker compose exec -T db psql -U student -d transit -c "SELECT b_id, role, enter_ts, exit_ts, dwell FROM mob.zone_visit WHERE role='entrance' AND dwell > interval '0' ORDER BY dwell DESC LIMIT 3;"
```

The clean local capture may have an empty `dq.summary`. The separate fault-profile replay results are in [the quality report](data-quality-report.md). The index results are in [the benchmark CSV](local-index-benchmark.csv).
