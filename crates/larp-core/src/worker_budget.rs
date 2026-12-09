//! Optional phase-aware concurrency limits shared by pipeline and storage
//! workers. Sleeping workers are retained so a later loading phase can use
//! the full pool again. Explicit per-pool limits remain authoritative.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering::Relaxed};

static PLAYING: AtomicBool = AtomicBool::new(false);
static LOADS: AtomicUsize = AtomicUsize::new(0);

pub fn enabled() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        std::env::var("LARP_WORKER_BUDGET").is_ok_and(|v| v.trim().eq_ignore_ascii_case("balanced"))
    })
}

pub fn gameplay_started() {
    PLAYING.store(true, Relaxed);
}

pub fn gameplay() -> bool {
    enabled() && PLAYING.load(Relaxed) && LOADS.load(Relaxed) == 0
}

/// Scope a title's wait for its loading pipelines. Supports overlapping waits.
pub struct Loading;

pub fn loading() -> Loading {
    LOADS.fetch_add(1, Relaxed);
    Loading
}

impl Drop for Loading {
    fn drop(&mut self) {
        LOADS.fetch_sub(1, Relaxed);
    }
}

/// Default per-pool gameplay budget. The 13900K's 32 logical processors
/// yield eight workers per pool; small machines always retain one worker.
pub fn limit(logical: usize, pool: usize, override_value: Option<&str>) -> usize {
    let pool = pool.max(1);
    override_value
        .and_then(|v| v.trim().parse::<usize>().ok())
        .unwrap_or((logical / 4).clamp(1, 8))
        .clamp(1, pool)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn phase_transitions_restore_loading_capacity() {
        // Isolate the process-wide phase and OnceLock environment from other tests.
        if std::env::var_os("LARP_BUDGET_TEST_CHILD").is_none() {
            let result = std::process::Command::new(std::env::current_exe().unwrap())
                .env("LARP_BUDGET_TEST_CHILD", "1")
                .env("LARP_WORKER_BUDGET", "balanced")
                .args([
                    "--exact",
                    "worker_budget::tests::phase_transitions_restore_loading_capacity",
                ])
                .output()
                .unwrap();
            assert!(
                result.status.success(),
                "{}",
                String::from_utf8_lossy(&result.stderr)
            );
            return;
        }
        assert!(!gameplay());
        gameplay_started();
        assert!(gameplay());
        let a = loading();
        let b = loading();
        assert!(!gameplay());
        drop(a);
        assert!(!gameplay());
        drop(b);
        assert!(gameplay());
    }

    #[test]
    fn limits_leave_capacity_and_respect_pool_size_and_overrides() {
        assert_eq!(limit(32, 32, None), 8);
        assert_eq!(limit(4, 4, None), 1);
        assert_eq!(limit(1, 1, None), 1);
        assert_eq!(limit(32, 2, None), 2);
        assert_eq!(limit(32, 32, Some("16")), 16);
        assert_eq!(limit(32, 4, Some("32")), 4);
        assert_eq!(limit(32, 32, Some("0")), 1);
        assert_eq!(limit(32, 32, Some("bad")), 8);
    }

    #[test]
    fn overlapping_loading_scopes_balance() {
        let before = LOADS.load(Relaxed);
        let a = loading();
        let b = loading();
        assert_eq!(LOADS.load(Relaxed), before + 2);
        drop(a);
        assert_eq!(LOADS.load(Relaxed), before + 1);
        drop(b);
        assert_eq!(LOADS.load(Relaxed), before);
    }
}
