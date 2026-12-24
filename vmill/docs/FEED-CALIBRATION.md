# VMill feed calibration

At 100% override, for a straight move with constant feed:

`seconds = physical distance in mm / feed in mm per minute * 60`

| Physical distance | F600 | F3000 | F6000 | F10000 | F24000 |
|---|---:|---:|---:|---:|---:|
| 100 mm | 10 s | 2 s | 1 s | 0.6 s | 0.25 s |
| 500 mm | 50 s | 10 s | 5 s | 3 s | 1.25 s |

100% uses those times; 200% halves them; 50% doubles them. Effective feed is
limited by the native maximum. A native maximum of 10,000 mm/min must not be
calibrated using the F24000 column. APT MMPR uses feed/revolution times spindle
RPM: 0.2 mm/rev at 3,000 RPM gives 600 mm/min. CSS changes RPM with diameter,
so use constant RPM for the first calibration.

## Automated checks

- `cargo test -p vmill-controller --test feed_calibration -- --nocapture`
  tests 100 and 500 programmed millimetres at all five feeds, for Z at scale 1
  and X at diameter scale 0.5. Controller moving time matches within one 20 ms
  sample. Total report time includes 60?80 ms of interpreter/block overhead;
  it must not be confused with the duration of the moving segment.
- `cargo test -p vmill-desktop native_apt_known_distance_feed_calibration`
  checks the APT timing path at the same ten distance/feed combinations, for
  both mm/min and equivalent mm/rev at 3,000 RPM (20 cases).
- `node --test qa/playback.test.mjs` verifies wall-time retention, dense
  boundaries, override and the elapsed-versus-expected playback measurement.

The controller CSV is at `qa/feed-calibration-results.csv`. To regenerate it,
set `VMILL_FEED_CALIBRATION_CSV` to that file before running the controller test.
These are numerical timing checks, not a measured desktop rendering benchmark.

## Check the running app

Use a virtual test with sufficient axis travel, no cutting contact, constant
feed and 100% override. Start the measurement after initial positioning; do
not include Reset, turret indexing or preparation. A Z move has no diameter
scaling. For X in diameter mode, X100 is only 50 mm of physical movement.
Do not issue the example movement to a physical machine.

After playback finishes (or is paused), expand the existing **Diagnostics**
section. **Timing** shows expected active playback seconds, actual elapsed
seconds and their ratio. Near 100% means playback kept pace; 80% means it took
1.25 times the expected wall time. Pauses and initial positioning are excluded.
Changing speed starts a new measurement segment. Repeat with collisions and
normal rendering settings enabled to measure their cost separately.

No arbitrary speed correction factor is applied. Any persistent difference
should be traced to motion processing, rendering or collision throughput.
Acceleration, controller look-ahead and PLC/tool-change timing are not part
of this constant-speed calibration.

## Program time, override and starting position

The controller header shows nominal program time, the target duration at the selected override, and measured active elapsed playback time. Program timestamps stay unchanged when changing override; wall time changes. For 7.14 s of program time, 200% targets 3.57 s and 1000% targets 0.714 s. Actual elapsed can be longer if rendering, IPC or collision checks cannot keep up.

The screenshot program `G21 G90 G94 / G1 Z150 F6000 / G1 Z250 F6000 / M30`, starting at Z757 with zero work offset, travels 607 + 100 = 707 mm. Its nominal travel is 7.07 s; the sampled report is 7.14 s including interpreter overhead. It is not a single 100 mm test. Use the actual starting position and configured G54 offset when calculating travel.

A fresh generic NC cycle now initializes its preview from the live bound machine axes. Start no longer first returns to the saved preview start. Reset and timeline seek remain explicit positioning actions; a paused cycle resumes at its interpolated position. Native APT retains its documented setup/retract/index/approach sequence.

Redundant generic NC samples at constant velocity within the same block/state are compacted before playback. Corners, feed/tool/WCS changes, dwells and endpoints remain. This reduces IPC overhead without relaxing Rust motion limits or collision spacing. Native APT frames are unchanged.
