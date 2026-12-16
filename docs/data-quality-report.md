# GPS data quality report

## Local fault-profile check

The course simulator used `simulator/config.example.json` with seed 2901. Its engine advanced in 250 ms ticks for 180 seconds, then drained its pending queue. The check fed the engine's emitted positions directly to the raw loader, ran the production SQL transform and rolled back the test transaction. It checks the quality rules on simulated records. The instructor's shared feed remains a separate run.

Of **53,687 emitted readings**, **52,051 were accepted** and **1,636 were rejected**. Every emitted reading had one outcome.

| Injected fault | Logged keys | Observable keys | Matched rejection reason |
|---|---:|---:|---:|
| Exact duplicate | 549 | 549 | 546 |
| Out of order | 551 | 551 | 515 |
| Late arrival | 105 | 105 | 103 |
| GPS jump | 122 | 121 | 103 |
| Missing field | 105 | 104 | 104 |
| Zero coordinates | 54 | 54 | 54 |
| Unknown bus ID | 63 | 63 | 62 |
| Clock skew, counted by bus | 5 | 5 | 5 |

Matches use the bus ID and device timestamp, with the emitted replacement ID for unknown buses. A duplicate is observable only when at least two readings share that key. The clock fault is logged once per bus, so its row counts buses with a clock-skew rejection. The SQL assigns one primary reason to each rejected reading. The table therefore measures reason agreement and its rows can overlap. The simulator also logged **27 dropouts**, which suppress readings before they reach the loader.

## Interpretation

- **Ordering.** Of the 551 readings delayed by the out-of-order injector, 515 violated device-time order and received that reason. Another five had a different rejection reason. The remaining 31 passed because the rule checks the order actually observed.
- **Location.** Of 121 observable GPS jumps, 103 were tagged as jumps, three were rejected for arrival order, and 15 passed. The jump rule requires neighbors on both sides and a plausible segment between them. It can miss jumps at the ends of a track or during consecutive bad readings.
- **Timing.** The rule identified all five clock-skewed buses. Persistent transport delay can resemble a slow clock, so the clock rule uses repeated observations and its result is an inference.

Run `SELECT * FROM dq.summary ORDER BY ingest_hour, reason;` for rejection counts by database ingestion hour.
