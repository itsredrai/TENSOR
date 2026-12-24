//! Keeps Windows from turning the screen off and putting the PC to sleep: it goes by the keyboard and the mouse, which
//! nobody touches while a controller is played or while shaders are prepared.

unsafe extern "system" {
    fn SetThreadExecutionState(flags: u32) -> u32;
}

const CONTINUOUS: u32 = 0x8000_0000;
const SYSTEM: u32 = 1;
const DISPLAY: u32 = 2;

/// Holds the PC awake until it is dropped, by the thread that made it.
pub struct Awake(());

impl Awake {
    /// `screen`: the screen stays on too.
    pub fn new(screen: bool) -> Awake {
        // SAFETY: a plain call with documented flags.
        unsafe { SetThreadExecutionState(CONTINUOUS | SYSTEM | if screen { DISPLAY } else { 0 }) };
        Awake(())
    }
}

impl Drop for Awake {
    fn drop(&mut self) {
        // SAFETY: a plain call that takes this thread's request back.
        unsafe { SetThreadExecutionState(CONTINUOUS) };
    }
}
