# Development workspace boundaries

This is the isolated copy authorized for optimization work.

- Modify source only in `D:\GTA6\larp-amd-development\repo`.
- Use `D:\GTA6\larp-amd-development\runtime\amd-4.6.1` for development runs.
- Leave `D:\GTA6\larp-amd` and `D:\GTA6\runtime` untouched: those are the original source and runtime.
- Keep the implementation plan and its progress in `plan\README.md`.
- Keep game files, caches, saves, runtime DLLs and captures outside the source checkout, as required by `.larp-root`.
- Do not point development runs at the original runtime's writable cache/data/log directories.
- No optimization has been applied merely by preparing this copy. Implement a stage only when requested; do not treat the plan as authorization to execute every stage.
- Use the explicit Rust 1.98.1 MSVC toolchain via `tools\build-local.ps1`.

## Existing user instructions

Read and follow `C:\Users\kgros\.codex\RTK.md`; prefix shell commands with `rtk`.
Commit each completed unit of work and immediately push to origin without asking.
Do not add AI attribution in commits or pull request descriptions.

Origin is the user's fork, `https://github.com/FaceTheDM/larp-amd.git`.
Upstream is `https://github.com/iceboerg00/larp-amd.git`.
