# Ten-minute project demo

Use the prepared local database for the demo. Keep the report, ER diagram, and a PowerShell terminal open. Run `docker compose ps` before presenting. Open by stating that the shared simulator access details were unavailable when the submission was prepared. The demo uses local data and the fault-profile replay.

| Time | Show | Explain |
|---|---|---|
| 0:00–1:00 | Architecture on report page 1 | Follow a reading from the simulator through raw capture, quality checks, a MobilityDB trajectory and the analysis. |
| 1:00–2:30 | Simulator status and batch audit | Point out the device and server timestamps, the batch row count, the transaction, and what reconnect can recover. |
| 2:30–4:00 | ER diagram and zone counts | Show how the bus ID reaches the assigned plan. Explain why an office number needs a company and why multiple plans share a zone. |
| 4:00–5:30 | Quality table on report page 2 | Explain exact duplicates versus repeated device times. Compare GPS-jump rejections with the fault log. Mention that a reading can match multiple faults and receives one primary reason. |
| 5:30–7:00 | One trajectory and its zone visits | Explain the wall-to-simulated time conversion, distance in metres, and why a gap splits the track. Show an observed entry time, exit time and dwell. |
| 7:00–8:15 | Five slowest plans on report page 3 | Explain the mean of measurable bus speeds and why the fourth plan’s entrance is worth examining. Use the first plan’s single bus to explain sample coverage. |
| 8:15–9:30 | Index comparison on report page 4 | Compare the composite B-tree and GiST plans with the sequential scan for the broad speed filter. Explain how index maintenance affects writes. |
| 9:30–10:00 | Reflection and close | Explain how a replayable stream and event-time processing would change a live deployment. State the status of the instructor’s capture. |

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
