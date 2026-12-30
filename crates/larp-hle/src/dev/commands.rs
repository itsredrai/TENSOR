//! Commands from a file, for a test bench (`LARP_DEV_COMMANDS`): each line added to the file while
//! the title runs is one, and each gets one line of answer in `<file>.out`: the line's number,
//! `ok` or `no`, and a text.

use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::time::Duration;

use super::doing::What;
use super::lists;
use super::title::Point;

/// The command a line is, or why it is none.
pub fn parse(line: &str) -> Result<What, String> {
    let words: Vec<&str> = line.split_whitespace().collect();
    let number = |word: &str| match word.parse::<f32>() {
        Ok(v) if v.is_finite() => Ok(v),
        _ => Err(format!("не число: {word}")),
    };
    let switch = |word: &str| match word {
        "1" => Ok(true),
        "0" => Ok(false),
        _ => Err(format!("нужно 0 или 1, а не {word}")),
    };
    let whole = |word: &str, most: u32| match word.parse::<u32>() {
        Ok(v) if v <= most => Ok(v),
        _ => Err(format!("нужно число от 0 до {most}, а не {word}")),
    };
    Ok(match words[..] {
        ["spawn", model] => What::Spawn { model: model.to_lowercase(), sit: true },
        ["spawn", model, "out"] => What::Spawn { model: model.to_lowercase(), sit: false },
        ["place", _, ..] => {
            let part = words[1..].join(" ");
            What::Place(lists::place_named(&part).ok_or_else(|| format!("нет такого места: {part}"))?)
        }
        ["tp", x, y, z, ref heading @ ..] if heading.len() < 2 => What::Goto {
            x: number(x)?,
            y: number(y)?,
            z: if z == "ground" { None } else { Some(number(z)?) },
            heading: heading.first().map(|h| number(h)).transpose()?.map(f32::to_radians),
        },
        ["room", x, y, z, ref heading @ ..] if heading.len() < 2 => What::Room {
            at: [number(x)?, number(y)?, number(z)?],
            heading: heading.first().map(|h| number(h)).transpose()?.map(f32::to_radians),
        },
        ["time", h, m] => What::Time { hour: whole(h, 23)?, minute: whole(m, 59)?, stop: false },
        ["time", h, m, "stop"] => What::Time { hour: whole(h, 23)?, minute: whole(m, 59)?, stop: true },
        ["clock", "go"] => What::StopClock(false),
        ["clock", "stop"] => What::StopClock(true),
        ["weather", word] => What::Weather(lists::weather_named(word).ok_or_else(|| format!("нет такой погоды: {word}"))?),
        ["god", on] => What::God(switch(on)?),
        ["nocops", on] => What::NoCops(switch(on)?),
        ["fix"] => What::Fix,
        ["push", speed] => What::Push(Some(number(speed)?)),
        ["drive", "wander", speed] => What::Wander(speed_of(number(speed)?)?),
        ["drive", "to", x, y, z, speed] => {
            let to: Point = [number(x)?, number(y)?, number(z)?];
            What::DriveTo(Some(to), speed_of(number(speed)?)?)
        }
        ["drive", "stop"] => What::StopDriving,
        ["where"] => What::Where,
        ["pace", part] => match number(part)? {
            v if (0.0..=1.0).contains(&v) => What::Pace(v),
            v => return Err(format!("нужно число от 0 до 1, а не {v}")),
        },
        ["awake", on] => What::Awake(switch(on)?),
        ["peek", at] => What::Peek(place_of(at)?),
        ["poke", at, "=", word] => What::Poke(place_of(at)?, bits_of(word)?),
        ["menu"] => What::Menu,
        _ => return Err(format!("не понял: {line}")),
    })
}

/// Where in the title's data, from its image's start: hexadecimal, of four bytes.
fn place_of(word: &str) -> Result<usize, String> {
    match usize::from_str_radix(word.trim_start_matches("0x"), 16) {
        Ok(at) if at % 4 == 0 => Ok(at),
        _ => Err(format!("нужно место в памяти игры, кратное 4: {word}")),
    }
}

/// Four bytes: `0x1f`, `31`, `-1`, or with a point a number of 32 bits.
fn bits_of(word: &str) -> Result<u32, String> {
    let bits = match word.strip_prefix("0x") {
        Some(hex) => u32::from_str_radix(hex, 16).ok(),
        None if word.contains('.') => word.parse::<f32>().ok().map(f32::to_bits),
        None => word.parse::<u32>().ok().or_else(|| word.parse::<i32>().ok().map(|v| v as u32)),
    };
    bits.ok_or_else(|| format!("не число: {word}"))
}

fn speed_of(v: f32) -> Result<f32, String> {
    if v > 0.0 && v <= 100.0 { Ok(v) } else { Err(format!("скорость от 0 до 100 м/с, а не {v}")) }
}

/// Cuts what is added to a file into numbered lines.
#[derive(Default)]
struct Lines {
    number: u64,
    /// The start of a line whose end is not written yet.
    rest: Vec<u8>,
}

impl Lines {
    fn feed(&mut self, bytes: &[u8]) -> Vec<(u64, String)> {
        self.rest.extend_from_slice(bytes);
        let mut lines = Vec::new();
        while let Some(end) = self.rest.iter().position(|&b| b == b'\n') {
            let line: Vec<u8> = self.rest.drain(..=end).collect();
            self.number += 1;
            let line = String::from_utf8_lossy(&line);
            let line = line.trim_start_matches('\u{feff}').trim();
            if !line.is_empty() && !line.starts_with('#') {
                lines.push((self.number, line.to_owned()));
            }
        }
        lines
    }
}

/// Reads the file from where it was read to; from its start if it is shorter now, or new.
struct Tail {
    path: PathBuf,
    at: u64,
    lines: Lines,
}

impl Tail {
    fn look(&mut self) -> std::io::Result<Vec<(u64, String)>> {
        let len = std::fs::metadata(&self.path)?.len();
        if len < self.at {
            (self.at, self.lines) = (0, Lines::default());
        }
        if len == self.at {
            return Ok(Vec::new());
        }
        let mut file = std::fs::File::open(&self.path)?;
        file.seek(SeekFrom::Start(self.at))?;
        let mut added = Vec::new();
        file.read_to_end(&mut added)?;
        self.at += added.len() as u64;
        Ok(self.lines.feed(&added))
    }
}

/// Watches the file from now on. What stands in it already is counted and not done: it is left
/// from another run.
pub fn watch(path: &Path) {
    let mut tail = Tail { path: path.to_owned(), at: 0, lines: Lines::default() };
    let old = tail.look().map_or(0, |lines| lines.len());
    let mut out = path.as_os_str().to_owned();
    out.push(".out");
    let run = move || loop {
        std::thread::sleep(Duration::from_millis(200));
        for (number, line) in tail.look().unwrap_or_default() {
            tracing::info!(number, line, "dev commands: read");
            match parse(&line) {
                Ok(what) => super::order(what, Some(number)),
                Err(why) => super::answer(number, false, &why),
            }
        }
        let answers = super::take_answers();
        if answers.is_empty() {
            continue;
        }
        let written = std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&out)
            .and_then(|mut f| f.write_all(answers.as_bytes()));
        if let Err(error) = written {
            tracing::warn!(%error, "dev commands: the answers could not be written");
        }
    };
    match std::thread::Builder::new().name("dev-commands".into()).spawn(run) {
        Ok(_) => tracing::info!(path = %path.display(), old_lines = old, "dev commands: watching the file"),
        Err(error) => tracing::warn!(%error, "dev commands: no thread, off"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_command_is_understood() {
        let ok = |line: &str| parse(line).unwrap_or_else(|e| panic!("{line}: {e}"));
        assert_eq!(ok("spawn Banshee"), What::Spawn { model: "banshee".into(), sit: true });
        assert_eq!(ok("spawn bus2 out"), What::Spawn { model: "bus2".into(), sit: false });
        assert_eq!(ok("place little cuba"), What::Place(lists::place_named("Little Cuba").unwrap()));
        assert_eq!(ok("tp -562.7 34.1 5"), What::Goto { x: -562.7, y: 34.1, z: Some(5.0), heading: None });
        assert_eq!(
            ok("tp 1 2 ground 180"),
            What::Goto { x: 1.0, y: 2.0, z: None, heading: Some(std::f32::consts::PI) }
        );
        assert_eq!(ok("room 1413.81 1759.15 13.64"), What::Room { at: [1413.81, 1759.15, 13.64], heading: None });
        assert_eq!(ok("room 1 2 -3 180"), What::Room { at: [1.0, 2.0, -3.0], heading: Some(std::f32::consts::PI) });
        assert_eq!(ok("time 6 30"), What::Time { hour: 6, minute: 30, stop: false });
        assert_eq!(ok("time 23 59 stop"), What::Time { hour: 23, minute: 59, stop: true });
        assert_eq!(ok("clock go"), What::StopClock(false));
        assert_eq!(ok("weather storm"), What::Weather(3));
        assert_eq!(ok("god 1"), What::God(true));
        assert_eq!(ok("nocops 0"), What::NoCops(false));
        assert_eq!(ok("fix"), What::Fix);
        assert_eq!(ok("push 30"), What::Push(Some(30.0)));
        assert_eq!(ok("drive wander 15"), What::Wander(15.0));
        assert_eq!(ok("drive to 1 2 3 25"), What::DriveTo(Some([1.0, 2.0, 3.0]), 25.0));
        assert_eq!(ok("  drive   stop "), What::StopDriving);
        assert_eq!(ok("where"), What::Where);
        assert_eq!(ok("pace 0"), What::Pace(0.0));
        assert_eq!(ok("awake 1"), What::Awake(true));
        assert_eq!(ok("peek 0x99fecf8"), What::Peek(0x99f_ecf8));
        assert_eq!(ok("poke 99fecf8 = 960"), What::Poke(0x99f_ecf8, 960));
        assert_eq!(ok("poke 99fecf8 = 0.5"), What::Poke(0x99f_ecf8, 0x3f00_0000));
        assert_eq!(ok("poke 99fecf8 = -1"), What::Poke(0x99f_ecf8, u32::MAX));
    }

    #[test]
    fn what_is_no_command_is_refused() {
        for line in [
            "", "spawn", "spawn a b", "place", "place atlantis", "tp 1 2", "tp 1 2 x", "tp 1 2 NaN", "tp 1 2 3 4 5",
            "tp 1 inf 3", "room 1 2",
            "room 1 2 ground", "room 1 2 3 4 5", "awake", "awake 2", "time 24 0", "time 1 60", "time -1 0",
            "clock", "weather snow", "god 2", "god", "push",
            "drive", "drive wander", "drive wander 0", "drive wander 500", "drive to 1 2 3", "save", "pace", "pace 2",
            "peek", "peek 5", "peek zz", "poke 4", "poke 4 5", "poke 4 = x",
        ] {
            assert!(parse(line).is_err(), "{line}");
        }
    }

    #[test]
    fn lines_are_numbered_and_wait_for_their_end() {
        let mut lines = Lines::default();
        assert_eq!(lines.feed("\u{feff}where\r\n\n# note\ngod".as_bytes()), [(1, "where".to_owned())]);
        assert_eq!(lines.feed(b" 1"), []);
        assert_eq!(lines.feed(b"\nfix\n"), [(4, "god 1".to_owned()), (5, "fix".to_owned())]);
    }

    #[test]
    fn a_file_written_anew_is_read_from_its_start() {
        let path = std::env::temp_dir().join(format!("larp-dev-commands-{}", std::process::id()));
        std::fs::write(&path, "where\nwhere\n").unwrap();
        let mut tail = Tail { path: path.clone(), at: 0, lines: Lines::default() };
        assert_eq!(tail.look().unwrap().len(), 2);
        assert_eq!(tail.look().unwrap(), []);
        std::fs::write(&path, "fix\n").unwrap();
        assert_eq!(tail.look().unwrap(), [(1, "fix".to_owned())]);
        std::fs::remove_file(&path).unwrap();
        assert!(tail.look().is_err());
    }
}
