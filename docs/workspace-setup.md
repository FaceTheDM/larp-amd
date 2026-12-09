# Series X workspace: setup and use

Prepared 2026-12-09 for Windows, Core i9-13900K, RTX 4090 (24 GB), approximately 64 GB RAM, NVIDIA driver 621.01. This fork also works on NVIDIA; its name does not mean an AMD card is required.

## Installed layout

```text
D:\GTA6\
  larp-amd\                  Git checkout; source and documentation only
  downloads\
    larp-amd-4.6.1.zip        Original release archive, SHA-256 verified
  runtime\amd-4.6.1\         Complete packaged runtime; launch from here
    launcher.cmd             GUI
    series-x.cmd             Direct Series X launch
    configure.cmd            Game-folder picker
    launcher.ini             x (Series X)
    options.ini              Runtime and troubleshooting switches
    bindings.ini             Darner mouse/keyboard bindings
    bin\                     Runtime, DLLs, replacement shaders and launch scripts
    data\7952987A\            Settings and, after gameplay, saves
    cache\                   Generated caches, initially empty
    logs\                    Run logs, initially empty
```

The installed release is tag `amd-4.6.1`, commit `42f2cf5a39d9f712c6630bd1c325e83c983eee89`, published December 8, 2026. The requested **main** source checkout is merge commit `6b5c936a56d376f6b3d24225be9cd855eae73b5a`; its `git describe` is `amd-4.6.1-53-g6b5c936`. It contains development changes beyond the packaged release. Keep the package as the gameplay baseline and treat rebuilt main as an experiment. The archive's published SHA-256 is:

```text
6038e5e303c7c490bf4d4977410b5cc571e04837583ec04da2988203399d797d
```

Source: [4.6.1 release and change notes](https://github.com/iceboerg00/larp-amd/releases/tag/amd-4.6.1). The source checkout contains no game files. Keep game files, derived data, saves, captures and logs outside this checkout; the runtime enforces this separation with `.larp-root`.

## Finish the two machine-specific steps

1. Supply your unpacked game directory. It must contain `game_scarlett_master.exe`, its `.rpf` archives (including `appdata0.rpf`, `common.rpf`, `levels.rpf`), and `data\ttdb\graphics\ttdb_graphics.ttpf`. The documented graphics database size is 34,411,776 bytes. A console disc, account login or source checkout alone is not this input. No game files are included or downloaded by this setup.
2. Apply NVIDIA's shader-heap setting from **PowerShell opened as Administrator**:

   ```powershell
   & 'D:\GTA6\runtime\amd-4.6.1\bin\larp.exe' nv-profile --mb 2048
   & 'D:\GTA6\runtime\amd-4.6.1\bin\larp.exe' nv-profile
   ```

   Verification must report 2048 MiB. The non-elevated setup attempt returned `NvAPI_DRS_SetSetting failed (-137)`; inspection afterward still reported no profile/default 512 MiB. This step is pending. There is no need to install NVIDIA Profile Inspector. The change is a driver profile for `larp.exe`; the project's rollback command is `nv-profile --remove`, also elevated.

## Normal use

1. Open `D:\GTA6\runtime\amd-4.6.1\launcher.cmd`.
2. On **Start**, select **Browse...** and choose the folder containing `game_scarlett_master.exe`.
3. Confirm **Xbox Series X**. The saved preset already selects Series X. Recommended settings on this 4090 also choose Series X, DLSS Balanced, DLSS 2x and Reflex. Graphics and F10 use the same settings file.
4. Press **Start game**. Subsequent runs can use `series-x.cmd` directly once `game-dir.txt` exists. Do not double-click `bin\larp.exe` to launch the game.
5. Allow the first shader/pipeline build to finish. The README estimates 10–30 minutes; actual time varies. Input is intentionally held during startup compilation, so an unresponsive title screen with a progressing counter can be expected. Reuse the cache on later starts.

The initial preset is the default Series X output size, full texture detail, DLSS Balanced, DLSS 2x frame generation, Reflex on and a 60 fps **game** cap. The cap is separate from generated display frames. These settings are a starting point, not measured performance on this PC. For R&D, disable frame generation for the first benchmark so real rendering performance is visible.

Use the Graphics tab or F10 to choose DLSS Quality if you prefer a sharper image. RTX 4090 supports DLSS 2x frame generation; the launcher's DLSS 3x/4x options target RTX 50 cards. XeSS frame generation is off in this setup, so its optional SDK download is unnecessary.

## Controls

| Control | Purpose |
| --- | --- |
| F9 | Performance overlay: real/generated frames, timing, memory |
| F10 | Settings overlay |
| Alt+Enter | Toggle borderless fullscreen |
| F7 | First-person option; build-dependent |

Xbox controllers and native DualShock 4/DualSense USB/Bluetooth input are documented. If input conflicts occur, check Steam Input/DS4Windows rather than adding another controller mapper.

For mouse/keyboard, enable the option in **Controls**, then save. The package's Darner mode uses `bindings.ini`: WASD movement, mouse aim, Mouse1 RT, Mouse2 LT, Shift/Enter A, R/Backspace B, Space X, F Y, Tab LB, Q RB, Ctrl LS, middle mouse RS, Esc Menu, V View and arrow-key D-pad. These are pad mappings; action labels can vary by context. In Darner mode, click the window to capture the mouse, F6 releases/captures it, and `[`/`]` adjust sensitivity. Restart after changing bindings. Keep prompts on Auto initially. The older `controls.ini` guide describes a different input mode; it is not the same file as the packaged `bindings.ini`.

## Saves, troubleshooting and updates

- Back up the entire runtime `data\` folder before experiments or updates. To migrate an older compatible profile, copy **both** `saves\` and `storage\` into `data\7952987A\`, with no duplicate nested title-ID folder. Do not import another fork's `settings.ini` blindly.
- Capture `logs\play.log`, `logs\system.log` and any crash log before another launch overwrites the run log. The launcher's **Zip logs for a report** creates a diagnostic archive; review it before sharing. Creating an archive does not upload it.
- With a GPU removal (`0x887A0005`/`0x887A0006`), verify the NVIDIA profile, record the actual crash information and test frame generation off. Avoid applying AMD-only shader workarounds to this 4090 without evidence.
- For driving stutter, the project's suggested experiment is Problems → Pipeline wait → 8 ms. It can skip a draw for a frame, so compare image correctness as well as smoothness.
- Keep the Windows page file enabled/system managed. The 64 GB RAM here does not justify turning on every pipeline-retention option without measuring commit usage.
- Extract updates into a **new** runtime folder, then copy `data\`, `game-dir.txt` and compatible cache as directed by that release. Reapply desired package options. 4.6 → 4.6.1 specifically does **not** require shader recompilation on Windows. Older docs say to delete cache broadly; prefer version-specific release notes and preserve a copy before diagnosing cache corruption.
- The latest README/release/package scripts supersede older enhanced-fork instructions on resolution, input, Linux and packaging. Do not execute commands pasted into issue comments as fixes.

## Reproduce and develop

Run from the source checkout. RTK is used in accordance with the local workspace instructions.

```powershell
# Verify/download the pinned package and seed the Series X / RTX 4090 preset.
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup-series-x.ps1

# Also validate the documented game-file layout and write game-dir.txt.
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup-series-x.ps1 -GameDirectory 'E:\YourGameFolder'

# Install the explicit MSVC toolchain if setting up another machine.
rtk proxy rustup toolchain install 1.98.1-x86_64-pc-windows-msvc --profile minimal --component rustfmt,clippy

# Release, diagnostics, or profiling build; scripts fail on build errors.
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-local.ps1
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-local.ps1 -Profile diag
rtk proxy powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-local.ps1 -Profile tracy
```

Windows PowerShell execution policy is bypassed for these individual script processes, matching the project's launcher approach; the machine-wide policy is unchanged. Setup verifies the original archive, validates an existing runtime's required files/build label, pins Series X, and preserves existing graphics settings/saves/cache. It does not rehash every extracted DLL on reruns, apply the elevated NVIDIA profile, or start gameplay.

Visual Studio 2022 C++ Build Tools and Windows SDK/DXC are installed locally. Rust previously defaulted to the GNU host; a local rustup override now selects `1.98.1-x86_64-pc-windows-msvc`. The build helper also names this toolchain explicitly. Avoid accidentally building this Windows D3D12 project with the default GNU toolchain.

Build outputs: `target\release\larp.exe`, `target\diag\larp.exe`, `target\tracy\larp.exe`, and `target\shader-replace\`. For experiments, copy the full release runtime into a separate sibling folder, then copy the rebuilt executable **and** matching compiled replacement shaders there. Preserve the installed release as the comparison baseline. Use separate saves/cache for experiments.

Local setup/build validation and the next research gates are recorded in [research-development.md](research-development.md).
