//! What the host's ray tracing does differently by the card's maker (AURA 1.1.6's `vendor`,
//! its ray tracing part). Read once, when the ray tracing is set up ([`init`]).
use std::sync::OnceLock;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Vendor {
    Nvidia,
    Amd,
    Other,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct HostPolicy {
    /// A dispatch over a top level nothing has built yet is dropped, not bound to the empty one.
    pub drop_unbuilt_rt: bool,
    /// An update keeps the compaction flag of the build it stands on.
    pub keep_blas_compaction: bool,
    /// The prebuilt bottom levels are compacted once they are built.
    pub compact_prebuilt_rt: bool,
    /// See [`HostPolicy::keep_whole`].
    pub keep_updatable_rt_whole: bool,
    /// See [`HostPolicy::order_position_copies`].
    pub order_rt_position_copies: bool,
}

impl HostPolicy {
    fn detect(vendor: Vendor, wine: bool, setting: impl Fn(&str) -> Option<String>) -> Self {
        let amd = vendor == Vendor::Amd;
        let native_nvidia = vendor == Vendor::Nvidia && !wine;
        let nvidia_wine = vendor == Vendor::Nvidia && wine;
        Self {
            drop_unbuilt_rt: drop_unbuilt_for(amd, setting("LARP_DROP_UNBUILT_RT").as_deref()),
            keep_blas_compaction: amd,
            // Restrict the default to native NVIDIA. Clancy reported device
            // loss on the RX 9000 series during prebuilt copies.
            compact_prebuilt_rt: match setting("LARP_RT_COMPACT_PREBUILT").as_deref().map(str::trim) {
                Some("0") => false,
                Some("1") => true,
                _ => native_nvidia,
            },
            keep_updatable_rt_whole: nvidia_wine,
            order_rt_position_copies: nvidia_wine,
        }
    }

    /// What it is with no switch set.
    #[cfg(test)]
    pub(crate) fn defaults(vendor: Vendor, wine: bool) -> Self {
        Self::detect(vendor, wine, |_| None)
    }

    /// Adapted from @lysergia25's larpcity/larp #6204 and @dekrom's #4021.
    /// On NVIDIA under vkd3d-proton, refitting a compacted structure can fault
    /// the GPU (Xid 13/109). The size answer and the copy must agree.
    pub(crate) fn keep_whole(&self, updatable: bool) -> bool {
        self.keep_updatable_rt_whole && updatable
    }

    pub(crate) fn order_position_copies(&self, copied: bool) -> bool {
        self.order_rt_position_copies && copied
    }
}

static HOST: OnceLock<HostPolicy> = OnceLock::new();

/// The policy of a card of `vendor`, from the set-up of the ray tracing on it.
pub(crate) fn init(vendor: Vendor) -> &'static HostPolicy {
    HOST.get_or_init(|| {
        let wine = crate::host::on_wine();
        let policy = HostPolicy::detect(vendor, wine, |key| std::env::var(key).ok());
        tracing::info!(?vendor, wine, ?policy, "host ray tracing: what is done for this card's maker");
        policy
    })
}

/// The policy [`init`] made. Before it, and on a card without ray tracing, nothing is dropped,
/// kept or compacted.
pub(crate) fn policy() -> &'static HostPolicy {
    static NONE: HostPolicy = HostPolicy {
        drop_unbuilt_rt: false,
        keep_blas_compaction: false,
        compact_prebuilt_rt: false,
        keep_updatable_rt_whole: false,
        order_rt_position_copies: false,
    };
    HOST.get().unwrap_or(&NONE)
}

fn recording_switch(name: &str, value: Option<&str>) -> Option<bool> {
    match value?.trim().to_ascii_lowercase().as_str() {
        "0" | "off" | "false" | "no" => Some(false),
        "1" | "on" | "true" | "yes" => Some(true),
        "" => None,
        word => {
            tracing::warn!(name, value = word, "unknown switch word, using the platform default");
            None
        }
    }
}

fn rtas_copy_barrier_for(wine: bool, value: Option<&str>) -> bool {
    recording_switch("LARP_RTAS_COPY_BARRIER", value).unwrap_or(wine)
}

/// Whether a copy of a structure stands between waits that name the copy's own stage.
pub(crate) fn rtas_copy_barrier() -> bool {
    static ENABLED: OnceLock<bool> = OnceLock::new();
    *ENABLED.get_or_init(|| {
        rtas_copy_barrier_for(crate::host::on_wine(), std::env::var("LARP_RTAS_COPY_BARRIER").ok().as_deref())
    })
}

fn drop_unbuilt_for(amd: bool, asked: Option<&str>) -> bool {
    match asked.map(str::trim).map(str::to_ascii_lowercase).as_deref() {
        Some("1" | "on" | "true") => true,
        Some("0" | "off" | "false") => false,
        _ => amd,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unbuilt_rt_guard_defaults_to_radeon_only() {
        assert!(drop_unbuilt_for(true, None));
        assert!(!drop_unbuilt_for(false, None));
        assert!(!drop_unbuilt_for(true, Some(" OFF ")));
        assert!(drop_unbuilt_for(false, Some("1")));
        assert!(!drop_unbuilt_for(false, Some("invalid")));
    }

    #[test]
    fn recording_switches_have_their_defaults_and_accept_overrides_on_both_platforms() {
        for wine in [false, true] {
            for value in [None, Some(""), Some("unknown")] {
                assert_eq!(rtas_copy_barrier_for(wine, value), wine);
            }
            for off in ["0", "off", "false", "no", " OFF ", "0 "] {
                assert!(!rtas_copy_barrier_for(wine, Some(off)));
            }
            for on in ["1", "on", "true", "yes", " Yes ", " on"] {
                assert!(rtas_copy_barrier_for(wine, Some(on)));
            }
        }
    }

    #[test]
    fn compaction_default_follows_the_vendor_policy_and_the_variable() {
        for vendor in [Vendor::Nvidia, Vendor::Amd, Vendor::Other] {
            for wine in [false, true] {
                let default = vendor == Vendor::Nvidia && !wine;
                assert_eq!(HostPolicy::defaults(vendor, wine).compact_prebuilt_rt, default);
                for (value, expected) in [(" 1 ", true), ("0", false), ("unknown", default)] {
                    let p = HostPolicy::detect(vendor, wine, |key| {
                        (key == "LARP_RT_COMPACT_PREBUILT").then(|| value.to_owned())
                    });
                    assert_eq!(p.compact_prebuilt_rt, expected);
                }
            }
        }
    }

    #[test]
    fn vendor_defaults_preserve_native_and_wine_paths() {
        for vendor in [Vendor::Nvidia, Vendor::Amd, Vendor::Other] {
            for wine in [false, true] {
                let p = HostPolicy::defaults(vendor, wine);
                for flag in [p.drop_unbuilt_rt, p.keep_blas_compaction] {
                    assert_eq!(flag, vendor == Vendor::Amd);
                }
                for flag in [p.keep_updatable_rt_whole, p.order_rt_position_copies] {
                    assert_eq!(flag, vendor == Vendor::Nvidia && wine);
                }
            }
        }
    }
}
