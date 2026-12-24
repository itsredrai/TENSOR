//! TENSOR: switches that can be turned while the title runs.
//!
//! A change that promises speed comes with a switch, `static ON: Live = Live::new("LARP_X", true)`,
//! and asks `ON.on()` each time. The launch sets it by the environment as any other (`LARP_X=0`).
//! With the bench's levers (`LARP_LEVERS_FILE`, `crate::cadence`) a line `switch LARP_X:0` turns it
//! in the running game, and it goes back to what the launch asked for once the line is gone: one scene,
//! seconds apart, then shows what the change is worth, where two launches never stand in the same place.
//!
//! Only for what may change between two frames. What is decided once, as where memory lies, keeps a
//! plain variable. One that is asked for in the middle of a frame may change there: a caller whose
//! two halves must agree asks once and passes the answer on.

use std::collections::BTreeMap;
use std::ffi::OsStr;
use std::sync::atomic::{AtomicU8, Ordering::Relaxed};
use std::sync::{Mutex, MutexGuard, PoisonError};

const UNREAD: u8 = 0;
const OFF: u8 = 1;
const ON: u8 = 2;

pub struct Live {
    name: &'static str,
    /// What it is where the launch says nothing.
    default: bool,
    now: AtomicU8,
}

#[derive(Default)]
struct Known {
    /// Those asked for so far, and what the launch wants of each.
    all: Vec<(&'static Live, bool)>,
    /// What the levers name, by name.
    levers: BTreeMap<String, bool>,
}

static KNOWN: Mutex<Known> = Mutex::new(Known { all: Vec::new(), levers: BTreeMap::new() });

fn known() -> MutexGuard<'static, Known> {
    KNOWN.lock().unwrap_or_else(PoisonError::into_inner)
}

/// What the launch says of a switch: as `larp_core::switch` reads them, but for the default.
fn asked(value: Option<&OsStr>, default: bool) -> bool {
    value.map_or(default, |value| !matches!(value.to_string_lossy().trim().to_ascii_lowercase().as_str(), "" | "0" | "off" | "false" | "no"))
}

impl Live {
    pub const fn new(name: &'static str, default: bool) -> Live {
        Live { name, default, now: AtomicU8::new(UNREAD) }
    }

    /// Whether it is on now.
    #[inline]
    pub fn on(&'static self) -> bool {
        match self.now.load(Relaxed) {
            UNREAD => self.first(),
            now => now == ON,
        }
    }

    #[cold]
    fn first(&'static self) -> bool {
        let mut known = known();
        if self.now.load(Relaxed) == UNREAD {
            let asked = asked(std::env::var_os(self.name).as_deref(), self.default);
            if asked != self.default {
                tracing::info!("{} is {}", self.name, if asked { "on" } else { "off" });
            }
            known.all.push((self, asked));
            self.set(known.levers.get(self.name).copied().unwrap_or(asked));
        }
        self.now.load(Relaxed) == ON
    }

    fn set(&self, on: bool) {
        self.now.store(if on { ON } else { OFF }, Relaxed);
    }
}

/// The switches a lever's `list` names: `LARP_X:0,LARP_Y:1`.
pub(crate) fn listed(list: &str) -> Option<Vec<(String, bool)>> {
    list.split(',')
        .map(str::trim)
        .filter(|part| !part.is_empty())
        .map(|part| {
            let (name, on) = part.split_once(':')?;
            let on = match on.trim() {
                "0" => false,
                "1" => true,
                _ => return None,
            };
            name.trim().starts_with("LARP_").then(|| (name.trim().to_owned(), on))
        })
        .collect()
}

/// The levers name these switches now; every other one is as the launch asked for.
pub(crate) fn turn(levers: BTreeMap<String, bool>) {
    let mut known = known();
    known.levers = levers;
    for (switch, asked) in &known.all {
        switch.set(known.levers.get(switch.name).copied().unwrap_or(*asked));
    }
    for name in known.levers.keys().filter(|name| !known.all.iter().any(|(switch, _)| switch.name == name.as_str())) {
        tracing::info!("levers: nothing has asked for {name} yet");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_launch_is_read_as_other_switches_are() {
        let read = |value: &str, default| asked(Some(OsStr::new(value)), default);
        assert!(asked(None, true) && !asked(None, false));
        for off in ["0", "off", " FALSE ", "no", ""] {
            assert!(!read(off, true), "{off:?}");
        }
        assert!(read("1", false) && read("on", false));
    }

    #[test]
    fn a_list_names_switches_and_their_state() {
        assert_eq!(listed("LARP_A:0, LARP_B:1,").unwrap(), [("LARP_A".to_owned(), false), ("LARP_B".to_owned(), true)]);
        for wrong in ["LARP_A", "LARP_A:2", "PATH:0", ":1"] {
            assert_eq!(listed(wrong), None, "{wrong}");
        }
    }

    #[test]
    fn a_lever_turns_a_switch_and_lets_it_go_back() {
        static ONE: Live = Live::new("LARP_TEST_LIVE_ONE", true);
        static TWO: Live = Live::new("LARP_TEST_LIVE_TWO", false);
        let named = |list: &[(&str, bool)]| list.iter().map(|(name, on)| ((*name).to_owned(), *on)).collect();
        assert!(ONE.on() && !TWO.on());
        turn(named(&[("LARP_TEST_LIVE_ONE", false)]));
        assert!(!ONE.on() && !TWO.on());
        turn(named(&[("LARP_TEST_LIVE_TWO", true)]));
        assert!(ONE.on() && TWO.on());
        // One that is asked for the first time while a lever names it.
        static LATE: Live = Live::new("LARP_TEST_LIVE_LATE", true);
        turn(named(&[("LARP_TEST_LIVE_LATE", false)]));
        assert!(!LATE.on() && ONE.on() && !TWO.on());
        turn(BTreeMap::new());
        assert!(LATE.on());
    }
}
