//! A developer's menu for tests of the city: make a vehicle, go anywhere, set the hour and the
//! weather, let the title drive. Story mode, offline. Off, and free, without `LARP_DEV_MENU=1`.
//!
//! The menu (`crate::settings`) and the test bench's file of commands ([`commands`]) only leave
//! orders in a queue; they are carried out once a frame inside one of the title's own script
//! threads ([`title`], [`doing`]). Money, the story's progress and saving are not touched.

mod awake;
mod commands;
mod doing;
mod lists;
mod title;

use std::collections::VecDeque;
use std::fmt::Write;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use doing::What;
use lists::{CARS, PLACES, SPEEDS, TIMES, WEATHERS};

const BUILD_1_0_2_1: &str = "b99f876b74d4a77f";

#[derive(Clone, Debug, PartialEq)]
pub struct Page {
    pub name: &'static str,
    pub rows: Vec<Row>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Row {
    pub name: String,
    pub hint: &'static str,
    pub value: Value,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Value {
    Press,
    Switch(bool),
    Pick { at: usize, of: Vec<String> },
}

const PAGES: [&str; 5] = ["Машина", "Телепорт", "Мир", "Игрок", "Автопилот"];

/// What can be chosen from a list, as an index into [`Shown::picks`].
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Pick {
    Car,
    Place,
    Time,
    Weather,
    Speed,
}

/// How the menu's rows stand. The tick sets the switches when they are done.
#[derive(Clone, Copy, Debug)]
struct Shown {
    picks: [usize; 5],
    hard: bool,
    god: bool,
    no_cops: bool,
    clock_stopped: bool,
}

impl Shown {
    const NEW: Shown =
        Shown { picks: [0, 0, 1, 0, 1], hard: false, god: false, no_cops: false, clock_stopped: false };
}

struct Order {
    what: What,
    /// The line of the commands' file it came from; None: from the menu.
    line: Option<u64>,
}

static ON: AtomicBool = AtomicBool::new(false);
static SHOWN: Mutex<Shown> = Mutex::new(Shown::NEW);
static ORDERS: Mutex<VecDeque<Order>> = Mutex::new(VecDeque::new());
static SAID: Mutex<Option<(String, Instant)>> = Mutex::new(None);
static ANSWERS: Mutex<String> = Mutex::new(String::new());
/// When the tick last had a player.
static WORLD: Mutex<Option<Instant>> = Mutex::new(None);

/// So many presses wait at most; the file's commands all do.
const MOST_PRESSES: usize = 4;

fn lock<T>(of: &Mutex<T>) -> MutexGuard<'_, T> {
    of.lock().unwrap_or_else(PoisonError::into_inner)
}

/// `LARP_DEV_MENU=1`, the build is the known one, and the title's code is as we know it.
pub fn on() -> bool {
    ON.load(Ordering::Relaxed)
}

/// How far the bench has the right stick pushed to the side now ([`awake`]); 0: not at all.
pub(crate) fn stick_nudge() -> f32 {
    if on() { awake::push() } else { 0.0 }
}

/// Puts the menu's hook in, if it is asked for and the image is build 1.0.2.1 (`blake3_hex`).
/// Call before the title runs.
pub fn install_for(blake3_hex: &str, base: usize) {
    if !std::env::var("LARP_DEV_MENU").is_ok_and(|v| v.trim() == "1") {
        return;
    }
    if !blake3_hex.to_ascii_lowercase().starts_with(BUILD_1_0_2_1) {
        tracing::warn!("dev menu: not for this build, off");
        return;
    }
    // SAFETY: the mapped image of build 1.0.2.1, and no title thread runs yet.
    if let Err(error) = unsafe { title::install(base, doing::tick) } {
        tracing::warn!(error, "dev menu: the title's code is not as known, off");
        return;
    }
    ON.store(true, Ordering::Relaxed);
    tracing::info!("dev menu: on (F5)");
    if let Some(path) = std::env::var_os("LARP_DEV_COMMANDS").filter(|p| !p.is_empty()) {
        commands::watch(path.as_ref());
    }
}

/// What Enter does in a row.
enum Act {
    Do(What),
    /// The same for a list; left and right move the choice.
    With(Pick, What),
}

/// A page's rows as they are shown, each with what it does.
fn rows(page: usize, shown: &Shown) -> Vec<(Row, Act)> {
    let press = |name: &str, hint, what| (Row { name: name.into(), hint, value: Value::Press }, Act::Do(what));
    let switch =
        |name: &str, hint, on, what| (Row { name: name.into(), hint, value: Value::Switch(on) }, Act::Do(what));
    let pick = |name: &str, hint, which: Pick, of: Vec<String>, what| {
        let at = shown.picks[which as usize];
        (Row { name: name.into(), hint, value: Value::Pick { at, of } }, Act::With(which, what))
    };
    let car = CARS[shown.picks[Pick::Car as usize]].model;
    let speed = SPEEDS[shown.picks[Pick::Speed as usize]];
    let make = || What::Spawn { model: car.into(), sit: true };
    match page {
        0 => vec![
            pick(
                "Модель",
                "Влево и вправо выбирают, Enter ставит машину",
                Pick::Car,
                CARS.iter().map(|c| format!("{}, {}", c.model, c.what)).collect(),
                make(),
            ),
            press("Заспавнить и сесть", "Машина появится впереди, ты сразу за рулём", make()),
            press("Починить", "Кузов, мотор, колёса и грязь", What::Fix),
            press("Удалить мою", "Убирает машину, которую сделало это меню", What::Remove),
            switch("Неубиваемая машина", "Та, в которой ты едешь", shown.hard, What::Hard(!shown.hard)),
            press("Разогнать", "Плюс 15 м/с к скорости", What::Push(None)),
        ],
        1 => vec![
            press("К метке на карте", "На дорогу рядом с меткой", What::Waypoint),
            pick(
                "Место",
                "Влево и вправо выбирают, Enter переносит, можно вместе с машиной",
                Pick::Place,
                PLACES.iter().map(|p| p.name.into()).collect(),
                What::Place(shown.picks[Pick::Place as usize]),
            ),
            press("Запомнить место", "Где ты сейчас, до выхода из игры", What::Remember),
            press("Вернуться", "На запомненное место, а без него туда, где был до телепорта", What::Return),
        ],
        2 => {
            let time = shown.picks[Pick::Time as usize];
            vec![
                pick(
                    "Время",
                    "Влево и вправо выбирают, Enter ставит",
                    Pick::Time,
                    TIMES.iter().map(|t| t.0.into()).collect(),
                    What::Time { hour: TIMES[time].1, minute: 0, stop: false },
                ),
                switch(
                    "Остановить часы",
                    "Время суток не меняется",
                    shown.clock_stopped,
                    What::StopClock(!shown.clock_stopped),
                ),
                pick(
                    "Погода",
                    "Влево и вправо выбирают, Enter ставит",
                    Pick::Weather,
                    WEATHERS.iter().map(|w| w.0.into()).collect(),
                    What::Weather(shown.picks[Pick::Weather as usize]),
                ),
            ]
        }
        3 => vec![
            switch("Бессмертие", "Урон не проходит", shown.god, What::God(!shown.god)),
            switch("Без полиции", "Розыска нет, полиция не замечает", shown.no_cops, What::NoCops(!shown.no_cops)),
        ],
        4 => vec![
            press("Ехать по городу", "Едет сам, как обычные машины", What::Wander(speed)),
            press("Ехать к метке", "Едет сам к метке на карте", What::DriveTo(None, speed)),
            press("Стоп", "Отдаёт руль тебе", What::StopDriving),
            pick(
                "Скорость",
                "Меняется и на ходу",
                Pick::Speed,
                SPEEDS.iter().map(|v| format!("{v:.0} м/с ({:.0} км/ч)", v * 3.6)).collect(),
                What::Speed(speed),
            ),
        ],
        _ => Vec::new(),
    }
}

/// The menu as things stand now.
pub fn pages() -> Vec<Page> {
    let shown = *lock(&SHOWN);
    let page = |(n, &name)| Page { name, rows: rows(n, &shown).into_iter().map(|(row, _)| row).collect() };
    PAGES.iter().enumerate().map(page).collect()
}

/// Enter in a row.
pub fn press(page: usize, row: usize) {
    let shown = *lock(&SHOWN);
    if let Some((_, Act::Do(what) | Act::With(_, what))) = rows(page, &shown).into_iter().nth(row) {
        order_from_menu(what);
    }
}

/// Left or right in a row: moves along a list, turns a switch.
pub fn turn(page: usize, row: usize, by: i32) {
    let mut shown = lock(&SHOWN);
    match rows(page, &shown).into_iter().nth(row) {
        Some((Row { value: Value::Pick { at, of }, .. }, Act::With(which, _))) => {
            let at = (at as i64 + i64::from(by)).rem_euclid(of.len().max(1) as i64) as usize;
            shown.picks[which as usize] = at;
            drop(shown);
            if which == Pick::Speed {
                order_from_menu(What::Speed(SPEEDS[at]));
            }
        }
        Some((Row { value: Value::Switch(_), .. }, Act::Do(what))) => {
            drop(shown);
            order_from_menu(what);
        }
        _ => {}
    }
}

/// The last answer, for the foot of the menu.
pub fn said() -> Option<(String, Instant)> {
    lock(&SAID).clone()
}

fn say(text: &str) {
    *lock(&SAID) = Some((text.to_owned(), Instant::now()));
}

fn order_from_menu(what: What) {
    // A changed speed alone needs no world: it is there for the next drive.
    if !lock(&WORLD).is_some_and(|at| at.elapsed() < Duration::from_secs(2)) {
        if !matches!(what, What::Speed(_)) {
            say("Мир сейчас стоит: загрузка или пауза. Попробуй в игре");
        }
        return;
    }
    if lock(&ORDERS).iter().filter(|o| o.line.is_none()).count() >= MOST_PRESSES {
        say("Подожди, ещё делаю прошлое");
        return;
    }
    order(what, None);
}

fn order(what: What, line: Option<u64>) {
    lock(&ORDERS).push_back(Order { what, line });
}

/// The end of an order: to the menu's foot, and to the file it came from.
fn done(line: Option<u64>, ok: bool, text: &str) {
    tracing::info!(line, ok, text, "dev menu: done");
    if let Some(line) = line {
        answer(line, ok, text);
    } else {
        say(text);
    }
}

fn answer(line: u64, ok: bool, text: &str) {
    let _ = writeln!(lock(&ANSWERS), "{line} {} {text}", if ok { "ok" } else { "no" });
}

fn take_answers() -> String {
    std::mem::take(&mut *lock(&ANSWERS))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_pages_stand_in_their_order() {
        let shown = Shown::NEW;
        let names = |page: usize| rows(page, &shown).into_iter().map(|(r, _)| r.name).collect::<Vec<_>>();
        assert_eq!(PAGES, ["Машина", "Телепорт", "Мир", "Игрок", "Автопилот"]);
        assert_eq!(
            names(0),
            ["Модель", "Заспавнить и сесть", "Починить", "Удалить мою", "Неубиваемая машина", "Разогнать"]
        );
        assert_eq!(names(1), ["К метке на карте", "Место", "Запомнить место", "Вернуться"]);
        assert_eq!(names(2), ["Время", "Остановить часы", "Погода"]);
        assert_eq!(names(3), ["Бессмертие", "Без полиции"]);
        assert_eq!(names(4), ["Ехать по городу", "Ехать к метке", "Стоп", "Скорость"]);
        assert!(names(5).is_empty());
    }

    #[test]
    fn a_row_does_what_it_shows() {
        let mut shown = Shown::NEW;
        shown.picks[Pick::Car as usize] = 9;
        shown.picks[Pick::Place as usize] = 13;
        shown.picks[Pick::Speed as usize] = 3;
        shown.god = true;
        let what = |page: usize, row: usize| match rows(page, &shown).swap_remove(row).1 {
            Act::Do(what) | Act::With(_, what) => what,
        };
        assert_eq!(what(0, 0), What::Spawn { model: "stanier".into(), sit: true });
        assert_eq!(what(0, 0), what(0, 1));
        assert_eq!(what(1, 1), What::Place(13));
        assert_eq!(what(2, 0), What::Time { hour: 12, minute: 0, stop: false });
        // A switch turns to the other side.
        assert_eq!(what(3, 0), What::God(false));
        assert_eq!(what(3, 1), What::NoCops(true));
        assert_eq!(what(4, 0), What::Wander(35.0));
    }

    #[test]
    fn every_list_holds_its_choice() {
        for page in 0..PAGES.len() {
            for (row, act) in rows(page, &Shown::NEW) {
                match (row.value, act) {
                    (Value::Pick { at, of }, Act::With(..)) => assert!(at < of.len(), "{}", row.name),
                    (Value::Press | Value::Switch(_), Act::Do(_)) => {}
                    _ => panic!("{}: its value is not what it does", row.name),
                }
            }
        }
    }
}
