# RTX 4090 / Series X optimization plan

Prepared 2026-12-09. Status: isolated workspace prepared; optimization implementation has not started.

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

## Deferred work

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
