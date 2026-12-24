//! TENSOR: the steps the loading of shaders is said in, by the gauge at the foot of the picture
//! (`super::make::progress`): the list of earlier runs is gone through, what the cache has is taken from it, what it
//! has not is compiled. The workers do the last two side by side in one queue, and which of them a pipeline needs is
//! known only at its turn: the step said is the one their time goes to. Every number shown is a count of the queue's.

use std::collections::VecDeque;

use super::make::SHOWN_FROM;
use crate::overlay::Notice;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord)]
enum Step {
    /// The stored shaders of each pipeline of the list are looked up, and it is queued.
    #[default]
    Check,
    /// Pipelines are created from their blobs, or passed over with a blob on disk.
    Cache,
    /// The driver compiles those without one.
    Compile,
    Ready,
}

/// What the counters say at one look, four times a second.
#[derive(Clone, Copy, Debug, Default)]
pub(super) struct Look {
    /// How many pipelines of the list are gone through, and how many it has: until all are queued.
    pub list: Option<[u64; 2]>,
    /// Pipelines of the batch that left the queue, and those still in it.
    pub made: u64,
    pub waiting: u64,
    /// Pipelines the driver compiled since the start.
    pub compiled: u64,
}

/// The share of the ring the list has: the first of its arcs.
const LIST: f32 = 0.1;
/// As full as the ring gets before the end.
const MOST: f32 = 0.99;
/// The workers' time goes to compiling when over the last looks, so many at most, there was a compile to every so many
/// pipelines or fewer: a driver takes as long over one as a worker over some twenty from the cache.
const LATELY: usize = 12;
const PER_COMPILE: u64 = 20;
/// The end is said when so many looks in a row found the queue empty.
const EMPTY: u32 = 2;

/// Where one load stands. Neither the step nor the ring goes back.
#[derive(Debug, Default)]
pub(super) struct Steps {
    step: Step,
    /// How far all of it is, 0 to 1.
    part: f32,
    /// Pipelines of the batch made before this load.
    before: u64,
    /// The numbers said: done, of how many.
    count: [u64; 2],
    /// Those made and those compiled, at each of the last looks.
    lately: VecDeque<[u64; 2]>,
    /// The last looks in a row that found the queue empty.
    empty: u32,
}

impl Steps {
    pub fn look(&mut self, now: Look) {
        // The queue was empty and fills again: a few more belong to this load, many are one of their own.
        if self.empty > 0 && now.waiting >= SHOWN_FROM.max(now.made.saturating_sub(self.before) / 10) {
            *self = Self { before: now.made, ..Self::default() };
        } else if self.step == Step::Ready {
            return;
        }
        let since = |then: Option<&[u64; 2]>| {
            let [made, compiled] = then.copied().unwrap_or([now.made, now.compiled]);
            [now.made.saturating_sub(made), now.compiled.saturating_sub(compiled)]
        };
        let [done, _] = since(self.lately.back());
        let [made, compiled] = since(self.lately.front());
        self.lately.push_back([now.made, now.compiled]);
        if self.lately.len() > LATELY {
            self.lately.pop_front();
        }
        let (step, part) = if let Some([gone, all]) = now.list {
            self.count = [gone, all];
            (Step::Check, LIST * share(gone, all))
        } else {
            let all = now.made.saturating_sub(self.before);
            self.count = [all, all + now.waiting];
            self.empty = if now.waiting == 0 { self.empty + 1 } else { 0 };
            // As much of what is left on the ring as was done of what was left in the queue: with nothing added to it
            // that is the share made, and what the title adds meanwhile slows the ring down.
            let from = if self.step == Step::Check && self.part > 0.0 { LIST } else { self.part };
            let part = (from + (1.0 - from) * share(done, done + now.waiting)).min(MOST);
            match self.count {
                // No list yet, and nothing the title created.
                [_, 0] => (Step::Check, 0.0),
                _ if self.empty >= EMPTY => (Step::Ready, 1.0),
                _ if compiled > 0 && compiled * PER_COMPILE >= made => (Step::Compile, part),
                _ => (Step::Cache, part),
            }
        };
        self.step = self.step.max(step);
        self.part = self.part.max(part);
    }

    /// The gauge. `workers`: how many of them there is memory for, when that holds the others up.
    pub fn notice(&self, workers: Option<usize>, russian: bool) -> Notice {
        let workers = workers.filter(|_| matches!(self.step, Step::Cache | Step::Compile));
        let detail = match (self.step, workers, self.count) {
            (Step::Ready, ..) | (_, None, [_, 0]) => None,
            (_, Some(workers), _) => Some(short_of_memory(workers, russian)),
            (_, None, [done, of]) => Some(count(done, of, russian)),
        };
        Notice::Progress { part: self.part, headline: name(self.step, russian).into(), detail, held: workers.is_some() }
    }
}

fn share(done: u64, of: u64) -> f32 {
    if of == 0 { 0.0 } else { (done as f64 / of as f64).min(1.0) as f32 }
}

fn name(step: Step, russian: bool) -> &'static str {
    let [ru, en] = match step {
        Step::Check => ["Проверяем кеш шейдеров", "Checking the shader cache"],
        Step::Cache => ["Загружаем шейдеры из кеша", "Loading shaders from the cache"],
        Step::Compile => ["Собираем недостающие шейдеры", "Compiling missing shaders"],
        Step::Ready => ["Шейдеры готовы", "Shaders are ready"],
    };
    if russian { ru } else { en }
}

/// "7 880 из 112 143", or "7,880 of 112,143".
fn count(done: u64, of: u64, russian: bool) -> String {
    let [done, of] = [done, of].map(larp_overlay::count);
    if russian { format!("{done} из {of}").replace(',', "\u{a0}") } else { format!("{done} of {of}") }
}

fn short_of_memory(workers: usize, russian: bool) -> String {
    if !russian {
        return format!("Low memory, compiling on {workers} thread{}", if workers == 1 { "" } else { "s" });
    }
    let threads = match (workers % 10, workers % 100) {
        (_, 11..=14) => "потоков",
        (1, _) => "поток",
        (2..=4, _) => "потока",
        _ => "потоков",
    };
    format!("Мало памяти, собираем в {workers} {threads}")
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What is said look by look, checked on the way: nothing goes back, and only the end closes the ring.
    fn said(steps: &mut Steps, looks: impl IntoIterator<Item = Look>) -> Vec<Step> {
        let mut said = Vec::new();
        for look in looks {
            let (step, part) = (steps.step, steps.part);
            steps.look(look);
            assert!(steps.step >= step && steps.part >= part, "{step:?} {part}, then {steps:?}");
            assert_eq!(steps.part >= 1.0, steps.step == Step::Ready);
            if said.last() != Some(&steps.step) {
                said.push(steps.step);
            }
        }
        said
    }

    const LISTED: u64 = 97_901;
    const ALL: u64 = 111_668;

    /// The list queued in seven seconds, the workers at its first pipelines already.
    fn listing(compiled: impl Fn(u64) -> u64) -> Vec<Look> {
        let at = |i: u64| Look { list: Some([LISTED * i / 28, LISTED]), made: i * 40, waiting: ALL * i / 28 - i * 40, compiled: compiled(i * 40) };
        [Look { list: Some([0, 0]), ..Look::default() }].into_iter().chain((0..28).map(at)).collect()
    }

    /// The queue worked off from there, `pace` pipelines a look.
    fn working(from: u64, pace: u64, compiled: impl Fn(u64) -> u64) -> Vec<Look> {
        let looks = (ALL - from).div_ceil(pace);
        (1..=looks).map(|i| (from + i * pace).min(ALL)).map(|made| Look { list: None, made, waiting: ALL - made, compiled: compiled(made) }).collect()
    }

    fn detail(steps: &Steps) -> Option<String> {
        let Notice::Progress { detail, .. } = steps.notice(None, true) else { unreachable!() };
        detail
    }

    fn near(steps: &Steps, part: f64) -> bool {
        (f64::from(steps.part) - part).abs() < 0.001
    }

    #[test]
    fn with_all_in_the_cache_nothing_is_said_to_be_compiled() {
        let mut steps = Steps::default();
        // One in ten thousand is new.
        let few = |made| made / 10_000;
        assert_eq!(said(&mut steps, listing(few)), [Step::Check]);
        assert_eq!(detail(&steps).as_deref(), Some("94\u{a0}404 из 97\u{a0}901"));
        let looks = working(1_120, 180, few);
        let (half, rest) = looks.split_at(looks.len() / 2);
        assert_eq!(said(&mut steps, half.iter().copied()), [Step::Cache]);
        // With nothing added to the queue the ring is the share made, after what the list has of it.
        assert!(near(&steps, 0.55), "{steps:?}");
        assert_eq!(said(&mut steps, rest.iter().copied()), [Step::Cache]);
        assert_eq!((steps.part, detail(&steps).as_deref()), (MOST, Some("111\u{a0}668 из 111\u{a0}668")));
        let done = Look { made: ALL, compiled: few(ALL), ..Look::default() };
        assert_eq!(said(&mut steps, [done; 10]), [Step::Ready]);
        assert_eq!((steps.part, detail(&steps)), (1.0, None));
    }

    #[test]
    fn with_an_empty_cache_compiling_is_said_soon_and_to_the_end() {
        let mut steps = Steps::default();
        assert_eq!(said(&mut steps, listing(|made| made)), [Step::Check]);
        let looks = working(1_120, 9, |made| made);
        assert_eq!(said(&mut steps, looks), [Step::Compile]);
        // What is taken from the cache after it does not change the words.
        let mut steps = Steps::default();
        said(&mut steps, listing(|_| 0));
        let looks = working(1_120, 60, |made| made.min(20_000).saturating_sub(2_000) / 10);
        assert_eq!(said(&mut steps, looks), [Step::Cache, Step::Compile]);
    }

    #[test]
    fn more_in_the_queue_does_not_turn_the_ring_back() {
        let mut steps = Steps::default();
        said(&mut steps, listing(|_| 0));
        said(&mut steps, working(1_120, 1_000, |_| 0).into_iter().take(60));
        let part = f64::from(steps.part);
        let grown = |i: u64| Look { list: None, made: 61_120 + i * 500, waiting: 74_048 - i * 500, compiled: 0 };
        // It goes on from where it was, and has as much left as the queue.
        assert_eq!(said(&mut steps, (0..75).map(grown)), [Step::Cache]);
        assert!(near(&steps, part + (1.0 - part) * 0.5), "{part}, then {steps:?}");
        assert_eq!(detail(&steps).as_deref(), Some("98\u{a0}120 из 135\u{a0}168"));
        // A load that is a few at first is not at its end with them.
        let mut steps = Steps::default();
        said(&mut steps, [Look { made: 90, waiting: 10, ..Look::default() }, Look { made: 100, waiting: 20_000, ..Look::default() }]);
        assert!(near(&steps, 0.0), "{steps:?}");
    }

    #[test]
    fn after_the_end_a_few_more_are_not_told_and_many_begin_anew() {
        let done = Look { made: 500, ..Look::default() };
        for empty in [1, 2, 5] {
            let ended = || {
                let mut steps = Steps::default();
                said(&mut steps, [Look { made: 100, waiting: 400, ..Look::default() }]);
                said(&mut steps, std::iter::repeat_n(done, empty));
                assert_eq!(steps.step, if empty < 2 { Step::Cache } else { Step::Ready });
                steps
            };
            let mut steps = ended();
            said(&mut steps, [Look { waiting: 49, ..done }, done, done]);
            assert_eq!((steps.step, steps.part), (Step::Ready, 1.0));
            let mut steps = ended();
            steps.look(Look { waiting: 23_500, ..done });
            assert_eq!((steps.step, steps.part, detail(&steps).as_deref()), (Step::Cache, 0.0, Some("0 из 23\u{a0}500")));
            steps.look(Look { made: 12_250, waiting: 11_750, ..done });
            assert!(near(&steps, 0.5));
            assert_eq!(detail(&steps).as_deref(), Some("11\u{a0}750 из 23\u{a0}500"));
        }
    }

    #[test]
    fn what_the_title_adds_in_play_is_said_to_be_compiled_as_soon_as_it_is() {
        let mut steps = Steps::default();
        let looks = [(0, 40, 7), (2, 38, 9), (30, 10, 9)].map(|(made, waiting, compiled)| Look { list: None, made, waiting, compiled });
        assert_eq!(said(&mut steps, looks), [Step::Cache, Step::Compile]);
        let mut steps = Steps::default();
        let looks = [(0, 400, 7), (200, 200, 9), (390, 10, 9)].map(|(made, waiting, compiled)| Look { list: None, made, waiting, compiled });
        assert_eq!(said(&mut steps, looks), [Step::Cache]);
    }

    #[test]
    fn a_start_with_nothing_to_load_does_not_end_in_ready() {
        let mut steps = Steps::default();
        assert_eq!(said(&mut steps, [Look::default(); 12]), [Step::Check]);
        assert_eq!((steps.part, detail(&steps)), (0.0, None));
    }

    #[test]
    fn all_the_words_have_room() {
        for russian in [true, false] {
            let most = count(9_999_999, 9_999_999, russian);
            for step in [Step::Check, Step::Cache, Step::Compile, Step::Ready] {
                assert!(larp_overlay::notice::progress_fits(name(step, russian), &most), "{}", name(step, russian));
            }
            for workers in 1..=32 {
                let line = short_of_memory(workers, russian);
                assert!(larp_overlay::notice::progress_fits("", &line), "{line}");
            }
        }
    }

    #[test]
    fn few_workers_are_said_while_there_is_work_and_declined() {
        let line = |workers| short_of_memory(workers, true).rsplit_once("собираем в ").unwrap().1.to_owned();
        assert_eq!([1, 2, 4, 5, 11, 12, 21, 22, 25].map(line), [
            "1 поток", "2 потока", "4 потока", "5 потоков", "11 потоков", "12 потоков", "21 поток", "22 потока", "25 потоков",
        ]);
        assert_eq!([1, 2].map(|n| short_of_memory(n, false)), ["Low memory, compiling on 1 thread", "Low memory, compiling on 2 threads"]);
        let mut steps = Steps::default();
        let held = |steps: &Steps| matches!(steps.notice(Some(2), true), Notice::Progress { held: true, .. });
        steps.look(Look { list: Some([1, 2]), ..Look::default() });
        assert!(!held(&steps));
        steps.look(Look { made: 1, waiting: 50, ..Look::default() });
        assert!(held(&steps));
        said(&mut steps, [Look { made: 51, ..Look::default() }; 3]);
        assert!(!held(&steps) && steps.step == Step::Ready);
    }
}
