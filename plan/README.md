# RTX 4090 / Series X optimization plan

Prepared 2026-12-09. Status: **paused at the user's request**. Optimization implementation is present in the isolated development copy. The user authorized implementation without game files; gameplay and performance gates below remain deferred to user testing, not treated as passed.

## Implementation and handoff

- NVIDIA sampler ordering/cache identity: adapted from upstream PR 923, commit `dd862d625b38b9cfc63316296a6b4aae8f33c0bb`. Partial priming failures also use run-specific identities.
- Bytecode hashing: pipeline cache naming now borrows the owned translation bytes directly; temporary DXIL copies are removed.
- Root signatures: complete logical-layout keys, device separation, single-flight creation, bounded retention (4096 entries), retryable failures, and a runtime rollback switch. Serialization output remains unchanged.
- Worker budgets: shared startup/gameplay phase, configurable per-pool gameplay concurrency, full pools during explicit loading waits, retained parked workers, and original scheduling available with the switch off. The existing P-core placement is preserved.
- Deployment: `tools/deploy-development.ps1` installs the built executable/shaders into the development runtime only. `development.ini` switches are read after inherited variables are cleared by the package launcher.
- Baseline: the unchanged release runtime was copied to `D:\GTA6\larp-amd-development\baselines\release\amd-4.6.1` before deployment.
- User test instructions: [TESTING.md](TESTING.md).

### Checkpoint at pause

- Workspace/test compilation passed with Rust 1.98.1 MSVC.
- Release executable built and deployed, with matching replacement shaders, only into the development runtime.
- Full release library suite: **325 passed, 21 ignored** across 10 suites.
- Two explicitly selected synthetic hardware tests passed on this machine: cached root-signature creation/serialization and NVIDIA sampler priming/cache identities. They use no game files and do not establish rendering correctness in the game.
- Development tuning parser checks passed for defaults, rollback switches, explicit worker counts and invalid settings.
- Original source remained clean at `8515607`; the original executable retained SHA256 `E7AB16BAD00FA1D0FF2BF1DBC822E602428E3FDBC313C6C684C4C787F8324130`.
- No build/test process was running when the user requested the pause. No gameplay or FPS improvement is claimed.
- Existing upstream translation-manifest/source-key and unused-code warnings remain. The corpus-dependent manifest check requires local game-derived inputs; it was not run.

### Resume checklist

1. Read this checkpoint and check the development branch for any user changes.
2. The deployed executable currently reports `amd-4.6.1-55-g0efe66a-dirty`, the identity captured during compilation. A final descriptive build label was planned but not built before the pause. The build helper now supports `-Version series-x-dev-1`.
3. If finishing the handoff, run that named release build, redeploy with `tools/deploy-development.ps1`, and verify the executable/version and refreshed BUILD.txt source metadata. The deployed code already includes the optimization changes; the outstanding step is final build identification/handoff verification.
4. Keep all work inside the development copy. Gameplay, repeated-launch visual checks, frame-time comparisons and soak testing remain for the user when game files are available.

## Workspace

```text
D:\GTA6\larp-amd-development\
  repo\                       Independent Git clone, including history
    AGENTS.md                 Development boundaries and Git workflow
    plan\README.md            This plan
    tools\build-local.ps1     Explicit-MSVC build helper
    target\                   Future development build artifacts
  runtime\amd-4.6.1\           Independent copy of the complete runtime
    launcher.cmd              Development launcher
    series-x.cmd              Development Series X launch
    bin\larp.exe              Initially the unchanged 4.6.1 release executable
    bin\shader-replace\       Initially the release replacement shaders
    data\                     Development settings and future saves
    cache\                    Development cache
    logs\                     Development run logs
  downloads\                  Independent copy of the release archive
```

Original source: `D:\GTA6\larp-amd`. Original runtime: `D:\GTA6\runtime\amd-4.6.1`. Leave both unchanged. The new Git clone does not share hard-linked Git objects with the original. Runtime files were copied independently. Future binaries, caches, settings, saves and logs belong to this development workspace.

Branch: `development/optimization-workspace`. Origin: the user's fork. Source starting point: setup commit `8515607eecfe5843ee6402da23b8e3da038b02ee`, based on upstream main `6b5c936a56d376f6b3d24225be9cd855eae73b5a`. The packaged runtime is release `amd-4.6.1`, commit `42f2cf5`. Treat these as different builds when comparing results.

Hardware: i9-13900K, RTX 4090 24 GB, approximately 64 GB RAM, Windows, NVIDIA driver 621.01 as observed during setup. Target: **Xbox Series X**, full texture detail, DLSS, Reflex. Record the actual driver and settings again before measuring.

## Stage 0: baseline and measurement

Before implementation:

1. Select the unpacked game directory using the development launcher. Game assets may be shared read-only, but development output must remain in this workspace.
2. Verify the NVIDIA shader-heap profile is 2048 MiB. The original setup attempt failed with `NvAPI_DRS_SetSetting (-137)` and was not applied. An elevated driver-profile change affects `larp.exe` globally, including both runtimes; defer that step if the original environment must remain completely unchanged.
3. Record executable/game identity, driver, CPU/GPU, settings, cache state and display resolution in a local manifest outside Git.
4. Establish both the unchanged packaged-release baseline and an unchanged main-source baseline in the development runtime before measuring modified builds. Preserve snapshots of the local binaries/settings and use separate cache copies.
5. Disable frame generation for initial measurements. Use three comparable warm runs, a cold startup, repeated launches and a 60-minute soak. Test driving, dense areas, vehicles/boats, water/glass, map/pause, cutscenes/audio, alt-tab and save/load.
6. Record real FPS, median/p95/p99 frame times, startup duration, pipeline waits, process commit, VRAM use, crashes and visual differences. Capture Tracy traces when diagnosing a bottleneck.

Gate: reliable reproduction and repeatable baseline. Do not claim a performance gain from source inspection alone.

## Stage 1: validate NVIDIA sampler/cache correctness

Priority: correctness prerequisite for cache optimizations.

- Lead: upstream PR 923, `https://github.com/iceboerg00/larp-amd/pull/923`; recheck status and inspect the diff before using it.
- Reproduce first-, second- and third-launch behavior on the 4090 with the same cache and scene. Inspect shadow blocks, vehicle/boat lighting and black textures.
- If reproduced, evaluate deterministic static-sampler creation and sampler-aware cache identities in a separate commit.
- Preserve visibility, ordering and binding semantics. Invalidate incompatible pipeline cache entries explicitly.
- Validate on the 4090; the external report's different GPU does not establish compatibility here.

Gate: repeat launches render correctly, cache identities are stable, relevant GPU tests pass and no new errors appear.

## Stage 2: eliminate temporary DXIL copies

Priority: smallest, clearest optimization candidate.

- Location: `crates/larp-gpu/src/pipeline/host.rs`, `code_bytes()` and pipeline-name calls.
- Current behavior: copy bytecode into temporary vectors, then borrow those vectors to compute a cache key.
- Proposed behavior: hash borrowed slices of the existing owned shader byte buffers. Use safe borrowing where practical; do not return references whose lifetime outlasts the owning translation.
- Preserve byte-for-byte cache-key output, absent-stage handling and geometry-stage behavior.
- Measure allocation count/bytes and pipeline-setup time; distinguish cold creation from warm gameplay.

Gate: identical keys for equivalent inputs, relevant tests pass, allocations decrease and measured performance does not regress.

## Stage 3: reuse identical root signatures

Priority: reduce repeated serialization and driver-object creation.

- Location: `crates/larp-gpu/src/pipeline/host.rs`, `root_signature()` and its callers.
- First measure the number of root-signature requests versus unique layouts and time spent serializing/creating them.
- Add a device-scoped cache keyed by the complete logical description: parameter kinds, ranges, flags, visibility, sampler definitions and compute/graphics distinctions. Do not hash pointer addresses or uninitialized structure padding.
- Coalesce concurrent creation of the same layout without holding a global cache lock across driver calls. Include collision-safe equality and explicit failure behavior.
- Coordinate with Stage 1: reuse must not silently alter NVIDIA sampler numbering/cache compatibility.

Gate: identical layouts share objects, distinct layouts remain distinct, concurrent creation is correct, and startup or pipeline waits improve beyond normal run variance.

## Stage 4: coordinate worker budgets

Priority: investigate CPU contention and frame-time spikes.

- Locations: `crates/larp-gpu/src/pipeline/make.rs` and `crates/larp-hle/src/modules/dstorage.rs`.
- Pipeline and storage pools independently scale from logical processor count. The packaged maximum-compilation setting can produce 32 pipeline workers alongside 32 storage workers; this is potential concurrency, not evidence that all are busy.
- Existing code already selects faster cores for title/frame threads. Preserve that behavior until measurements justify an alternative.
- Benchmark explicit worker counts first. Compare startup compilation and active gameplay separately, with otherwise identical settings.
- If traces show contention, implement distinct startup/gameplay budgets and prioritize pipelines blocking a frame. Prefer configurable policy to hard-coded masks or a 13900K-specific special case.
- Treat storage/decompression, audio and driver activity as part of the same CPU workload. Avoid starvation from forcing all background work onto E-cores.

Gate: improved p95/p99 frame times or startup throughput without slower streaming, audio issues or longer critical pipeline waits.

## Development launcher changes proposed from gameplay logs

The first deliverable is a run summary and a repeatable pipeline-wait comparison. The release recorded waits of up to 1.15 seconds for non-lasting graphics pipelines with the wait set to full. At 2560x1440 the truck scene later produced 28.4 game FPS and 56.8 displayed FPS with DLSS 2x. These measurements describe different symptoms and need different success criteria.

1. **Show what actually ran.** Extend the development copy of the existing launcher GUI through a versioned change installed by `tools/deploy-development.ps1`. Capture each run outside Git with its build identity and effective settings. Read the startup resolution from `play.log`, label any pending next-start resolution separately, and read frame output from `play.log.err` during play. The launcher merges stderr into `play.log` on exit. Handle that transition without counting samples twice. Show timestamped game FPS, displayed FPS and the longest logged pipeline wait. Mark intervals with missing data as unavailable. Validate parsing against both recorded resolutions, then launch twice through the development GUI and verify each run retains its own summary.
2. **Test the existing 8 ms control first.** Reuse **Problems → Pipeline wait** and its existing `options.ini` key. At 2560x1440, compare full and 8 ms on the same route with the same build, DLSS settings, worker budget and comparable starting caches. Repeat in reverse order to check cache warming. Count long waits and visible hitches, compare displayed-frame pacing, and inspect for missing draws when a pipeline finishes late. Keep 8 ms as an opt-in choice until repeated runs show a worthwhile tradeoff.
3. **Investigate sustained low FPS separately.** Expose the existing `development.ini` gameplay worker budget in the GUI through the existing tuning script. Compare balanced and off at a fixed pipeline wait. Record real FPS, draw count and CPU/GPU timing for the same scene. Record system commit headroom and game private bytes alongside them. Require a repeatable improvement in real frame times before changing a default.
4. **Keep ultrawide in the visual checks.** Compare the same deck railing and shirt-shadow edge at 2560x1440 and 5120x1440. Hold the camera and lighting steady while toggling frame generation separately. The block pattern appeared at 16:9 and became less visible after moving. Record scene and camera position with each capture before attributing it to a launcher setting.

## Deferred work

### Visual bug report: pixelated lighting with forced ultrawide (2026-12-09)

- Consider 5120x1440 (32:9) as a future optimization target for lighting quality and frame rate. The user is happy to switch to 2560x1440 (16:9) for the comparison. Repeat the same scene and camera position with the same DLSS, frame generation and pipeline wait settings. Compare the door and wall lighting and the real frame rate. Any difference will reflect the combined change in pixel count and aspect ratio.
- User reports forcing **5440x1440** ultrawide and seeing pixelated lighting. The attached indoor scene shows coarse, block-shaped shading on the blue door and speckled lighting across the door, adjacent walls, and character. This is a reported rendering defect; its cause is unconfirmed.
- The original release runtime's settings file read when recording this report says **5120x1440**, DLSS Balanced, DLSS 2x frame generation, Reflex on, and full texture detail. Preserve the user's reported 5440x1440 separately: the effective output and internal rendering resolutions at screenshot time have not been verified.
- Session context: original runtime `D:\GTA6\runtime\amd-4.6.1`, packaged release `amd-4.6.1` / `42f2cf5`, RTX 4090. The NVIDIA shader-heap profile was verified at 2048 MiB before this launch. This is not yet a reproduction on the development executable or evidence of a regression from its optimizations.
- Local evidence is preserved outside Git at `D:\GTA6\larp-amd-development\captures\2026-12-09-ultrawide-lighting\lighting.png`, with `reported-session-settings.ini` copied at report time. That settings snapshot is not proof of the active resolution at screenshot time.
- On resuming visual validation, reproduce the same scene and camera in the release baseline and development build; confirm actual output dimensions, then compare console-default output against forced ultrawide. Isolate DLSS upscaling and frame generation one at a time. Inspect lighting/render-target dimensions and sampling only after these comparisons establish the trigger. No fix or causal attribution is claimed, and this note does not resume the paused implementation.

### Live release diagnostics before the resolution restart (2026-12-09)

- The current release process's startup log confirms **5120x1440**, including 15/15 Hor+ patch sites. Its later settings message explicitly defers **2560x1440** until the next start. Do not label these observations as the 2560x1440 comparison.
- Gameplay logs show roughly 18-24 real FPS and 35-44 FPS with DLSS 2x. Pipeline waits of 530-766 ms establish individual hitches; overlapping wait entries must not be added together or treated as a complete explanation of sustained low FPS.
- A three-second sample found three game threads each near one logical core's full capacity, with another near 87%. CPU contention or submission overhead is a lead; thread stacks and detailed frame timing are needed for attribution. Sampled GPU use of 75-90%, approximately 55-56 C and about 18 GiB VRAM use does not establish a CPU-only bottleneck.
- System committed memory reached about 99% of its limit while about 24 GiB of physical RAM remained available. The system-managed page file was about 10 GiB allocated but only 230 MiB used. This is low allocation headroom, not proof of heavy pagefile thrashing. Game private commit grew from roughly 26 GiB after world entry to 33 GiB, then fell to around 31.7 GiB; a leak is not established. Other sizable allocations included a ComfyUI-related Python process, CorsairCpuIdService and lghub_agent; none were stopped.
- Local logs, telemetry, process-memory snapshot and findings are saved outside Git at `D:\GTA6\diagnostics\live-investigation-20261209-0820`. No settings were changed. Next measurement is the same scene after an actual 2560x1440 restart, distinguishing warm gameplay from first-use pipeline compilation. Development implementation remains paused.

- Expand RAM/PSO retention only if first-use stalls remain and measured commit headroom supports it. Current code already retains previously drawn pipelines.
- Consider local CPU-specific compiler tuning only after profiling shows meaningful layer CPU cost. Keep portable builds as the default and separate generated artifacts.
- GPU shader rewrites, relaxed synchronization and copy-queue changes require evidence from traces and image validation. The existing implementation already has asynchronous copies and batching.

## Build, deployment and validation

From `D:\GTA6\larp-amd-development\repo`:

```powershell
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-local.ps1
rtk cargo +1.98.1-x86_64-pc-windows-msvc test --locked --release --workspace --lib
```

Build outputs stay in this clone's `target\`. When implementing a stage, deploy its executable and matching compiled replacement shaders only into the development runtime. Preserve the development baseline snapshot first. Never copy into the original runtime.

The packaged launcher clears inherited `LARP_*` variables. Use supported `options.ini` settings or a development-only launch script with explicit paths for experiments requiring other switches. Do not assume variables in the parent shell survive `series-x.cmd`.

The earlier original-source validation reported 316 tests passed, 19 ignored. Those are historical results, not tests of this copy or future modifications. Rebuild and run the relevant checks when implementation begins. Resolve the upstream shader-manifest/source-key warnings before distributing a modified release; the corpus-based manifest check needs local derived input outside Git.

Make one focused commit per completed stage and push to origin immediately. Record results and remaining limitations here. A passing unit test suite does not replace gameplay, warm-cache restart or soak validation.
