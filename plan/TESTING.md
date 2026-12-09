# Testing the Series X development build

This build contains NVIDIA sampler-cache changes, shared root signatures,
borrowed shader bytes during pipeline hashing, and optional phase-aware worker
limits. Gameplay performance and rendering correctness require your game files.

## Start here

1. Open `D:\GTA6\larp-amd-development\runtime\amd-4.6.1\launcher.cmd`.
2. Browse to your unpacked game directory and confirm **Xbox Series X**.
3. For your first comparison, turn frame generation **off**, keep the default
   output resolution and DLSS Balanced, and leave other options unchanged.
4. Start the game and allow shader/pipeline compilation to complete. New NVIDIA
   sampler cache identities intentionally stop reuse of older sampler-dependent
   pipeline blobs. A one-time pipeline rebuild is expected; deleting the original
   runtime's cache is unnecessary.
5. Test save/load, driving, dense streets, water/glass, vehicles/boats, cutscenes,
   map/pause and alt-tab. Restart at least twice with the warm cache. Look for
   black textures, square shadows, incorrect lighting, hangs or audio issues.
6. Then compare DLSS 2x and run a 60-minute session. F9 reports real and generated
   frame rates separately; F10 opens graphics settings.

No machine-wide driver setting was changed by this development work. The
previously identified NVIDIA 2048 MiB shader-heap profile remains a separate
elevated setup step. It applies to executable name `larp.exe`, including both
runtime copies, so record whether it has been applied when reporting results.

## Switches for comparisons

Edit the development runtime's **`development.ini`**, then restart:

```ini
root_signature_cache = on
worker_budget = balanced
pipeline_play_workers = auto
storage_play_workers = auto
```

- `root_signature_cache = off` restores per-pipeline root-signature creation.
- `worker_budget = off` restores the original scheduling policy.
- `auto` uses the detected logical processors divided by four, capped at eight
  workers per pool during gameplay, and never exceeds the configured pool size.
  With 32 available logical processors, that means eight pipeline workers and
  eight storage workers. Explicit values from 1 through 32 are also supported.
- With `pipeline_hold = drawn`, the existing smaller background-worker limit
  remains in effect. A foreground worker is reserved for urgent pipelines when
  more than one pipeline worker is active.
- Budgets apply when workers take their next job. In-flight compilation/read
  jobs finish normally. The full pools become eligible during explicit pipeline
  loading waits; this is not automatic detection of every possible loading screen.
- NVIDIA sampler ordering stays active in both switch configurations. For a
  comparison without that fix, use the preserved baseline runtime.

Change only one switch at a time. Keep separate logs/settings for each run.
Both switches off still retain the borrowed-byte improvement and NVIDIA fix;
this configuration is not identical to the original executable.

## Baseline and rollback

The unchanged release package is preserved at:

`D:\GTA6\larp-amd-development\baselines\release\amd-4.6.1`

It has its own launcher, data, cache and logs. Point its launcher at the same
read-only game directory if you want a release comparison. The modified build
also includes main-branch changes beyond release 4.6.1, so a release comparison
alone cannot attribute every difference to this optimization patch.

The original `D:\GTA6\larp-amd` and `D:\GTA6\runtime` remain separate. Never copy
experimental files into them. Do not swap executables while a runtime is open.

## What to send back

- Runtime `BUILD.txt`, `development.ini`, `options.ini`, and the settings file.
- GPU driver version, display resolution, FG on/off, shader-heap profile state,
  and whether each run was cold or warm.
- The same route's real FPS, frame-time behavior and memory usage; screenshots
  of any visual differences and the exact steps/time before a failure.
- `logs\play.log`, `logs\system.log`, and any crash log. Save copies **before**
  another launch overwrites them. Review diagnostic ZIPs before sharing.

Useful log messages include `static samplers: made first, in a fixed order
(NVIDIA)`, root-signature request/creation counts, `pipeline workers: gameplay
budget`, and `dstorage: worker budgets`. Unknown samplers deliberately receive
run-specific pipeline cache identities, so their pipelines may rebuild each run.

Automated build, unit and synthetic D3D12 checks are recorded in README.md in
this folder. They do not establish gameplay performance or long-session stability.
### Four-worker comparison on the i9-13900K

Use `series-x.cmd` in the development runtime for the balanced baseline and `series-x-four-workers.cmd` for a single run with at most four gameplay pipeline workers. Both use the same development executable, cache and saves. The alternate shortcut overrides the gameplay pipeline limit for that launch only. Keep Pipeline wait at Full in both runs and select the same 2560x1440 output, DLSS settings, scene and route. Repeat with the order reversed after warming the cache. Fewer concurrent compiles may leave more CPU time for frame preparation, but could increase waits for unfinished pipelines. Compare both the displayed-frame pacing and pipeline waits. Five-second FPS summaries alone cannot measure a true 1% low.
### Uncapped gameplay

The development launcher accepts `frame_pacing = uncap` in `development.ini`. Keep `frame_rate = default` in `options.ini` so the release launch script passes the development override through. The title receives a zero cap, the console mode list includes 120 Hz, and the host frame clock makes events available immediately. To restore the title's normal pacing, set `frame_pacing = title` and restart. Use real FPS in a light scene and compare elapsed mission time against a capped run when validating game speed.
