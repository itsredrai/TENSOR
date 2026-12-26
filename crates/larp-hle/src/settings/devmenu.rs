//! The developer menu (F5): what [`crate::dev`] can do in the running title, shown in the window
//! of the F10 settings and driven by the same keys and buttons. Its pages stand where F10 has its
//! sections. It is there for tests only (`LARP_DEV_MENU=1`), speaks Russian alone and keeps nothing
//! but the place chosen, for this run.

use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use larp_gpu::overlay::{self, KeyHint, SettingsView, settings as look};
use look::{Control, Lead, Row, Setting, Tone};

use super::lang::{Words, fill};
use super::menu::{self, BACK, CONFIRM, DOWN, LEFT, NEXT_PAGE, PREV_PAGE, RIGHT, TOGGLE, UP};
use super::ru::WORDS;
use crate::dev::{self, Page, Value};

/// Virtual keys: the menu's own key, Page Up and Page Down (which move along a page as in F10,
/// though they come as Tab's and the shoulders' actions).
const F5: u8 = 0x74;
const PAGE_UP: u8 = 0x21;
const PAGE_DOWN: u8 = 0x22;

const DIRECTIONS: u32 = UP | DOWN | LEFT | RIGHT;
/// A direction held repeats, as in F10.
const REPEAT_AFTER: Duration = Duration::from_millis(350);
const REPEAT_EVERY: Duration = Duration::from_millis(90);
/// Closed, the title gets nothing until all is let go, for so long at most (as in F10).
const SWALLOW_MOST: Duration = Duration::from_millis(1000);
/// How often an open menu asks again how things stand: an answer comes from the title's threads.
const LOOK_EVERY: Duration = Duration::from_millis(200);
/// So long an answer is shown.
const SAID_FOR: Duration = Duration::from_secs(4);
/// So many sections stand in the window's dock.
const SECTIONS_SHOWN: usize = 6;

/// Above every page: this is not the player's menu.
const TITLE: &str = "Меню разработчика. Только для проверок, ничего не сохраняется.";
const NOTHING: &str = "Здесь пока ничего нет";

/// Where the menu gets its pages and what it calls: [`crate::dev`], or a test's own.
struct Source {
    pages: fn() -> Vec<Page>,
    press: fn(usize, usize),
    turn: fn(usize, usize, i32),
    said: fn() -> Option<(String, Instant)>,
}

const TITLES: Source = Source { pages: dev::pages, press: dev::press, turn: dev::turn, said: dev::said };

struct Menu {
    open: bool,
    page: usize,
    /// The row chosen on each page.
    rows: Vec<usize>,
    /// The actions and whether F5 was held at the last poll.
    held: u32,
    key_held: bool,
    /// The direction repeating and when it repeats next.
    repeat: Option<(u32, Instant)>,
    /// Closed since then, and the keys that were held are not yet let go.
    swallow: Option<Instant>,
    /// The last press came from a pad: the help names its buttons.
    pad: bool,
    /// What is drawn, and when it was looked at last ([`LOOK_EVERY`]).
    shown: Option<(SettingsView, Instant)>,
    /// F10 had the input at the last poll.
    f10: bool,
}

static MENU: Mutex<Menu> = Mutex::new(Menu::NEW);

/// F5, pressed by the bench's command `menu`.
pub(crate) static PRESSED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// What a poll of the input is to the developer menu.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Share {
    /// It took it: neither F10 nor the title gets it.
    Taken,
    /// It goes on to F10, and to the title if F10 leaves it.
    Passed,
}

/// Both menus' share of a poll: the developer menu's where it is on, then F10's
/// ([`menu::input_with_keys`], whose arguments and answer these are). They never lie open
/// together: F5 does nothing over F10, and F10 closes the developer menu.
pub fn input_of_both(held: u32, anything: bool, raw_vks: &[u8]) -> bool {
    if !dev::on() {
        return menu::input_with_keys(held, anything, raw_vks);
    }
    let mut m = MENU.lock().unwrap_or_else(PoisonError::into_inner);
    if m.poll(&TITLES, held, anything, raw_vks, Instant::now()) == Share::Taken {
        // F10 sees all keys let go: a value that waits there is still given.
        menu::input_with_keys(0, false, &[]);
        return true;
    }
    m.f10 = menu::input_with_keys(held, anything, raw_vks);
    m.f10
}

impl Menu {
    const NEW: Menu = Menu {
        open: false,
        page: 0,
        rows: Vec::new(),
        held: 0,
        key_held: false,
        repeat: None,
        swallow: None,
        pad: false,
        shown: None,
        f10: false,
    };

    fn poll(&mut self, from: &Source, held: u32, anything: bool, raw_vks: &[u8], now: Instant) -> Share {
        let pressed = held & !self.held;
        self.held = held;
        let key = raw_vks.contains(&F5) || PRESSED.swap(false, std::sync::atomic::Ordering::Relaxed);
        let key_pressed = !std::mem::replace(&mut self.key_held, key) && key;
        if !self.open && self.f10 {
            return Share::Passed;
        }
        if pressed != 0 || key_pressed {
            self.pad = raw_vks.is_empty();
        }
        if key_pressed {
            if self.open {
                self.close(Some(now));
            } else {
                self.open = true;
                self.swallow = None;
                self.show(from, now);
            }
            return Share::Taken;
        }
        if !self.open {
            if anything && self.swallow.is_some_and(|since| now.duration_since(since) < SWALLOW_MOST) {
                return Share::Taken;
            }
            self.swallow = None;
            return Share::Passed;
        }
        if pressed & TOGGLE != 0 {
            // F10 opens in its place at this very poll.
            self.close(None);
            return Share::Passed;
        }
        let mut act = pressed;
        match self.repeat {
            _ if pressed & DIRECTIONS != 0 => {
                let d = pressed & DIRECTIONS;
                self.repeat = Some((d & d.wrapping_neg(), now + REPEAT_AFTER));
            }
            Some((d, _)) if held & d == 0 => self.repeat = None,
            Some((d, at)) if now >= at => {
                act |= d;
                self.repeat = Some((d, now + REPEAT_EVERY));
            }
            _ => {}
        }
        if act & BACK != 0 {
            self.close(Some(now));
            return Share::Taken;
        }
        if act != 0 {
            self.act(from, act, raw_vks);
        }
        if act != 0 || self.shown.as_ref().is_none_or(|(_, at)| now.duration_since(*at) >= LOOK_EVERY) {
            self.show(from, now);
        }
        Share::Taken
    }

    fn close(&mut self, swallow: Option<Instant>) {
        self.open = false;
        self.repeat = None;
        self.shown = None;
        self.swallow = swallow;
        overlay::hide();
    }

    /// The page and row chosen, inside `pages`: a page may be shorter than when it was left.
    fn place(&self, pages: &[Page]) -> (usize, usize) {
        let page = self.page.min(pages.len().saturating_sub(1));
        let rows = pages.get(page).map_or(0, |page| page.rows.len());
        (page, self.rows.get(page).copied().unwrap_or(0).min(rows.saturating_sub(1)))
    }

    fn act(&mut self, from: &Source, act: u32, raw_vks: &[u8]) {
        let pages = (from.pages)();
        let (page, at) = self.place(&pages);
        let Some(rows) = pages.get(page).map(|page| &page.rows) else { return };
        let (up, down) = (act & PREV_PAGE != 0, act & NEXT_PAGE != 0);
        let (row_up, row_down) = (up && raw_vks.contains(&PAGE_UP), down && raw_vks.contains(&PAGE_DOWN));
        if up && !row_up || down && !row_down {
            self.page = (page + if up { pages.len() - 1 } else { 1 }) % pages.len();
            return;
        }
        self.page = page;
        let Some(row) = rows.get(at) else { return };
        let last = rows.len() - 1;
        let to = match act {
            _ if act & UP != 0 => at.checked_sub(1).unwrap_or(last),
            _ if act & DOWN != 0 => if at == last { 0 } else { at + 1 },
            _ if row_up => at.saturating_sub(look::JUMP),
            _ if row_down => (at + look::JUMP).min(last),
            _ => at,
        };
        if self.rows.len() < pages.len() {
            self.rows.resize(pages.len(), 0);
        }
        self.rows[page] = to;
        if to != at {
            return;
        }
        if act & CONFIRM != 0 {
            (from.press)(page, at);
            return;
        }
        let right = act & RIGHT != 0;
        let turns = match row.value {
            Value::Press => false,
            // Only the way its arrow shows: a key held does not turn it to and fro.
            Value::Switch(on) => on != right,
            Value::Pick { .. } => true,
        };
        if turns && act & (LEFT | RIGHT) != 0 {
            (from.turn)(page, at, if right { 1 } else { -1 });
        }
    }

    fn view(&self, from: &Source, now: Instant) -> SettingsView {
        let w = &WORDS;
        let pages = (from.pages)();
        let (page, at) = self.place(&pages);
        let mut rows = vec![Row::Note(TITLE.into())];
        let selected = rows.len() + at;
        let mut about = "";
        let mut row_keys = Vec::new();
        if let Some(shown) = pages.get(page) {
            let icon = icon(shown.name);
            for row in &shown.rows {
                let control = control(&row.value, self.pad, w);
                rows.push(Row::Setting(Setting { label: row.name.clone(), control, note: None, quiet: false, icon }));
            }
            if let Some(row) = shown.rows.get(at) {
                about = row.hint;
                row_keys = keys(&row.value, self.pad, w);
            }
        }
        if rows.len() == 1 {
            let control = Control::Fixed(String::new());
            rows.push(Row::Setting(Setting { label: NOTHING.into(), control, note: None, quiet: false, icon: "flask-conical" }));
        }
        let said = (from.said)().filter(|(_, at)| now.saturating_duration_since(*at) < SAID_FOR);
        let lead = said.map(|(text, _)| Lead { text, tone: Tone::Plain });
        // An answer that leaves no room for the hint stands alone.
        if lead.as_ref().is_some_and(|lead| !look::about_fits(&lead.text, about)) {
            about = "";
        }
        // The dock holds only so many: those around the page chosen.
        let first = page.saturating_sub(SECTIONS_SHOWN / 2).min(pages.len().saturating_sub(SECTIONS_SHOWN));
        let docked = || pages.iter().skip(first).take(SECTIONS_SHOWN);
        SettingsView {
            sections: docked().map(|page| page.name.into()).collect(),
            icons: docked().map(|page| icon(page.name)).collect(),
            section: page - first,
            rows,
            selected,
            lead,
            about: about.into(),
            row_keys,
            sheet_keys: if self.pad {
                vec![hint("LB RB", w.section), hint("B", w.close)]
            } else {
                vec![hint("Tab", w.section), hint("F5", w.close)]
            },
        }
    }

    /// The menu as it stands, shown from the next present if it is not what is shown.
    fn show(&mut self, from: &Source, now: Instant) {
        let view = self.view(from, now);
        if self.shown.as_ref().is_none_or(|(shown, _)| *shown != view) {
            overlay::show(view.clone());
        }
        self.shown = Some((view, now));
    }
}

fn enter(pad: bool) -> &'static str {
    if pad { "A" } else { "Enter" }
}

fn hint(key: &str, action: &str) -> KeyHint {
    KeyHint { keys: vec![key.into()], action: action.into() }
}

/// What the keys do with a row, for the help line.
fn keys(value: &Value, pad: bool, w: &Words) -> Vec<KeyHint> {
    let mut keys = vec![hint("↑↓", w.choose)];
    if !matches!(value, Value::Press) {
        keys.push(hint("←→", w.change));
    }
    if !matches!(value, Value::Switch(_)) {
        keys.push(hint(enter(pad), w.run));
    }
    keys
}

/// A row's value as F10 writes one of its kind.
fn control(value: &Value, pad: bool, w: &Words) -> Control {
    match value {
        Value::Press => Control::Action(fill(w.press_enter, &[enter(pad)])),
        Value::Switch(on) => Control::Choice { text: (w.value)(if *on { "on" } else { "off" }), less: *on, more: !*on },
        Value::Pick { at, of } => match of.get(*at) {
            Some(text) => Control::Choice { text: text.clone(), less: of.len() > 1, more: of.len() > 1 },
            None => Control::Fixed(w.not_there.into()),
        },
    }
}

/// The icon of a page, by what its name speaks of.
fn icon(name: &str) -> &'static str {
    let name = name.to_lowercase();
    let about = [
        ("машин", "car"), ("транспорт", "car"), ("телепорт", "move"), ("мест", "move"), ("игрок", "user"),
        ("люди", "users"), ("погод", "cloud"), ("врем", "timer"), ("мир", "mountain"), ("камер", "eye"),
        ("автопилот", "gamepad-2"), ("картин", "image"), ("проверк", "gauge"), ("тест", "gauge"), ("оруж", "crosshair"),
    ];
    about.iter().find(|(part, _)| name.contains(part)).map_or("flask-conical", |(_, icon)| icon)
}

#[cfg(test)]
mod tests {
    use std::cell::{Cell, RefCell};

    use super::*;
    use crate::dev::Row as DevRow;

    thread_local! {
        /// What the menu called: a press, or a turn and its way.
        static CALLS: RefCell<Vec<(usize, usize, Option<i32>)>> = const { RefCell::new(Vec::new()) };
        static SHORT: Cell<bool> = const { Cell::new(false) };
        static SAID: RefCell<Option<(String, Instant)>> = const { RefCell::new(None) };
    }

    fn row(name: &str, value: Value) -> DevRow {
        DevRow { name: name.into(), hint: "Что делает строка.", value }
    }

    /// Two pages; the second has three rows, or one while [`SHORT`].
    fn pages() -> Vec<Page> {
        let cars = Value::Pick { at: 1, of: vec!["Cheetah".into(), "Banshee".into(), "Sabre".into()] };
        let mut player = vec![row("Неуязвимость", Value::Switch(true)), row("Вылечить", Value::Press), row("Розыск", Value::Switch(false))];
        player.truncate(if SHORT.get() { 1 } else { 3 });
        vec![
            Page { name: "Машины", rows: vec![row("Заспавнить и сесть", cars), row("Починить", Value::Press)] },
            Page { name: "Игрок", rows: player },
        ]
    }

    const TEST: Source = Source {
        pages,
        press: |page, row| CALLS.with_borrow_mut(|calls| calls.push((page, row, None))),
        turn: |page, row, by| CALLS.with_borrow_mut(|calls| calls.push((page, row, Some(by)))),
        said: || SAID.with_borrow(Clone::clone),
    };

    fn opened() -> Menu {
        let mut m = Menu::NEW;
        assert_eq!(m.poll(&TEST, 0, true, &[F5], Instant::now()), Share::Taken);
        assert!(m.open);
        m.poll(&TEST, 0, false, &[], Instant::now());
        m
    }

    /// A key goes down and up.
    fn press(m: &mut Menu, action: u32, vk: u8) -> Share {
        let share = m.poll(&TEST, action, true, &[vk], Instant::now());
        m.poll(&TEST, 0, false, &[], Instant::now());
        share
    }

    fn calls() -> Vec<(usize, usize, Option<i32>)> {
        CALLS.take()
    }

    fn settings(view: &SettingsView) -> Vec<&Setting> {
        view.rows.iter().filter_map(|row| match row {
            Row::Setting(setting) => Some(setting),
            Row::Note(_) => None,
        }).collect()
    }

    #[test]
    fn the_view_holds_both_pages_with_every_row() {
        let mut m = opened();
        let view = m.view(&TEST, Instant::now());
        assert_eq!((view.sections.as_slice(), view.section), (["Машины".to_owned(), "Игрок".to_owned()].as_slice(), 0));
        assert_eq!(view.icons, ["car", "user"]);
        assert!(matches!(&view.rows[0], Row::Note(text) if text.starts_with("Меню разработчика")));
        let rows = settings(&view);
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0].control, Control::Choice { text: "Banshee".into(), less: true, more: true });
        assert_eq!(rows[1].control, Control::Action("Нажми Enter".into()));
        assert_eq!(view.about, "Что делает строка.");
        assert!(matches!(&view.rows[view.selected], Row::Setting(row) if row.label == "Заспавнить и сесть"));

        press(&mut m, NEXT_PAGE, 0x09);
        let view = m.view(&TEST, Instant::now());
        assert_eq!(view.section, 1);
        let rows = settings(&view);
        assert_eq!(rows.iter().map(|row| row.label.as_str()).collect::<Vec<_>>(), ["Неуязвимость", "Вылечить", "Розыск"]);
        // A switch as F10 writes one, with its arrow where it can still go.
        assert_eq!(rows[0].control, Control::Choice { text: (WORDS.value)("on"), less: true, more: false });
        assert_eq!(rows[2].control, Control::Choice { text: (WORDS.value)("off"), less: false, more: true });
        let _ = view.draw(&larp_overlay::Theme::GLASS, 1.0, 720.0);
    }

    #[test]
    fn the_choice_stays_inside_and_is_kept_when_closed() {
        let mut m = opened();
        let place = |m: &Menu| m.place(&pages());
        press(&mut m, UP, 0x26);
        assert_eq!(place(&m), (0, 1));
        press(&mut m, DOWN, 0x28);
        assert_eq!(place(&m), (0, 0));
        press(&mut m, PREV_PAGE, 0x09);
        assert_eq!(place(&m), (1, 0));
        // The page keys move along the rows, not between the pages.
        press(&mut m, NEXT_PAGE, PAGE_DOWN);
        assert_eq!(place(&m), (1, 2));
        press(&mut m, NEXT_PAGE, 0x09);
        assert_eq!(place(&m), (0, 0));
        press(&mut m, NEXT_PAGE, 0x09);
        assert_eq!(place(&m), (1, 2));

        assert_eq!(press(&mut m, 0, F5), Share::Taken);
        assert!(!m.open);
        press(&mut m, 0, F5);
        assert!(m.open);
        assert_eq!(place(&m), (1, 2));

        // The page got shorter.
        SHORT.set(true);
        assert_eq!(place(&m), (1, 0));
        let view = m.view(&TEST, Instant::now());
        assert!(view.selected < view.rows.len());
        press(&mut m, CONFIRM, 0x0D);
        assert_eq!(calls(), [(1, 0, None)]);
        SHORT.set(false);
    }

    #[test]
    fn enter_and_the_arrows_call_with_the_right_numbers_and_the_menu_stays() {
        let mut m = opened();
        press(&mut m, CONFIRM, 0x0D);
        press(&mut m, RIGHT, 0x27);
        press(&mut m, LEFT, 0x25);
        press(&mut m, DOWN, 0x28);
        press(&mut m, CONFIRM, 0x0D);
        // There is nothing to turn on a plain press.
        press(&mut m, RIGHT, 0x27);
        press(&mut m, NEXT_PAGE, 0x09);
        press(&mut m, UP, 0x26);
        press(&mut m, CONFIRM, 0x0D);
        assert_eq!(calls(), [(0, 0, None), (0, 0, Some(1)), (0, 0, Some(-1)), (0, 1, None), (1, 2, None)]);
        // A switch that is off turns to the right alone.
        press(&mut m, LEFT, 0x25);
        press(&mut m, RIGHT, 0x27);
        assert_eq!(calls(), [(1, 2, Some(1))]);
        assert!(m.open);
    }

    #[test]
    fn a_direction_held_repeats_and_enter_does_not() {
        let mut m = opened();
        let start = Instant::now();
        for ms in 0..=530 {
            m.poll(&TEST, RIGHT | CONFIRM, true, &[0x27, 0x0D], start + Duration::from_millis(ms));
        }
        // Enter went first; then the arrow alone, after 350, 440 and 530 ms.
        assert_eq!(calls(), [(0, 0, None), (0, 0, Some(1)), (0, 0, Some(1)), (0, 0, Some(1))]);
    }

    #[test]
    fn the_title_gets_nothing_until_the_closing_key_is_let_go() {
        let mut m = opened();
        let now = Instant::now();
        assert_eq!(m.poll(&TEST, BACK, true, &[0x1B], now), Share::Taken);
        assert!(!m.open);
        assert_eq!(m.poll(&TEST, BACK, true, &[0x1B], now + Duration::from_millis(100)), Share::Taken);
        assert_eq!(m.poll(&TEST, 0, false, &[], now + Duration::from_millis(200)), Share::Passed);
        assert_eq!(m.poll(&TEST, BACK, true, &[0x1B], now + Duration::from_millis(300)), Share::Passed);
        // A key that never reads as let go does not keep the title's input for good.
        let mut m = opened();
        m.poll(&TEST, BACK, true, &[0x1B], now);
        assert_eq!(m.poll(&TEST, BACK, true, &[0x1B], now + SWALLOW_MOST), Share::Passed);
    }

    #[test]
    fn it_and_f10_are_never_open_together() {
        let mut m = opened();
        // F10 closes this one, and gets its own press.
        assert_eq!(press(&mut m, TOGGLE, 0x79), Share::Passed);
        assert!(!m.open);
        // F5 over F10 does nothing, nor when F10 closes under a key still held.
        m.f10 = true;
        assert_eq!(m.poll(&TEST, 0, true, &[F5], Instant::now()), Share::Passed);
        m.f10 = false;
        assert_eq!(m.poll(&TEST, 0, true, &[F5], Instant::now()), Share::Passed);
        assert!(!m.open);
    }

    #[test]
    fn an_answer_is_shown_for_a_while() {
        let m = opened();
        let now = Instant::now();
        SAID.set(Some(("Готово: Banshee.".into(), now)));
        assert_eq!(m.view(&TEST, now).lead.unwrap().text, "Готово: Banshee.");
        assert_eq!(m.view(&TEST, now + SAID_FOR).lead, None);
        SAID.set(Some(("Очень длинный ответ. ".repeat(12), now)));
        assert_eq!(m.view(&TEST, now).about, "");
        SAID.set(None);
    }

    #[test]
    fn a_long_row_of_pages_moves_past_the_dock() {
        fn many() -> Vec<Page> {
            ["1", "2", "3", "4", "5", "6", "7", "8"].map(|name| Page { name, rows: Vec::new() }).into()
        }
        let source = Source { pages: many, ..TEST };
        let mut m = Menu::NEW;
        for page in 0..8 {
            m.page = page;
            let view = m.view(&source, Instant::now());
            assert_eq!(view.sections.len(), SECTIONS_SHOWN);
            assert_eq!(view.sections[view.section], (page + 1).to_string());
        }
    }

    /// For the eye: every page into the folder `LARP_TEST_OUT`, each pixel as four bytes with its cover last.
    #[test]
    #[ignore = "writes pictures"]
    fn pictures_of_every_page() {
        let to = std::env::var("LARP_TEST_OUT").unwrap();
        let mut m = Menu::NEW;
        for page in 0..dev::pages().len() {
            m.page = page;
            let picture = m.view(&TITLES, Instant::now()).draw(&larp_overlay::Theme::GLASS, 1.5, 720.0);
            let bytes: Vec<u8> = picture.pixels.iter().zip(&picture.alpha).flat_map(|(&[r, g, b], &a)| [r, g, b, a]).collect();
            std::fs::write(format!("{to}/dev{page}-{}x{}.rgba", picture.width, picture.height), bytes).unwrap();
        }
    }

    /// Every row the menu really has, as it stands without a title: its text is not cut.
    #[test]
    fn the_real_pages_fit_the_window() {
        let mut m = Menu::NEW;
        for (page, shown) in dev::pages().iter().enumerate() {
            m.page = page;
            m.rows = vec![0; page + 1];
            for (at, row) in shown.rows.iter().enumerate() {
                m.rows[page] = at;
                assert!(look::name_fits(&row.name), "{}", row.name);
                assert!(look::about_fits("", row.hint), "{}: {}", row.name, row.hint);
                if let Value::Pick { of, .. } = &row.value {
                    for text in of {
                        assert!(look::row_fits(&row.name, text) && look::value_fits(text), "{}: {text}", row.name);
                    }
                }
                let view = m.view(&TITLES, Instant::now());
                assert!(matches!(&view.rows[view.selected], Row::Setting(setting) if setting.label == row.name));
            }
        }
    }
}
