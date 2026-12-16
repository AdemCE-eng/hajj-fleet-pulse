# Local sample speed analysis

Run 1 has 1,892 bus trajectories across 57 plans. Speed could be measured on 1,479 trajectories across 56 plans. Each bus speed uses MobilityDB's time-weighted average. The plan average gives each bus with measurable speed equal weight. Distance excludes unobserved GPS gaps.

## Five slowest observed plans

All five belong to شركة أ. Use the full plan UUIDs in the query output to distinguish plans with the same office, type and pickup. The table gives the last eight UUID characters for readability. Dwell is expressed in summed bus-minutes. A dash indicates no observed interval for the category.

| Rank | Plan ID suffix | Office | Plan type | Pickup | Buses with speed | km/h | Observed bus-min | Parking | Pickup dwell | Entrance | Drop-off |
|---:|---|---:|---|---|---:|---:|---:|---:|---:|---:|---:|
| 1 | cd8a255e | 116 | تصعيد تروية | C-001 | 1 | 11.84 | 0.33 | — | — | — | — |
| 2 | 85f0b078 | 116 | تصعيد تروية | C-001 | 2 | 11.98 | 1.00 | — | — | 0.06 | — |
| 3 | 669f64f1 | 148 | تصعيد تروية | C-042 | 15 | 16.73 | 22.00 | — | — | — | — |
| 4 | e34d456a | 148 | افاضة | C-042 | 48 | 18.05 | 49.17 | 3.97 | 4.33 | 13.99 | — |
| 5 | 6e411702 | 148 | تصعيد تروية | C-042 | 15 | 19.15 | 13.67 | — | — | — | 1.34 |

The fourth-ranked plan spent about **14 observed bus-minutes at the entrance**, its largest measured zone dwell and roughly 28% of its observed bus-time. That makes the entrance the leading place to examine for this plan. The fifth-ranked plan had measurable dwell at drop-off. Coverage for the first two plans was only one or two buses, and the third plan had no observed zone intervals. The local sample cannot explain the cause of their low averages. Recompute this table on the full capture before drawing conclusions about congestion.
