//! Carries out the developer menu's orders, a step a frame, on the title's script thread.

use std::sync::Mutex;
use std::time::Instant;

use super::lists::{CARS, Kind, PLACES, WEATHERS, apart, kind_of};
use super::title::{Entity, Pinned, Point, Script, Task, model_key};
use super::{Shown, done, lock, say};

#[derive(Clone, Debug, PartialEq)]
pub enum What {
    /// `sit`: at its wheel at once.
    Spawn { model: String, sit: bool },
    Fix,
    /// The vehicle this menu made.
    Remove,
    Hard(bool),
    /// The speed ahead in m/s; None: some more than now.
    Push(Option<f32>),
    /// By its number in [`PLACES`].
    Place(usize),
    Waypoint,
    /// Exactly there; no height: on the ground. The heading in radians.
    Goto { x: f32, y: f32, z: Option<f32>, heading: Option<f32> },
    /// In a room: on foot, with the player's middle (what `where` tells) exactly there, held until
    /// the floor under it is loaded. Never up to another storey or a roof.
    Room { at: Point, heading: Option<f32> },
    Remember,
    Return,
    Time { hour: u32, minute: u32, stop: bool },
    StopClock(bool),
    /// By its number in [`WEATHERS`].
    Weather(usize),
    God(bool),
    NoCops(bool),
    Wander(f32),
    /// None: to the mark on the map.
    DriveTo(Option<Point>, f32),
    StopDriving,
    /// Of the drive that runs.
    Speed(f32),
    Where,
    /// How fast the title's time goes: 0 stops the world and leaves the picture, so that two
    /// settings can be compared on the very same frame.
    Pace(f32),
    /// The title's idle camera is kept away ([`super::awake`]).
    Awake(bool),
    /// Four bytes of the title's own data, read and written: for finding out what a value does.
    Peek(usize),
    Poke(usize, u32),
    /// F5, for the bench, which has no keyboard.
    Menu,
}

/// A trip: the player, in their vehicle if they are in one, is held high above the place until the
/// ground there is loaded (the title loads it round the player), then set down on it and held until
/// it stays at one height. If it does not come, back to where they were.
struct Trip {
    line: Option<u64>,
    name: String,
    x: f32,
    y: f32,
    z: Option<f32>,
    heading: Option<f32>,
    /// The nearest road is taken if it is no farther than this; 0: the very place.
    road: f32,
    from: (Point, f32),
    stage: Stage,
    /// When the stage began, since when the ground reads as loaded, and since when it is at `ground`.
    since: u64,
    loaded: Option<u64>,
    steady: Option<u64>,
    ground: Option<f32>,
    /// Set down on water: there is no ground to wait for.
    wet: bool,
    /// Going back, as the ground did not come.
    back: bool,
    /// How often the player was set down anew on ground that came at another height, and how often
    /// they were caught falling.
    lifts: u32,
    falls: u32,
    /// Into a room ([`What::Room`]): `z` is the player's own height there, and no other will do.
    room: bool,
    /// How much higher than asked the title puts the player.
    rise: f32,
    /// The last ground seen under the place in the room, a floor to stand on or not.
    under: Option<f32>,
    /// Why it goes back, if not for the ground.
    why: Option<String>,
}

impl Trip {
    fn place_in_room(&self) -> Point {
        [self.x, self.y, self.z.unwrap_or_default()]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Stage {
    /// The title plays a scene of its own (after a save is loaded, too) and would take the player
    /// back at its end.
    Scene,
    Above,
    Held,
    /// Held in the room, at the very place.
    Room,
}

const SCENE_MOST: u64 = 35_000;
const ABOVE_MOST: u64 = 20_000;
const HELD_MOST: u64 = 30_000;
const ROOM_MOST: u64 = 30_000;
const BACK_MOST: u64 = 15_000;
/// Loaded for so long before the ground is asked: right after a jump the answer can still speak of
/// the old place, and the question is not safe where nothing is loaded.
const LOADED_FIRST: u64 = 500;
/// The ground can unload once more: so long it must stay at one height, and so long the landing is
/// watched after that.
const STEADY: u64 = 2_000;
const WATCHED: u64 = 10_000;
/// How far below its landing the player is falling.
const FALLEN: f32 = 2.5;
/// The floor of a room lies this far below the player's middle, a metre for one who stands on it.
/// Less, and they would be let go inside the floor; more, and it is another storey's.
const FLOOR_BELOW: std::ops::RangeInclusive<f32> = 0.5..=2.0;
/// The floor is looked for from this little above the player's middle: under the ceiling, or the
/// floor over it would be the answer.
const FLOOR_FROM: f32 = 0.3;

/// Where a trip set the player down, watched for a while.
struct Landing {
    at: Point,
    until: u64,
    falls: u32,
    from: (Point, f32),
    room: bool,
}

enum Job {
    Making { task: Pinned, line: Option<u64>, model: String, sit: bool, until: u64 },
    Seating { car: Entity, line: Option<u64>, model: String, old: Option<Entity>, next: u64, until: u64 },
    Removing { car: Entity, line: Option<u64>, until: u64 },
}

const MAKING_MOST: u64 = 10_000;
/// Vehicles of ours that stay at most: a script of the title may own 98.
const CARS_MOST: usize = 8;

struct Drive {
    to: Option<Point>,
    speed: f32,
    still: Option<u64>,
}

struct World {
    /// Milliseconds of play: a stop of the title counts little, so it uses no waiting time up.
    ms: u64,
    last: Option<Instant>,
    slow_at: u64,
    trip: Option<Trip>,
    landing: Option<Landing>,
    job: Option<Job>,
    /// Tasks given up on. They must be held until they are done, whenever that is.
    late: Vec<Pinned>,
    cars: Vec<Entity>,
    /// What we froze, what we hardened.
    frozen: Vec<Entity>,
    hardened: Vec<Entity>,
    hard: bool,
    god: bool,
    no_cops: bool,
    /// The most stars there could be before `no_cops`.
    stars: u32,
    clock_stopped: bool,
    drive: Option<Drive>,
    remembered: Option<(Point, f32)>,
    before: Option<(Point, f32)>,
    /// The names of models asked for that the menu does not list, by their keys.
    names: Vec<(u64, String)>,
}

static STATE: Mutex<World> = Mutex::new(World {
    ms: 0,
    last: None,
    slow_at: 0,
    trip: None,
    landing: None,
    job: None,
    late: Vec::new(),
    cars: Vec::new(),
    frozen: Vec::new(),
    hardened: Vec::new(),
    hard: false,
    god: false,
    no_cops: false,
    stars: 0,
    clock_stopped: false,
    drive: None,
    remembered: None,
    before: None,
    names: Vec::new(),
});

/// Once a frame, on the title's script thread.
pub fn tick(s: &Script) {
    if let Ok(mut world) = STATE.try_lock() {
        world.tick(s);
    }
}

fn show(change: impl FnOnce(&mut Shown)) {
    change(&mut lock(&super::SHOWN));
}

/// What moves when the player moves: the vehicle, if they are in one.
fn mover(s: &Script, me: Entity) -> Entity {
    let v = s.vehicle_of(me);
    if v.valid() { v } else { me }
}

/// Puts `e` there; one that does not move is let loose and put once more.
fn put_down(s: &Script, e: Entity, at: Point) {
    s.put(e, at);
    if apart(s.place_of(e), at) > 5.0 {
        s.freeze(e, false);
        s.put(e, at);
    }
}

/// The ground at a place whose height is about known: not a roof over it, nor a street under it.
fn ground_at(s: &Script, at: Point) -> Option<f32> {
    let near = |g: &f32| (g - at[2]).abs() < 5.0;
    s.ground([at[0], at[1], at[2] + 3.0])
        .filter(near)
        .or_else(|| s.ground([at[0], at[1], 1000.0]).filter(near))
}

fn high_above(x: f32, y: f32, z: Option<f32>) -> Point {
    [x, y, (z.unwrap_or(0.0) + 50.0).max(150.0)]
}

/// Whether ground at this height is the floor of a room for a player whose middle is at `z`.
fn is_floor(z: f32, ground: f32) -> bool {
    FLOOR_BELOW.contains(&(z - ground))
}

/// Why the player could not be left in a room at `z`. `at`: how high they were held; `loaded`: the
/// ground round them was there; `under`: the last ground seen below.
fn no_room(z: f32, at: f32, loaded: bool, under: Option<f32>) -> String {
    let why = if (at - z).abs() >= 0.05 {
        format!("игра не держит высоту {z:.2}, ставит на {at:.2}")
    } else if !loaded {
        "земля вокруг не загрузилась".into()
    } else {
        match under {
            Some(ground) if is_floor(z, ground) => format!("пол на {ground:.2} не успокоился"),
            Some(ground) => {
                let right = ground + 1.0;
                format!("под высотой {z:.2} пола нет, ближайший на {ground:.2}, для него нужна высота {right:.2}")
            }
            None => format!("под высотой {z:.2} пола нет"),
        }
    };
    format!("В комнату не вышло за {} секунд: {why}. Вернул назад", ROOM_MOST / 1000)
}

fn on_off(name: &str, on: bool) -> String {
    format!("{name}: {}", if on { "включено" } else { "выключено" })
}

const NOT_IN_A_CAR: &str = "Ты не в машине";

impl World {
    fn tick(&mut self, s: &Script) {
        let now = Instant::now();
        let passed = self.last.replace(now).map_or(0, |last| now.duration_since(last).as_millis());
        self.ms += passed.min(100) as u64;
        let me = s.player();
        if !s.exists(me) {
            return;
        }
        *lock(&super::WORLD) = Some(now);
        let slow = self.ms >= self.slow_at;
        if slow {
            self.slow_at = self.ms + 500;
        }
        self.keep_on(s, me, slow);
        self.let_go_of_late(s);
        if let Some(mut trip) = self.trip.take() {
            match self.travel(s, me, &mut trip) {
                None => self.trip = Some(trip),
                Some((ok, text)) => {
                    done(trip.line, ok, &text);
                    self.start_driving(s, me);
                }
            }
            return;
        }
        if let Some(job) = self.job.take() {
            self.job = self.work(s, me, job);
        }
        for _ in 0..8 {
            if self.job.is_some() || self.trip.is_some() {
                break;
            }
            let Some(order) = lock(&super::ORDERS).pop_front() else {
                break;
            };
            tracing::info!(what = ?order.what, line = order.line, "dev menu: begins");
            self.begin(s, me, order.what, order.line);
        }
        self.watch_landing(s, me);
        if slow {
            self.watch_driving(s, me);
        }
    }

    /// What must be said again and again, as the title's scripts set it back.
    fn keep_on(&mut self, s: &Script, me: Entity, slow: bool) {
        if self.no_cops {
            s.unwanted(me, true);
        }
        if !slow {
            return;
        }
        if self.god {
            s.unhurt(me, true);
            s.can_be_damaged(me, false);
        }
        if self.no_cops {
            s.set_most_wanted(0);
            s.police_ignores(me, true);
        }
        if self.hard {
            let v = s.vehicle_of(me);
            if v.valid() {
                s.harden(v, true);
                if !self.hardened.contains(&v) {
                    self.hardened.push(v);
                }
            }
        }
        if self.clock_stopped {
            s.stop_clock(true);
        }
    }

    fn let_go_of_late(&mut self, s: &Script) {
        self.late.retain_mut(|task| match s.look_at(task) {
            Task::Running => true,
            Task::Done(made) => {
                if let Some(car) = made {
                    s.delete(car);
                }
                false
            }
        });
    }

    fn begin(&mut self, s: &Script, me: Entity, what: What, line: Option<u64>) {
        let v = s.vehicle_of(me);
        match what {
            What::Spawn { model, sit } => self.ask_for_car(s, me, model, sit, line),
            What::Fix if v.valid() => {
                s.fix(v);
                done(line, true, "Починил");
            }
            What::Remove => self.remove(s, me, line),
            What::Hard(on) => {
                self.hard = on;
                if !on {
                    for v in self.hardened.drain(..).filter(|&v| s.exists(v)) {
                        s.harden(v, false);
                    }
                }
                self.slow_at = 0;
                show(|shown| shown.hard = on);
                done(line, true, &on_off("Неубиваемая машина", on));
            }
            What::Push(speed) if v.valid() => {
                let speed = speed.unwrap_or_else(|| s.speed(v) + 15.0);
                s.push(v, speed);
                done(line, true, &format!("Скорость {speed:.0} м/с"));
            }
            What::Place(n) => {
                let Some(place) = PLACES.get(n) else {
                    return done(line, false, "Нет такого места");
                };
                self.set_out(s, me, line, place.name, (place.x, place.y, None), None, 1500.0);
            }
            What::Waypoint => match s.waypoint() {
                Some([x, y, z]) => {
                    self.set_out(s, me, line, "метка", (x, y, (z > 1.0).then_some(z)), None, 150.0);
                }
                None => done(line, false, "Метки на карте нет, поставь её"),
            },
            What::Goto { x, y, z, heading } => self.set_out(s, me, line, "точка", (x, y, z), heading, 0.0),
            What::Room { .. } if v.valid() => done(line, false, "В комнату только пешком, выйди из машины"),
            What::Room { at: [x, y, z], heading } => {
                self.set_out(s, me, line, "комната", (x, y, Some(z)), heading, 0.0);
                if let Some(trip) = &mut self.trip {
                    trip.room = true;
                }
            }
            What::Remember => {
                let e = mover(s, me);
                self.remembered = Some((s.place_of(e), s.heading(e)));
                done(line, true, "Запомнил это место");
            }
            What::Return => match self.remembered.or(self.before) {
                Some(([x, y, z], heading)) => {
                    self.set_out(s, me, line, "прошлое место", (x, y, Some(z)), Some(heading), 0.0);
                }
                None => done(line, false, "Возвращаться некуда"),
            },
            What::Time { hour, minute, stop } => {
                s.set_time(hour, minute);
                if stop {
                    self.stop_clock(s, true);
                }
                done(line, true, &format!("Время {hour:02}:{minute:02}{}", if stop { ", часы стоят" } else { "" }));
            }
            What::StopClock(stop) => {
                self.stop_clock(s, stop);
                done(line, true, if stop { "Часы стоят" } else { "Часы идут" });
            }
            What::Weather(n) => {
                let Some((shown, _, name)) = WEATHERS.get(n) else {
                    return done(line, false, "Нет такой погоды");
                };
                s.set_weather(*name);
                done(line, true, &format!("Погода: {}", shown.to_lowercase()));
            }
            What::God(on) => {
                self.god = on;
                if !on {
                    s.unhurt(me, false);
                    s.can_be_damaged(me, true);
                }
                self.slow_at = 0;
                show(|shown| shown.god = on);
                done(line, true, &on_off("Бессмертие", on));
            }
            What::NoCops(on) => {
                if on && !self.no_cops {
                    self.stars = s.most_wanted();
                }
                if !on && self.no_cops {
                    s.unwanted(me, false);
                    s.police_ignores(me, false);
                    s.set_most_wanted(if (1..=6).contains(&self.stars) { self.stars } else { 5 });
                }
                self.no_cops = on;
                self.slow_at = 0;
                show(|shown| shown.no_cops = on);
                done(line, true, &on_off("Без полиции", on));
            }
            What::Wander(speed) if v.valid() => {
                self.drive = Some(Drive { to: None, speed, still: None });
                self.start_driving(s, me);
                done(line, true, &format!("Еду по городу, {speed:.0} м/с"));
            }
            What::DriveTo(to, speed) if v.valid() => {
                let Some(to) = to.or_else(|| s.waypoint()) else {
                    return done(line, false, "Метки на карте нет, поставь её");
                };
                self.drive = Some(Drive { to: Some(to), speed, still: None });
                self.start_driving(s, me);
                done(line, true, &format!("Еду к {:.0} {:.0}, {speed:.0} м/с", to[0], to[1]));
            }
            What::StopDriving => {
                if self.drive.take().is_some() {
                    s.stop_tasks(me);
                }
                done(line, true, "Автопилот выключен");
            }
            What::Speed(speed) => {
                if let Some(drive) = &mut self.drive {
                    drive.speed = speed;
                    self.start_driving(s, me);
                }
                done(line, true, &format!("Скорость автопилота {speed:.0} м/с"));
            }
            What::Where => done(line, true, &self.place_in_words(s, me)),
            What::Pace(part) => {
                s.set_pace(part);
                done(line, true, &format!("Время игры идёт с долей {part}"));
            }
            What::Awake(on) => {
                super::awake::set(on);
                done(line, true, &on_off("Камера бездействия отгоняется", on));
            }
            What::Peek(at) => match s.peek(at) {
                Some(v) => done(line, true, &format!("{at:#x}: {v:#x} {v} {}", f32::from_bits(v))),
                None => done(line, false, "Это не данные игры"),
            },
            What::Poke(at, bits) => match s.poke(at, bits) {
                Some(was) => done(line, true, &format!("{at:#x}: было {was:#x}, стало {bits:#x}")),
                None => done(line, false, "Это не данные игры"),
            },
            What::Menu => {
                crate::settings::devmenu::PRESSED.store(true, std::sync::atomic::Ordering::Relaxed);
                done(line, true, "F5");
            }
            What::Fix | What::Push(_) | What::Wander(_) | What::DriveTo(..) => done(line, false, NOT_IN_A_CAR),
        }
    }

    fn stop_clock(&mut self, s: &Script, stop: bool) {
        s.stop_clock(stop);
        self.clock_stopped = stop;
        show(|shown| shown.clock_stopped = stop);
    }

    /// `x y z heading speed model`, the heading in degrees, for the bench.
    fn place_in_words(&self, s: &Script, me: Entity) -> String {
        let v = s.vehicle_of(me);
        let e = if v.valid() { v } else { me };
        let [x, y, z] = s.place_of(e);
        let heading = s.heading(e).to_degrees().rem_euclid(360.0);
        let model = if v.valid() { self.name_of(s.model(v)) } else { "foot".into() };
        format!("{x:.2} {y:.2} {z:.2} {heading:.1} {:.2} {model}", s.speed(e))
    }

    fn name_of(&self, key: u64) -> String {
        if let Some(c) = CARS.iter().find(|c| model_key(c.model) == key) {
            return c.model.into();
        }
        self.names.iter().find(|n| n.0 == key).map_or_else(|| format!("{key:#018x}"), |n| n.1.clone())
    }

    // Vehicles

    fn ask_for_car(&mut self, s: &Script, me: Entity, model: String, sit: bool, line: Option<u64>) {
        let Some(token) = s.vehicle_token() else {
            return done(line, false, "Этот скрипт игры не умеет делать машины");
        };
        if self.late.len() >= 4 {
            return done(line, false, "Игра не отдала прошлые машины, больше не прошу");
        }
        let e = mover(s, me);
        let heading = s.heading(e);
        let mut ahead = match kind_of(&model) {
            Kind::Land => 6.0,
            Kind::Boat => 9.0,
            Kind::Air => 15.0,
        };
        if e != me {
            ahead += 4.0;
        }
        let mut at = s.beside(e, [0.0, ahead, 0.5]);
        if kind_of(&model) == Kind::Boat {
            match water_near(s, s.place_of(e)) {
                Some(water) => at = water,
                None => return done(line, false, "Рядом нет воды для лодки"),
            }
        }
        let key = model_key(&model);
        if self.names.iter().all(|n| n.0 != key) {
            self.names.push((key, model.clone()));
        }
        match s.make_vehicle(key, at, heading, token) {
            Some(task) => {
                self.job = Some(Job::Making { task, line, model, sit, until: self.ms + MAKING_MOST });
            }
            None => done(line, false, &format!("Игра не взялась делать {model}")),
        }
    }

    fn remove(&mut self, s: &Script, me: Entity, line: Option<u64>) {
        self.cars.retain(|&car| s.exists(car));
        let v = s.vehicle_of(me);
        let car = if v.valid() { self.cars.iter().find(|&&car| car == v) } else { self.cars.last() };
        let Some(&car) = car else {
            let why = if v.valid() { "Эта машина не из меню, её не трогаю" } else { "Нечего удалять" };
            return done(line, false, why);
        };
        if v == car {
            // The driver first: out through the roof.
            let [x, y, z] = s.place_of(car);
            s.put(me, [x, y, z + 2.0]);
            self.drive = None;
        }
        self.job = Some(Job::Removing { car, line, until: self.ms + 3_000 });
    }

    fn work(&mut self, s: &Script, me: Entity, job: Job) -> Option<Job> {
        match job {
            Job::Making { mut task, line, model, sit, until } => match s.look_at(&mut task) {
                Task::Running if self.ms < until => Some(Job::Making { task, line, model, sit, until }),
                Task::Running => {
                    self.late.push(task);
                    done(line, false, &format!("Игра не отдала {model} за {} секунд", MAKING_MOST / 1000));
                    None
                }
                Task::Done(None) => {
                    done(line, false, &format!("Игра отказала: {model}"));
                    None
                }
                Task::Done(Some(car)) => {
                    let now_in = s.vehicle_of(me);
                    self.cars.push(car);
                    self.clear_old_cars(s, now_in);
                    if !sit {
                        done(line, true, &format!("Стоит впереди: {model}"));
                        return None;
                    }
                    let old = self.cars.contains(&now_in).then_some(now_in);
                    Some(Job::Seating { car, line, model, old, next: 0, until: self.ms + 4_000 })
                }
            },
            Job::Seating { car, line, model, old, next, until } => {
                if s.vehicle_of(me) == car {
                    s.start_engine(car);
                    if let Some(old) = old {
                        self.delete(s, old);
                    }
                    self.start_driving(s, me);
                    done(line, true, &format!("Ты в машине: {model}"));
                    return None;
                }
                if self.ms >= until || !s.exists(car) {
                    done(line, false, &format!("Есть {model}, но сесть не вышло"));
                    return None;
                }
                let mut next = next;
                if self.ms >= next {
                    s.seat(me, car);
                    next = self.ms + 500;
                }
                Some(Job::Seating { car, line, model, old, next, until })
            }
            Job::Removing { car, line, until } => {
                if s.vehicle_of(me) != car {
                    self.delete(s, car);
                    done(line, true, "Удалил");
                    return None;
                }
                if self.ms >= until {
                    done(line, false, "Не вышло высадить из машины, она осталась");
                    return None;
                }
                Some(Job::Removing { car, line, until })
            }
        }
    }

    fn delete(&mut self, s: &Script, car: Entity) {
        self.cars.retain(|&c| c != car);
        self.hardened.retain(|&c| c != car);
        if s.exists(car) {
            s.delete(car);
        }
    }

    fn clear_old_cars(&mut self, s: &Script, now_in: Entity) {
        self.cars.retain(|&car| s.exists(car));
        while self.cars.len() > CARS_MOST {
            let Some(&old) = self.cars.iter().find(|&&car| car != now_in) else {
                return;
            };
            self.delete(s, old);
        }
    }

    // Trips

    #[expect(clippy::too_many_arguments)]
    fn set_out(
        &mut self,
        s: &Script,
        me: Entity,
        line: Option<u64>,
        name: &str,
        (x, y, z): (f32, f32, Option<f32>),
        heading: Option<f32>,
        road: f32,
    ) {
        let e = mover(s, me);
        self.landing = None;
        self.trip = Some(Trip {
            line,
            name: name.to_owned(),
            x,
            y,
            z,
            heading,
            road,
            from: (s.place_of(e), s.heading(e)),
            stage: Stage::Scene,
            since: self.ms,
            loaded: None,
            steady: None,
            ground: None,
            wet: false,
            back: false,
            lifts: 0,
            falls: 0,
            room: false,
            rise: 0.0,
            under: None,
            why: None,
        });
    }

    fn hold(&mut self, s: &Script, e: Entity) {
        s.freeze(e, true);
        if !self.frozen.contains(&e) {
            self.frozen.push(e);
        }
    }

    fn let_go(&mut self, s: &Script) {
        for e in self.frozen.drain(..).filter(|&e| s.exists(e)) {
            s.freeze(e, false);
        }
    }

    /// Down at `spot`, and held there from now on.
    fn set_down(&mut self, s: &Script, e: Entity, trip: &mut Trip, spot: Point, heading: Option<f32>) {
        put_down(s, e, spot);
        if let Some(heading) = heading {
            s.turn(e, heading);
        }
        self.hold(s, e);
        trip.stage = Stage::Held;
        trip.since = self.ms;
        (trip.loaded, trip.steady, trip.ground) = (None, None, None);
    }

    /// To the very place in the room, and held there from now on.
    fn enter_room(&mut self, s: &Script, e: Entity, trip: &mut Trip) {
        let (spot, heading) = (trip.place_in_room(), trip.heading);
        self.set_down(s, e, trip, spot, heading);
        trip.stage = Stage::Room;
        (trip.rise, trip.under) = (0.0, None);
    }

    fn go_back(&mut self, s: &Script, e: Entity, trip: &mut Trip) {
        trip.back = true;
        let (from, heading) = trip.from;
        self.set_down(s, e, trip, from, Some(heading));
    }

    /// A step of a trip; an answer at its end.
    fn travel(&mut self, s: &Script, me: Entity, trip: &mut Trip) -> Option<(bool, String)> {
        let e = mover(s, me);
        if s.dead(me) {
            self.let_go(s);
            return Some((false, "Персонаж погиб".into()));
        }
        let waited = self.ms - trip.since;
        let loaded_for = |trip: &Trip, ms: u64| trip.loaded.map_or(0, |since| ms - since);
        match trip.stage {
            Stage::Scene => {
                if s.in_a_scene() && waited < SCENE_MOST {
                    return None;
                }
                trip.from = (s.place_of(e), s.heading(e));
                self.before = Some(trip.from);
                if trip.room {
                    self.enter_room(s, e, trip);
                    return None;
                }
                trip.stage = Stage::Above;
                trip.since = self.ms;
                put_down(s, e, high_above(trip.x, trip.y, trip.z));
                self.hold(s, e);
            }
            Stage::Above => {
                let high = high_above(trip.x, trip.y, trip.z);
                s.ask_for_ground(high);
                put_down(s, e, high);
                self.hold(s, e);
                trip.loaded = if s.ground_loaded_round(e) { trip.loaded.or(Some(self.ms)) } else { None };
                let loaded = loaded_for(trip, self.ms);
                if loaded >= LOADED_FIRST
                    && let Some((spot, heading, wet)) = find_spot(s, trip, loaded)
                {
                    trip.wet = wet;
                    self.set_down(s, e, trip, spot, trip.heading.or(heading));
                } else if waited > ABOVE_MOST {
                    match (trip.z, s.water(trip.x, trip.y)) {
                        // Its own height, held like ground until the ground comes.
                        (Some(z), _) => self.set_down(s, e, trip, [trip.x, trip.y, z + 1.0], trip.heading),
                        (None, Some(water)) => {
                            trip.wet = true;
                            self.set_down(s, e, trip, [trip.x, trip.y, water + 1.0], trip.heading);
                        }
                        (None, None) => self.go_back(s, e, trip),
                    }
                }
            }
            Stage::Held => {
                let at = s.place_of(e);
                s.ask_for_ground(at);
                self.hold(s, e);
                trip.loaded = if s.ground_loaded_round(e) { trip.loaded.or(Some(self.ms)) } else { None };
                let loaded = loaded_for(trip, self.ms);
                if trip.back {
                    if loaded < 1_000 && waited < BACK_MOST {
                        return None;
                    }
                    self.let_go(s);
                    let why = trip.why.take();
                    return Some((false, why.unwrap_or_else(|| "Земля не загрузилась, вернул назад".into())));
                }
                let here = format!("{} ({:.1} {:.1} {:.1})", trip.name, at[0], at[1], at[2]);
                if trip.wet {
                    if loaded < 1_000 && waited < BACK_MOST {
                        return None;
                    }
                    self.let_go(s);
                    return Some((true, format!("На воде: {here}")));
                }
                let ground = if loaded >= LOADED_FIRST { ground_at(s, at) } else { None };
                match (ground, trip.ground) {
                    (Some(now), Some(was)) if (now - was).abs() < 0.2 => {
                        trip.steady.get_or_insert(self.ms);
                    }
                    _ => (trip.ground, trip.steady) = (ground, None),
                }
                let steady = trip.steady.is_some_and(|since| self.ms - since >= STEADY);
                if steady && let Some(ground) = trip.ground {
                    // A ped's own height is about a metre above its feet, a vehicle's near its wheels.
                    let least = ground + if e == me { 0.5 } else { -0.5 };
                    if (at[2] < least || at[2] > ground + 3.0) && trip.lifts < 3 {
                        trip.lifts += 1;
                        self.set_down(s, e, trip, [at[0], at[1], ground + 1.0], None);
                        return None;
                    }
                }
                // Loaded, and still no answer about the ground: the watch after it has to do.
                let no_answer = loaded >= 6_000 && ground.is_none();
                if steady || no_answer {
                    self.let_go(s);
                    let until = self.ms + WATCHED;
                    self.landing = Some(Landing { at, until, falls: trip.falls, from: trip.from, room: false });
                    return Some((true, format!("На месте: {here}")));
                }
                if waited > HELD_MOST {
                    self.go_back(s, e, trip);
                }
            }
            Stage::Room => {
                let spot = trip.place_in_room();
                s.ask_for_ground(spot);
                let at = s.place_of(e);
                let off = at[2] - spot[2];
                let there = apart(at, spot) < 0.1 && off.abs() < 0.05;
                if !there {
                    // The title puts a player some way above the point it is given (a metre on foot):
                    // seen here, and taken off.
                    trip.rise = if off.abs() < 3.0 { trip.rise + off } else { 0.0 };
                    s.put(e, [spot[0], spot[1], spot[2] - trip.rise]);
                }
                self.hold(s, e);
                let round = there && s.ground_loaded_round(e);
                trip.loaded = if round { trip.loaded.or(Some(self.ms)) } else { None };
                let loaded = loaded_for(trip, self.ms) >= LOADED_FIRST;
                let under = if loaded { s.ground([spot[0], spot[1], spot[2] + FLOOR_FROM]) } else { None };
                trip.under = under.or(trip.under);
                let floor = under.filter(|&ground| is_floor(spot[2], ground));
                match (floor, trip.ground) {
                    (Some(now), Some(was)) if (now - was).abs() < 0.2 => {
                        trip.steady.get_or_insert(self.ms);
                    }
                    _ => (trip.ground, trip.steady) = (floor, None),
                }
                if let Some(floor) = floor
                    && trip.steady.is_some_and(|since| self.ms - since >= STEADY)
                {
                    self.let_go(s);
                    let until = self.ms + WATCHED;
                    self.landing = Some(Landing { at, until, falls: trip.falls, from: trip.from, room: true });
                    let [x, y, z] = at;
                    return Some((true, format!("На месте: {} ({x:.1} {y:.1} {z:.2}), пол на {floor:.2}", trip.name)));
                }
                if waited > ROOM_MOST {
                    trip.why = Some(no_room(spot[2], at[2], loaded, trip.under));
                    self.go_back(s, e, trip);
                }
            }
        }
        None
    }

    /// The ground at a landing can still give way: then up again, and held; back to where the trip
    /// began the third time.
    fn watch_landing(&mut self, s: &Script, me: Entity) {
        let Some(landing) = &self.landing else {
            return;
        };
        let e = mover(s, me);
        let at = s.place_of(e);
        if self.ms > landing.until || apart(at, landing.at) > 3.0 || self.trip.is_some() {
            self.landing = None;
            return;
        }
        if at[2] >= landing.at[2] - FALLEN {
            return;
        }
        let Landing { at: spot, falls, from, room, .. } = *landing;
        tracing::info!(?at, ?spot, falls, "dev menu: the landing gave way, up again");
        self.set_out(s, me, None, "поймал и поставил обратно", (spot[0], spot[1], Some(spot[2])), None, 0.0);
        if let Some(mut trip) = self.trip.take() {
            (trip.from, trip.falls, trip.room) = (from, falls + 1, room);
            if trip.falls > 2 {
                self.go_back(s, e, &mut trip);
            } else if room {
                self.enter_room(s, e, &mut trip);
            } else {
                self.set_down(s, e, &mut trip, spot, None);
            }
            self.trip = Some(trip);
        }
    }

    // Driving

    /// Gives the drive's task, or gives it anew: a trip and a change of vehicle end it.
    fn start_driving(&mut self, s: &Script, me: Entity) {
        let Some(drive) = &mut self.drive else {
            return;
        };
        let v = s.vehicle_of(me);
        if !v.valid() {
            return;
        }
        drive.still = None;
        match drive.to {
            Some(to) => s.drive_to(me, v, to, drive.speed),
            None => s.wander(me, v, drive.speed),
        }
    }

    fn watch_driving(&mut self, s: &Script, me: Entity) {
        let Some(drive) = &mut self.drive else {
            return;
        };
        let v = s.vehicle_of(me);
        if !v.valid() {
            // Making another one takes a while with the player on foot.
            if self.job.is_none() {
                self.drive = None;
            }
            return;
        }
        if drive.to.is_some_and(|to| apart(s.place_of(v), to) < 15.0) {
            self.drive = None;
            s.stop_tasks(me);
            say("Приехали");
            return;
        }
        if s.speed(v) >= 0.7 {
            drive.still = None;
            return;
        }
        // At a light it stands as the traffic does; so long it has lost its task.
        if self.ms - *drive.still.get_or_insert(self.ms) >= 15_000 {
            tracing::info!(at = ?s.place_of(v), "dev menu: the driver stands still, its task is given anew");
            self.start_driving(s, me);
        }
    }
}

/// Where a trip ends: a road near it, or the ground there, or the water over it.
fn find_spot(s: &Script, trip: &Trip, loaded: u64) -> Option<(Point, Option<f32>, bool)> {
    let (x, y) = (trip.x, trip.y);
    if trip.road > 0.0 {
        let near = [x, y, trip.z.unwrap_or(5.0)];
        for any in [false, true] {
            if let Some((node, heading)) = s.road(near, any)
                && apart(node, near) <= trip.road
            {
                // What is loaded lies round (x, y); a road farther off tells its own height, and the
                // ground is asked once the player is held there.
                let loaded_there = apart(node, near) < 100.0;
                let ground = loaded_there.then(|| ground_at(s, node)).flatten().unwrap_or(node[2]);
                return Some(([node[0], node[1], ground + 1.0], Some(heading), false));
            }
        }
        // The roads load after the ground does.
        if loaded < 4_000 {
            return None;
        }
    }
    let ground = match trip.z {
        Some(z) => s.ground([x, y, z + 3.0]).or_else(|| ground_at(s, [x, y, z])),
        None => s.ground([x, y, 1000.0]),
    };
    let Some(ground) = ground else {
        return trip.z.filter(|_| loaded > 4_000).map(|z| ([x, y, z], None, false));
    };
    match s.water(x, y) {
        Some(water) if water > ground + 0.5 => Some(([x, y, water + 1.0], None, true)),
        _ => Some(([x, y, ground + 1.0], None, false)),
    }
}

/// Water for a boat round a place, the nearest first.
fn water_near(s: &Script, round: Point) -> Option<Point> {
    for far in [8.0f32, 15.0, 30.0, 50.0, 80.0, 120.0] {
        for n in 0..16 {
            let (sin, cos) = (n as f32 * std::f32::consts::TAU / 16.0).sin_cos();
            let (x, y) = (round[0] + far * cos, round[1] + far * sin);
            if let Some(water) = s.water(x, y)
                && (water - round[2]).abs() < 30.0
                && s.ground([x, y, water + 0.2]).is_none_or(|ground| ground < water - 1.5)
                && s.ground([x, y, 1000.0]).is_none_or(|ground| ground < water)
            {
                return Some([x, y, water + 0.5]);
            }
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_trip_waits_above_what_is_there() {
        assert_eq!(high_above(1.0, 2.0, None), [1.0, 2.0, 150.0]);
        assert_eq!(high_above(1.0, 2.0, Some(188.0)), [1.0, 2.0, 238.0]);
    }

    #[test]
    fn a_rooms_floor_is_under_the_feet_and_no_other_storey() {
        // A standing player's middle is a metre over the floor.
        assert!(is_floor(13.64, 12.64));
        assert!(is_floor(2.85, 1.85));
        // The storey above, the roof, the cellar; and a floor the player would stand in.
        for (z, ground) in [(13.64, 16.33), (2.85, 7.4), (13.64, 9.0), (2.85, 2.7)] {
            assert!(!is_floor(z, ground), "{z} {ground}");
        }
    }

    #[test]
    fn a_room_that_did_not_come_says_why() {
        let has = |text: String, part: &str| assert!(text.contains(part), "{text}");
        has(no_room(2.85, 3.85, true, None), "игра не держит высоту 2.85, ставит на 3.85");
        has(no_room(2.85, 2.85, false, Some(1.0)), "не загрузилась");
        has(no_room(2.85, 2.85, true, None), "под высотой 2.85 пола нет.");
        has(no_room(2.85, 2.85, true, Some(-1.0)), "ближайший на -1.00, для него нужна высота 0.00");
        has(no_room(2.85, 2.85, true, Some(1.85)), "пол на 1.85 не успокоился");
    }

    #[test]
    fn a_model_is_named_by_its_key() {
        let mut world = STATE.lock().unwrap();
        assert_eq!(world.name_of(model_key("banshee")), "banshee");
        assert_eq!(world.name_of(0x12), "0x0000000000000012");
        world.names.push((model_key("mesa"), "mesa".into()));
        assert_eq!(world.name_of(model_key("mesa")), "mesa");
        world.names.clear();
    }
}
