# Research and development starting brief

Prepared 2026-12-09. Primary target: **Xbox Series X mode on Windows, RTX 4090 24 GB, i9-13900K, 64 GB RAM**. Establish a repeatable baseline before changing compatibility or rendering code.

## What this project does

The layer loads Xbox Series x86-64 PE code into a Windows process, supplies console APIs, translates GPU work and shaders to host D3D12, and applies title-specific hooks. The CPU instruction set is already x86-64. This is not a generic promise of compatibility with every Xbox game: `larp-game` currently identifies one executable hash as "Xbox Series master", and substantial code is title/build-specific.

| Area | Read first | Research role |
| --- | --- | --- |
| CLI and launch orchestration | `apps/larp/src/main.rs`, `run.rs`, `hooks.rs` | Inspect, census, translate, map/bind and execute; place title hooks |
| PE loading | `crates/larp-pe`, `crates/larp-loader` | Parse images, map prepared copies, resolve imports/TLS/unwind metadata |
| Console API behavior | `crates/larp-hle/src/modules` | Files/storage, kernel/memory, audio/input, D3D12.X and runtime services |
| Graphics/resources | `crates/larp-gpu/src` | Host D3D12, descriptors, sparse memory, copies/queues/fences, PSOs, RT |
| Shader translator | `crates/larp-shader/src/{gfx10,ir,emit}` | Decode console GPU code, build IR, emit host shaders and interfaces |
| Replacement shaders | `shaders/replace`, `apps/larp/build.rs` | Compile HLSL with SDK DXC; binding/interface compatibility is mandatory |
| Title identity/settings | `crates/larp-game` | Build hashes, offsets/signatures, prompts, render size and settings |
| Data conversion | `crates/larp-formats`, `crates/larp-pipeline` | Tiling/codecs and content-addressed offline conversions |
| Profiling/policy | `crates/larp-tracy`, `crates/larp-core` | Tracy zones; configuration and game-derived-data separation |

The known executable BLAKE3 is `b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93`. Identify the supplied executable before assuming any fixed offsets apply.

## Readiness and limits

- The full 4.6.1 runtime is installed separately from source. Its original ZIP matches GitHub's SHA-256; executable version and CLI work. Release commit: `42f2cf5`; requested main source: merge `6b5c936a56d376f6b3d24225be9cd855eae73b5a` (`amd-4.6.1-53-g6b5c936`). Main contains development changes beyond the packaged release; compare them as separate builds.
- Series X and the NVIDIA preset are saved. The optional game-folder validator and explicit-MSVC build helper are in `tools/`.
- Game-directory selection and an elevated NVIDIA 2048 MiB profile application are pending. No gameplay, shader compilation time, image correctness, FPS, stability or save/load claims have been validated on this machine yet.
- Compilation and existing test results are recorded in the final validation section below.

## Gate 1: identify inputs and capture a release baseline

1. Validate the executable, RPF layout and graphics database; record build identity with `larp.exe inspect <exe> --imports`. Use `census <game-folder> --missing` to enumerate the imported surface where helpful. These commands do not establish playability.
2. Confirm the driver profile reports 2048 MiB; record Windows, driver, hardware, settings, binary/source versions, game hash, display resolution and cache state in a local run manifest outside Git.
3. Back up saves. Run first with no mods and frame generation off, Series X, default resolution, DLSS Balanced, default streaming budget and GPU crash data on. Record cold-start compilation time separately from warm starts.
4. Repeat a short fixed route and scenarios: load/save, walking/driving, dense streets, water/glass, map/pause, cutscene/audio, alt-tab and a restart with warm cache. Archive each run's logs immediately. Make at least three comparable warm runs and a 60-minute stability run.

Exit criterion: reproducible input/build identity, working save/load, a complete scenario checklist and timing/memory/crash evidence. A failure becomes a minimal reproduction before performance tuning.

## Gate 2: investigate the highest-value risks on this PC

| Priority | Question | Controlled comparison and evidence |
| --- | --- | --- |
| 1 | Do warm cached pipelines alter sampler behavior on NVIDIA? | Compare first/second/third launch using identical scene/settings; inspect vehicles, boats, textures and square shadows. Review [PR 923](https://github.com/iceboerg00/larp-amd/pull/923) before reproducing its fixed-order sampler experiment on a separate branch/cache. Its reported RTX 5060 Ti results do not prove a 4090 fix. |
| 2 | What are real performance and frame-generation overhead? | Compare FG off and DLSS 2x, then Balanced/Quality one change at a time. Record real FPS, displayed FPS, median/p95/p99 frame time, memory trend and visual artifacts. Keep game cap/output fixed and caches warm. |
| 3 | Does hybrid-core placement affect stutter? | Compare `cpu_cores = fast` versus `free` on the 13900K; hold other options fixed. Use Tracy for time spent in title work, pipeline creation, queue waits and copying before proposing scheduler changes. |
| 4 | Is memory bounded during extended play? | Track process commit, working set, VRAM budget/use and pipeline counts over the same 60-minute route; separate title streaming from descriptor/pipeline retention growth. Keep `LARP_KEEP_GRAPHICS_PIPELINES` off initially. |
| 5 | Are input modes coherent? | Test controller and Darner bindings separately, capture/release, prompts and non-US keyboard layouts. Compare current behavior with [issue 946](https://github.com/iceboerg00/larp-amd/issues/946) and pending input changes before designing a port. |

Recent reports are leads, not confirmed root causes: [issue 931](https://github.com/iceboerg00/larp-amd/issues/931) describes frame-generation stutter on an RX 9070 XT; [issue 932](https://github.com/iceboerg00/larp-amd/issues/932) describes 20–25 minute crashes on an RX 9060 XT. They justify frame-time and soak measurements, but do not justify AMD-specific changes on this NVIDIA PC. Recheck open/merged status before acting; this snapshot will age.

## Gate 3: choose and implement one measured improvement

Choose a bug with a reliable reproduction or a bottleneck with a trace. Keep a release comparison and an isolated development runtime; change one subsystem at a time. Require a source explanation, a targeted existing or new regression test where meaningful, before/after captures/traces and a rollback. For shader work, retain the binding interface and use the translator's validation/pipeline tools on the relevant local shader input; keep derived shader dumps out of Git.

Start with the relevant crate tests. For shared renderer changes, build the release and diagnostics variants and repeat the gameplay scenario plus warm-cache restart and soak run. For audio concurrency changes, `tools/audio-tests/README.md` explicitly requires ThreadSanitizer on a supported Linux/macOS target; a passing ordinary Windows test run does not establish race freedom. Broader AMD support needs actual RDNA 2/3/4 hardware or testers; a 4090 result cannot validate those driver paths.

Expected deliverable for a development task: one focused commit/branch, measured results, regression coverage and a clear statement of remaining platform limits. Push completed work to the user's fork. Do not automatically merge external pull requests or publish game-derived evidence.

## Tooling and experiment rules

- `tools/build-local.ps1 -Profile diag` enables diagnostics; `-Profile tracy` enables the existing Tracy client. Tracy listens on loopback port 8086 by default; `TRACY_PORT` changes it. `LARP_TRACY_FINE=1` enables fine zones; `LARP_TRACY_WAIT=<seconds>` permits attaching before startup.
- `larp.exe translate <local-shader-input> --validate --pipelines --list` exercises translation/host validation; select narrow inputs to avoid an unintended full-title scan.
- `LARP_LOG_PIPELINE_COMPILE=<outside-repo-log-path>` plus a single pipeline worker can identify a failing shader/pipeline; this is a diagnostic run, not a performance baseline.
- The packaged `bin\launch.ps1` **clears inherited `LARP_*` variables**. For experiments that use switches not in `options.ini`, use a dedicated direct-launch script with explicit cache/data/DLSS/FSR/shader paths, or modify only a copied experimental launcher. Setting variables in the parent shell and then invoking `series-x.cmd` will not preserve them.
- Track cold and warm caches separately. Archive rather than overwrite baseline logs/settings; do not erase the working cache reflexively after every build. Follow a change's cache-key behavior/release guidance.
- No game files, prepared images, caches, proprietary DLLs or diagnostic dumps belong in the source repository. Local benchmark manifests and save backups stay outside it too.

## Setup validation

The setup script has been run successfully twice against the verified installed package, preserving its seeded settings; no game path was supplied. Release `--version`, `run --help`, and read-only `nv-profile` work. The NVIDIA profile write was attempted and remains pending elevation.

`cargo build --locked --release -p larp` passed with Rust 1.98.1/MSVC, including replacement-shader compilation. `cargo test --locked --release --workspace --lib` passed: **316 passed, 19 ignored, 10 suites**. Ignored tests were not executed; some depend on local shader/game corpora. Diagnostics/Tracy variants and gameplay remain unvalidated.

The unchanged upstream source emits warnings about a translation manifest that does not match the shader sources/cache implementation, plus unused code/imports. The cache falls back to source-based keys. Before distributing a modified release, run the documented `larp-gpu` shader-manifest check with a local corpus and resolve cache-key/revision expectations; a successful source build does not certify its manifest. No upstream runtime code was changed during setup.
