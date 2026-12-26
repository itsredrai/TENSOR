//! Makes what TENSOR's frame generator needs of the card on a thread of its own. Made inside a frame of the title's its
//! textures stopped the picture for 77 to 143 ms on a full GTX 1650, where the same call takes 0.5 to 3 ms otherwise.
//!
//! Somebody asks ([`ask`]) and goes on without; the thread makes one thing after the other, and whoever comes by later takes
//! what is ready ([`Order::take`]). What nobody wants any more by then is let go of by the thread as well, and so is what the
//! card is through with ([`let_go`]). While it makes something the thread holds no lock of ours: it may be asked under any
//! other. It is never joined: it has nothing that the end of the program would miss.

use std::any::Any;
use std::sync::{Mutex, mpsc};
use std::time::{Duration, Instant};

use super::held;

/// How long after one that was not made another is tried: the card may have room again.
const AGAIN: Duration = Duration::from_secs(10);

type Job = Box<dyn FnOnce() + Send>;

static JOBS: Mutex<Option<mpsc::Sender<Job>>> = Mutex::new(None);

/// Has the thread do `job` behind what it has already. False: there is no thread, and nothing is done.
pub(super) fn run(job: Job) -> bool {
    let mut jobs = held(&JOBS);
    if jobs.is_none() {
        let (send, given) = mpsc::channel::<Job>();
        let work = move || given.into_iter().for_each(|job| job());
        if std::thread::Builder::new().name("larp-light-maker".into()).spawn(work).is_err() {
            return false;
        }
        *jobs = Some(send);
    }
    let sent = jobs.as_ref().is_some_and(|jobs| jobs.send(job).is_ok());
    if !sent {
        // (It ended by a panic: the next job starts another.)
        *jobs = None;
    }
    sent
}

/// Lets go of `things`, which the card is through with: the memory of a set of textures takes its time to be given back too.
pub(crate) fn let_go(things: Vec<Box<dyn Any + Send>>) {
    if !things.is_empty() {
        run(Box::new(move || drop(things)));
    }
}

/// What is asked of the thread of one kind of thing, by the key it is made for, and what lies ready of it. One at a time:
/// asking for another key gives the one before up.
pub(crate) struct Order<K, T> {
    making: Option<K>,
    ready: Option<(K, T)>,
    /// One that was not made, and when.
    refused: Option<(K, Instant)>,
}

impl<K: Copy + PartialEq, T> Order<K, T> {
    pub(crate) const fn new() -> Order<K, T> {
        Order { making: None, ready: None, refused: None }
    }

    /// Whether one for `key` has to be made now: none is ready or on its way, and none was refused just before.
    fn ask(&mut self, key: K, now: Instant) -> bool {
        let ready = self.ready.as_ref().is_some_and(|ready| ready.0 == key);
        let refused = self.refused.is_some_and(|(of, at)| of == key && now < at + AGAIN);
        if ready || refused || self.making == Some(key) {
            return false;
        }
        self.making = Some(key);
        true
    }

    /// The thread comes to the one for `key`: whether it is still wanted, and one for another key that lay ready, which is
    /// let go of first.
    fn begin(&mut self, key: K) -> (bool, Option<(K, T)>) {
        if self.making == Some(key) { (true, self.ready.take()) } else { (false, None) }
    }

    /// The one for `key` is `made`, or was not. What comes back nobody wants any more.
    fn made(&mut self, key: K, made: Option<T>, now: Instant) -> Option<T> {
        if self.making != Some(key) {
            return made;
        }
        self.making = None;
        match made {
            Some(made) => self.ready = Some((key, made)),
            None => self.refused = Some((key, now)),
        }
        None
    }

    /// The one for `key`, if it is ready.
    pub(crate) fn take(&mut self, key: K) -> Option<T> {
        let (_, made) = self.ready.take_if(|ready| ready.0 == key)?;
        self.making = None;
        Some(made)
    }

    /// Nothing for any key but this one is wanted from here on: what lay ready for another.
    pub(crate) fn only(&mut self, key: K) -> Option<T> {
        if self.making.is_some_and(|making| making != key) {
            self.making = None;
        }
        self.ready.take_if(|ready| ready.0 != key).map(|ready| ready.1)
    }

    /// Nothing is wanted any more: what lay ready.
    pub(crate) fn forget(&mut self) -> Option<T> {
        (self.making, self.refused) = (None, None);
        self.ready.take().map(|ready| ready.1)
    }
}

/// Has one for `key` made by `make`, unless it is ready, on its way or was refused just before. One that is not made is said
/// once for each kind, by its name `what`.
pub(crate) fn ask<K, T>(
    order: &'static Mutex<Order<K, T>>,
    key: K,
    what: &'static str,
    make: impl FnOnce() -> Result<T, String> + Send + 'static,
) where
    K: Copy + PartialEq + Send + 'static,
    T: Send + 'static,
{
    if !held(order).ask(key, Instant::now()) {
        return;
    }
    let job = move || {
        let (wanted, other) = held(order).begin(key);
        drop(other);
        if !wanted {
            return;
        }
        let made = make();
        if let Err(why) = &made {
            say_once(what, why);
        }
        let unwanted = held(order).made(key, made.ok(), Instant::now());
        drop(unwanted);
    };
    if !run(Box::new(job)) {
        say_once(what, "no thread to make them on");
        let _ = held(order).made(key, None, Instant::now());
    }
}

fn say_once(what: &'static str, why: &str) {
    static SAID: Mutex<Vec<&'static str>> = Mutex::new(Vec::new());
    let mut said = held(&SAID);
    if !said.contains(&what) {
        said.push(what);
        tracing::warn!(
            "TENSOR frame generation: {what} were not made ({why}); tried again every {} s, the title's frames are shown \
             meanwhile (said once)",
            AGAIN.as_secs()
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_is_made_at_a_time_and_taken_once() {
        let now = Instant::now();
        let mut order = Order::<u32, &str>::new();
        assert!(order.ask(1, now));
        assert!(!order.ask(1, now), "it is on its way");
        assert_eq!(order.take(1), None);
        assert_eq!(order.begin(1), (true, None));
        assert_eq!(order.made(1, Some("one"), now), None);
        assert!(!order.ask(1, now), "it is ready");
        assert_eq!((order.take(2), order.take(1), order.take(1)), (None, Some("one"), None));
        assert!(order.ask(1, now), "the next one");
    }

    #[test]
    fn what_was_asked_for_before_the_last_change_is_thrown_away() {
        let now = Instant::now();
        let mut order = Order::<u32, &str>::new();
        assert!(order.ask(1, now) && order.begin(1).0);
        // The size changes while the thread is at it.
        assert!(order.ask(2, now));
        assert_eq!(order.made(1, Some("one"), now), Some("one"));
        assert_eq!(order.begin(2), (true, None));
        assert_eq!(order.made(2, Some("two"), now), None);
        // And again, with one ready that nobody took: it is let go of before the next is made.
        assert!(order.ask(3, now));
        assert_eq!(order.begin(3), (true, Some((2, "two"))));
        // Or back to one that is still in use.
        assert_eq!(order.only(1), None);
        assert_eq!(order.made(3, Some("three"), now), Some("three"));
        assert!(order.ask(4, now) && order.begin(4).0);
        assert_eq!(order.made(4, Some("four"), now), None);
        assert_eq!((order.only(4), order.only(1), order.take(4)), (None, Some("four"), None));
    }

    #[test]
    fn it_goes_off_and_on_while_the_thread_is_at_it() {
        let now = Instant::now();
        let mut order = Order::<u32, &str>::new();
        assert!(order.ask(1, now) && order.begin(1).0);
        assert_eq!(order.forget(), None);
        // On again before the first is made: it is taken for the one asked for now, whose turn then finds nothing to do.
        assert!(order.ask(1, now));
        assert_eq!(order.made(1, Some("first"), now), None);
        assert_eq!(order.begin(1), (false, None));
        assert_eq!(order.forget(), Some("first"));
        assert!(order.ask(1, now) && order.begin(1).0);
        assert_eq!(order.forget(), None);
        assert_eq!(order.made(1, Some("second"), now), Some("second"));
    }

    #[test]
    fn one_that_was_refused_is_tried_again_later() {
        let now = Instant::now();
        let mut order = Order::<u32, &str>::new();
        assert!(order.ask(1, now) && order.begin(1).0);
        assert_eq!(order.made(1, None, now), None);
        assert!(!order.ask(1, now) && !order.ask(1, now + AGAIN / 2));
        // Another size may well fit.
        assert!(order.ask(2, now));
        assert!(order.ask(1, now + AGAIN));
    }

    /// The thread itself: what is asked for comes, and an order given up leaves nothing.
    #[test]
    fn the_thread_makes_what_is_asked_for() {
        static ORDER: Mutex<Order<u32, u32>> = Mutex::new(Order::new());
        ask(&ORDER, 7, "the test's numbers", || Ok(49));
        let until = Instant::now() + Duration::from_secs(10);
        let made = loop {
            if let Some(made) = held(&ORDER).take(7) {
                break made;
            }
            assert!(Instant::now() < until, "nothing was made");
            std::thread::sleep(Duration::from_millis(1));
        };
        assert_eq!(made, 49);
    }
}
