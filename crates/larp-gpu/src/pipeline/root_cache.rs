//! Device-scoped root signatures. Keys contain logical fields, never pointers
//! into parameter arrays or C structure padding. Creation is single-flight per
//! layout, outside the map lock; failed creations can be retried.

use std::collections::HashMap;
use std::hash::Hash;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, OnceLock};

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

struct Cache<K, V> {
    entries: Mutex<HashMap<K, Arc<OnceLock<V>>>>,
}

impl<K: Clone + Eq + Hash, V: Clone> Cache<K, V> {
    fn new() -> Self {
        Self {
            entries: Mutex::new(HashMap::new()),
        }
    }

    fn get(&self, key: K, make: impl FnOnce() -> V, valid: impl FnOnce(&V) -> bool) -> V {
        let entry = {
            let mut entries = self.entries.lock().unwrap_or_else(|e| e.into_inner());
            // Bound retained driver objects. Once full, new layouts use the
            // original creation path; existing layouts still hit the cache.
            if entries.len() >= 4096 && !entries.contains_key(&key) {
                drop(entries);
                return make();
            }
            entries.entry(key.clone()).or_default().clone()
        };
        let value = entry.get_or_init(make).clone();
        if !valid(&value) {
            let mut entries = self.entries.lock().unwrap_or_else(|e| e.into_inner());
            if entries
                .get(&key)
                .is_some_and(|current| Arc::ptr_eq(current, &entry))
            {
                entries.remove(&key);
            }
        }
        value
    }
}

#[derive(Clone)]
struct Root {
    // Keep the device alive, so its address cannot be reused for another device.
    _device: ID3D12Device,
    signature: ID3D12RootSignature,
    bytes: Arc<[u8]>,
}

// SAFETY: D3D12 devices/root signatures are free-threaded, immutable here.
unsafe impl Send for Root {}
unsafe impl Sync for Root {}

type RootKey = (usize, Vec<u32>);
type RootResult = windows::core::Result<Root>;
static REQUESTS: AtomicU64 = AtomicU64::new(0);
static CREATIONS: AtomicU64 = AtomicU64::new(0);

pub(super) fn get(
    device: &ID3D12Device,
    params: &[D3D12_ROOT_PARAMETER1],
    samplers: &[D3D12_STATIC_SAMPLER_DESC],
    compute: bool,
    make: impl FnOnce() -> windows::core::Result<(ID3D12RootSignature, Vec<u8>)>,
) -> windows::core::Result<(ID3D12RootSignature, Arc<[u8]>)> {
    static CACHE: OnceLock<Cache<RootKey, RootResult>> = OnceLock::new();
    static ENABLED: OnceLock<bool> = OnceLock::new();
    let enabled = *ENABLED.get_or_init(|| {
        let enabled = !std::env::var("LARP_ROOT_SIGNATURE_CACHE")
            .is_ok_and(|v| matches!(v.trim(), "0" | "off"));
        tracing::info!(
            enabled,
            "root signatures: shared by device and complete binding layout"
        );
        enabled
    });
    let create = || {
        CREATIONS.fetch_add(1, Relaxed);
        make().map(|(signature, bytes)| Root {
            _device: device.clone(),
            signature,
            bytes: bytes.into(),
        })
    };
    // SAFETY: parameters are constructed from live descriptor-range boxes in
    // HostPipeline::new, and are not modified during this call.
    let key = enabled
        .then(|| unsafe { layout(params, samplers, compute) })
        .flatten();
    let root = match key {
        Some(key) => CACHE.get_or_init(Cache::new).get(
            (device.as_raw() as usize, key),
            create,
            Result::is_ok,
        )?,
        // An unrecognized parameter type uses the original validation path.
        None => create()?,
    };
    let requests = REQUESTS.fetch_add(1, Relaxed) + 1;
    if requests.is_multiple_of(1024) {
        tracing::info!(
            requests,
            creation_attempts = CREATIONS.load(Relaxed),
            "root signatures: cumulative layout requests and driver creation attempts"
        );
    }
    Ok((root.signature, root.bytes))
}

/// The table pointers must name NumDescriptorRanges readable descriptors.
unsafe fn layout(
    params: &[D3D12_ROOT_PARAMETER1],
    samplers: &[D3D12_STATIC_SAMPLER_DESC],
    compute: bool,
) -> Option<Vec<u32>> {
    let mut key = vec![u32::from(compute), params.len() as u32];
    for p in params {
        key.extend([p.ParameterType.0 as u32, p.ShaderVisibility.0 as u32]);
        // SAFETY: only the union member selected by ParameterType is read.
        unsafe {
            match p.ParameterType {
                D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE => {
                    let table = p.Anonymous.DescriptorTable;
                    key.push(table.NumDescriptorRanges);
                    let ranges = if table.NumDescriptorRanges == 0 {
                        &[][..]
                    } else {
                        if table.pDescriptorRanges.is_null() {
                            return None;
                        }
                        std::slice::from_raw_parts(
                            table.pDescriptorRanges,
                            table.NumDescriptorRanges as usize,
                        )
                    };
                    for r in ranges {
                        key.extend([
                            r.RangeType.0 as u32,
                            r.NumDescriptors,
                            r.BaseShaderRegister,
                            r.RegisterSpace,
                            r.Flags.0 as u32,
                            r.OffsetInDescriptorsFromTableStart,
                        ]);
                    }
                }
                D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS => {
                    let c = p.Anonymous.Constants;
                    key.extend([c.ShaderRegister, c.RegisterSpace, c.Num32BitValues]);
                }
                D3D12_ROOT_PARAMETER_TYPE_CBV
                | D3D12_ROOT_PARAMETER_TYPE_SRV
                | D3D12_ROOT_PARAMETER_TYPE_UAV => {
                    let d = p.Anonymous.Descriptor;
                    key.extend([d.ShaderRegister, d.RegisterSpace, d.Flags.0 as u32]);
                }
                _ => return None,
            }
        }
    }
    key.push(samplers.len() as u32);
    for s in samplers {
        key.extend([
            s.Filter.0 as u32,
            s.AddressU.0 as u32,
            s.AddressV.0 as u32,
            s.AddressW.0 as u32,
            s.MipLODBias.to_bits(),
            s.MaxAnisotropy,
            s.ComparisonFunc.0 as u32,
            s.BorderColor.0 as u32,
            s.MinLOD.to_bits(),
            s.MaxLOD.to_bits(),
            s.ShaderRegister,
            s.RegisterSpace,
            s.ShaderVisibility.0 as u32,
        ]);
    }
    Some(key)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    #[test]
    fn concurrent_requests_create_once_and_failure_can_retry() {
        let cache = Cache::new();
        let calls = AtomicUsize::new(0);
        std::thread::scope(|scope| {
            for _ in 0..16 {
                scope.spawn(|| {
                    assert_eq!(
                        cache.get(
                            1,
                            || {
                                calls.fetch_add(1, Ordering::Relaxed);
                                std::thread::sleep(std::time::Duration::from_millis(5));
                                Ok::<_, ()>(42)
                            },
                            Result::is_ok
                        ),
                        Ok(42)
                    )
                });
            }
        });
        assert_eq!(calls.load(Ordering::Relaxed), 1);
        assert_eq!(cache.get(2, || Err(()), Result::is_ok), Err(()));
        assert_eq!(cache.get(2, || Ok(7), Result::is_ok), Ok(7));
        assert_eq!(cache.get(1, || Ok(8), Result::is_ok), Ok(42));
    }

    #[test]
    fn layout_uses_range_contents_not_addresses() {
        let mut a = D3D12_DESCRIPTOR_RANGE1 {
            NumDescriptors: 3,
            ..Default::default()
        };
        let b = a;
        let table = |range: &D3D12_DESCRIPTOR_RANGE1| D3D12_ROOT_PARAMETER1 {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
            Anonymous: D3D12_ROOT_PARAMETER1_0 {
                DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE1 {
                    NumDescriptorRanges: 1,
                    pDescriptorRanges: range,
                },
            },
            ..Default::default()
        };
        // SAFETY: each range is alive for the duration of layout().
        let key = unsafe { layout(&[table(&a)], &[], true) };
        assert_eq!(key, unsafe { layout(&[table(&b)], &[], true) });
        a.Flags = D3D12_DESCRIPTOR_RANGE_FLAG_DESCRIPTORS_VOLATILE;
        assert_ne!(key, unsafe { layout(&[table(&a)], &[], true) });
        assert_ne!(key, unsafe { layout(&[table(&b)], &[], false) });
        let sampler = D3D12_STATIC_SAMPLER_DESC {
            MipLODBias: -0.0,
            ..Default::default()
        };
        assert_ne!(key, unsafe { layout(&[table(&b)], &[sampler], true) });
    }

    #[test]
    fn different_keys_can_be_created_concurrently() {
        let cache = Cache::new();
        let barrier = std::sync::Barrier::new(2);
        std::thread::scope(|scope| {
            for key in [1, 2] {
                let cache = &cache;
                let barrier = &barrier;
                scope.spawn(move || {
                    assert_eq!(
                        cache.get(
                            key,
                            || {
                                barrier.wait();
                                key
                            },
                            |_| true
                        ),
                        key
                    );
                });
            }
        });
    }

    #[test]
    fn key_includes_constants_descriptors_and_sampler_fields() {
        let constants = D3D12_ROOT_PARAMETER1 {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
            Anonymous: D3D12_ROOT_PARAMETER1_0 {
                Constants: D3D12_ROOT_CONSTANTS {
                    ShaderRegister: 2,
                    RegisterSpace: 3,
                    Num32BitValues: 4,
                },
            },
            ..Default::default()
        };
        let descriptor = D3D12_ROOT_PARAMETER1 {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_CBV,
            Anonymous: D3D12_ROOT_PARAMETER1_0 {
                Descriptor: D3D12_ROOT_DESCRIPTOR1 {
                    ShaderRegister: 2,
                    RegisterSpace: 3,
                    Flags: D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE,
                },
            },
            ..Default::default()
        };
        let sampler = D3D12_STATIC_SAMPLER_DESC::default();
        // SAFETY: selected union members contain no pointers.
        let base = unsafe { layout(&[constants, descriptor], &[sampler], true) };
        let mut changed = constants;
        changed.ShaderVisibility = D3D12_SHADER_VISIBILITY_PIXEL;
        assert_ne!(base, unsafe {
            layout(&[changed, descriptor], &[sampler], true)
        });
        changed = constants;
        changed.Anonymous.Constants.Num32BitValues = 5;
        assert_ne!(base, unsafe {
            layout(&[changed, descriptor], &[sampler], true)
        });
        let mut other = descriptor;
        other.ParameterType = D3D12_ROOT_PARAMETER_TYPE_UAV;
        assert_ne!(base, unsafe {
            layout(&[constants, other], &[sampler], true)
        });
        let mut other_sampler = sampler;
        other_sampler.ShaderRegister = 1;
        assert_ne!(base, unsafe {
            layout(&[constants, descriptor], &[other_sampler], true)
        });
        assert_ne!(base, unsafe {
            layout(&[descriptor, constants], &[sampler], true)
        });
    }
}
