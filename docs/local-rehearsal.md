# End-to-end capture rehearsal

The rehearsal used a separate Docker simulator on port 18082 and the `transit_rehearsal` database. It ran one plan, `b4133139-3040-4f1d-a77c-cd5de34d456a`, with 59 active bus trajectories, a 180× simulation rate and a one-second reporting configuration. The local test used the normal WebSocket receiver and started the simulator only after the receiver had subscribed.

| Check | Result |
|---|---|
| Status before start | Idle status captured before the run window opened |
| Simulator and database counts | 754 reports sent and 754 readings committed, all assigned to run 1 |
| End status | Finished state observed with zero pending delayed readings |
| Downstream results | 59 trajectories and all eight CSV exports generated |
| Shared-feed database | `transit_graded` still contained zero GPS readings |

The run was short enough that no periodic status poll fell during the active interval. That left those minutes without a trustworthy expected-row estimate. The rate report leaves those estimates blank while still counting actual arrivals. See the [capture coverage CSV](local-rehearsal-coverage.csv) for the measured start, end and row counts.
