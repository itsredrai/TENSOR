//! TENSOR: the title's achievements without a service to send them to.
//!
//! The title reports progress through Xbox services, which ask the user provider to sign the
//! request first (`xuser`, token and signature) and hand it the whole request: its address and
//! its body. The signature fails here, as offline, so nothing is ever sent; what the body says
//! is told in the log, one line per achievement, which the launcher reads and keeps.

use std::collections::HashMap;
use std::ffi::c_void;
use std::sync::Mutex;

/// The largest body read: an update names a few achievements.
const MOST: usize = 64 << 10;

/// An update's body in the request to be signed, if it is one.
pub(super) fn asked(url: &str, body: *const c_void, size: usize) {
    if !url.to_ascii_lowercase().contains("achievements.xboxlive.com") {
        return;
    }
    if body.is_null() || size == 0 || size > MOST {
        tracing::info!(size, "trophies: the title asked the achievements service");
        return;
    }
    // SAFETY: the caller's body, valid for `size` bytes while the call lasts.
    let text = String::from_utf8_lossy(unsafe { std::slice::from_raw_parts(body.cast::<u8>(), size) });
    let progress = parse(&text);
    if progress.is_empty() {
        tracing::info!(size, "trophies: a request to the achievements service names none");
    }
    // Xbox services try again what failed; a step already told is not told again.
    static TOLD: Mutex<Option<HashMap<u32, u32>>> = Mutex::new(None);
    let mut told = TOLD.lock().unwrap_or_else(|e| e.into_inner());
    let told = told.get_or_insert_default();
    for (id, percent) in progress {
        if told.get(&id).is_none_or(|&before| before < percent) {
            told.insert(id, percent);
            tracing::info!("trophy progress: id={id} percent={percent}");
        }
    }
}

/// The achievements of an update and how far each is, in percent:
/// `{"achievements":[{"id":"7","percentComplete":100}]}`, numbers quoted or not.
fn parse(body: &str) -> Vec<(u32, u32)> {
    let Some((_, list)) = body.split_once("\"achievements\"") else {
        return Vec::new();
    };
    list.split('{')
        .skip(1)
        .filter_map(|item| {
            let item = item.split('}').next()?;
            Some((number(item, "\"id\"")?, number(item, "\"percentComplete\"")?.min(100)))
        })
        .collect()
}

fn number(item: &str, key: &str) -> Option<u32> {
    let value = item.split_once(key)?.1.trim_start().strip_prefix(':')?.trim_start();
    let value = value.strip_prefix('"').unwrap_or(value);
    let digits = value.find(|c: char| !c.is_ascii_digit()).unwrap_or(value.len());
    value[..digits].parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn updates_are_read_with_quoted_and_bare_numbers() {
        let body = r#"{"action":"progressUpdate","serviceConfigId":"0-0","titleId":"2033822074","userId":"2533","achievements":[{"id":"7","percentComplete":"100"},{"percentComplete": 35, "id": 12}]}"#;
        assert_eq!(parse(body), [(7, 100), (12, 35)]);
        assert_eq!(parse(r#"{"achievements":[{"id":"3"},{"id":"x","percentComplete":5},{"id":"4","percentComplete":900}]}"#), [(4, 100)]);
        assert!(parse("").is_empty() && parse("{\"id\":\"1\"}").is_empty());
    }
}
