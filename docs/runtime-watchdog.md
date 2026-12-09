# Capture a crash or frame-rate drop

Run from the source checkout:

```powershell
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\watch-runtime.ps1 -Background
```

The default target is `D:\GTA6\runtime\amd-4.6.1`. Override it with `-RuntimeDirectory` if needed. The command prints the background process ID and capture folder under `D:\GTA6\diagnostics`. It watches for six hours, including game restarts. Set `-DurationSeconds` to change that limit. To stop early, create an empty file named `STOP` in the printed capture folder. It does not restart the game or change graphics, driver, input, or launch settings.

Each capture contains:

- `before-watch`: copies of the logs and configuration present when monitoring started.
- `run-<pid>-<start time>`: refreshed copies of runtime logs, crash history, build label, and configuration for each observed game process. Saves and game assets are excluded.
- `process-events.jsonl`: observed process starts and exits, with exit codes when available. An exit can also be a normal quit.
- `process-samples.jsonl`: CPU use, memory, threads, and handles. CPU percentage uses one logical core as 100%, so multithreaded use can exceed 100%.
- `system-samples.jsonl`: total CPU use, memory and commit pressure, page input, disk throughput, and disk queue.
- `gpu-samples.jsonl`: NVIDIA GPU load, VRAM use, temperature, power, clocks, and performance state while the game is running. Requires an available `nvidia-smi.exe`; other GPU vendors still get the remaining captures.
- `windows-events.jsonl`: recent system warnings/errors and application crash/hang events, deduplicated by event record ID.
- `status.json`: current state and heartbeat; `errors.jsonl` and `worker.stderr.txt` record collection failures if any.

Resource sampling and snapshots happen approximately every five seconds plus collection time. Correlate their UTC timestamps with the runtime's own FPS, frame-generation pacing, and pipeline-wait lines in `play.log`. This is coarse resource sampling, not per-frame ETW capture; it cannot identify every short hitch. A process that starts and exits between samples may be missed. Copies of actively written logs are best-effort, and the latest snapshot may omit final buffered output after an abrupt power loss or forced stop. Keep the watchdog running briefly after a crash so it captures the final logs and Windows events.

Captures can include local paths and Windows event messages. They remain outside the repository and are not uploaded by the script.
