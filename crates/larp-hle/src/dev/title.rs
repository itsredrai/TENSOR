//! The title's natives, called from inside one of its own script threads.
//!
//! A native is a function that takes a [`Context`]: its arguments and its results are cells of 8
//! bytes (a number, a truth value or a pointer takes one; an entity and a vector take two). Natives
//! want a script thread of the title around them, so we run inside one: `PLAYER_PED_ID`, which
//! nearly every script calls each frame, is hooked at its entry, and once a frame, in one elected
//! script thread, the hook runs our tick. Always the same thread: what a script sets on a ped or a
//! vehicle (invincible, frozen) is kept by the script's id and is taken back under that id only.
//!
//! What a native does here is known for build 1.0.2.1 alone. Every handler carries its own 64-bit
//! id in its code ([`own_id`]); all are compared before the hook goes in, and one that does not
//! answer leaves the whole menu off.
//!
//! A vehicle is made by a task that the title's collector may move or free, so the task is held by
//! the title's own strong handle until its status says it is done ([`Pinned`]). Letting go earlier
//! spoils the scripts' heap.

use std::marker::PhantomData;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use larp_loader::callhook::{self, Regs};

/// The image's size and its code section (`.text`), build 1.0.2.1.
const IMAGE_SIZE: u64 = 0x0b06_d000;
const CODE: std::ops::Range<usize> = 0x1000..0x05f4_0966;

const PLAYER_PED_ID_PROLOGUE: [u8; 7] = [0x56, 0x57, 0x53, 0x48, 0x83, 0xec, 0x30];

/// The strong handle's helpers, `void(holder, object)` and `void(holder)`: the holder is four cells
/// of ours, the handle's id in the first.
const PIN: usize = 0x0381_a110;
const PIN_PROLOGUE: [u8; 16] =
    [0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x53, 0x48, 0x83, 0xec, 0x38, 0x48, 0x89, 0xd7];
const UNPIN: usize = 0x0205_d410;
const UNPIN_PROLOGUE: [u8; 19] = [
    0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x53, 0x48, 0x83, 0xec, 0x28, 0x83, 0x39, 0x00, 0x48, 0x89, 0xce,
];

/// In the title's static TLS block: the scripts' heap and the script that runs.
const TLS_HEAP: u64 = 0x1470;
const TLS_SCRIPT: u64 = 0x1478;
/// The heap's strong slots and how far apart they lie; a slot is `object | 1 << 56`.
const HEAP_SLOTS: u64 = 0x1610;
const HEAP_SLOT_STRIDE: u64 = 0x161c;
/// A program's table of type ranges: `{module, _, first token, token past the last}` each.
const PROGRAM_RANGES: u64 = 0x144;
const PROGRAM_RANGE_TABLE: u64 = 0x148;
const RANGE_SIZE: u64 = 24;
/// A module's type records, their size, and in a record the type's hash.
const MODULE_RECORDS: u64 = 0x30;
const RECORD_SIZE: u64 = 0x88;
const RECORD_HASH: usize = 0x10;
/// The task type whose result is a vehicle: the hash is the same in every program, the token is not.
const VEHICLE_TASK: u64 = 0xb160_382e_3f59_ff92;
/// The status of a finished task.
const DONE: u64 = 5;

#[repr(C)]
struct Context {
    args: *mut u64,
    ret: *mut u64,
    argc: i32,
    retc: i32,
}

/// Cells the title may read and write 16 bytes at a time with aligned moves.
#[repr(C, align(16))]
struct Cells<const N: usize>([u64; N]);

#[derive(Debug)]
pub struct Native {
    name: &'static str,
    rva: usize,
    id: u64,
    cells: usize,
}

macro_rules! natives {
    ($($name:ident $rva:literal $id:literal $cells:literal)*) => {
        $(const $name: Native = Native { name: stringify!($name), rva: $rva, id: $id, cells: $cells };)*
        const NATIVES: &[&Native] = &[$(&$name),*];
    };
}

/// The image's writable data (`.data` of build 1.0.2.1).
const DATA: std::ops::Range<usize> = 0x67e_2000..0xabc_e398;

// Name, place, id, cells of arguments.
natives! {
    PLAYER_PED_ID 0x0450_4480 0x6471_f11f_f69d_8a77 0
    GET_FRAME_COUNT 0x03e8_5700 0x030e_ff3e_8820_56a7 0
    GET_ID_OF_THIS_THREAD 0x0446_8ff0 0x9410_969f_aaad_a3cb 0
    VI_CREATE_VEHICLE_ASYNC 0x04a8_0260 0xe964_9529_58de_f7b3 14
    GET_ENTITY_COORDS 0x03c0_9d00 0x6c66_0bb2_5792_a0f9 3
    SET_ENTITY_COORDS 0x03c1_3760 0xf9f5_fd94_f97b_c258 9
    GET_ENTITY_HEADING 0x03c0_9ed0 0x91d0_aaf8_3dcf_226a 2
    SET_ENTITY_HEADING 0x03c1_3b80 0xba3b_9ae4_30d4_63f9 3
    GET_ENTITY_SPEED 0x03c0_a900 0x5acc_207e_0494_5aef 2
    FREEZE_ENTITY_POSITION 0x03c0_8a00 0x294e_68ab_8261_0485 3
    DOES_ENTITY_EXIST 0x03c0_7510 0xd1f0_e988_2bd4_2914 2
    IS_ENTITY_DEAD 0x03c0_ddb0 0x18af_b445_82a4_e077 2
    GET_ENTITY_MODEL 0x03c0_a460 0x6def_2c9a_2589_560c 2
    SET_ENTITY_INVINCIBLE 0x03c1_4370 0x3bd9_0347_5a3c_78c9 3
    SET_ENTITY_CAN_BE_DAMAGED 0x03c1_3310 0x46f1_79e0_f2f9_2add 3
    SET_ENTITY_AS_MISSION_ENTITY 0x03c1_2f00 0xf7d1_a791_23e6_3d77 4
    DELETE_ENTITY 0x03c0_6ff0 0x42e6_5b68_b32c_7387 1
    GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS 0x03c0_bd10 0x4f1e_d7b7_e766_0cd7 4
    HAS_COLLISION_LOADED_AROUND_ENTITY 0x03c0_ce60 0xad46_30a3_414e_9ff6 2
    REQUEST_COLLISION_AT_COORD 0x0446_9e80 0x9d5f_cc36_f5c8_df0e 2
    GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD 0x03e8_5910 0x9ce6_1954_d5d6_3565 4
    GET_WATER_HEIGHT_NO_WAVES 0x04a8_7930 0x5d9d_3fc0_230c_96f5 3
    GET_CLOSEST_VEHICLE_NODE_WITH_HEADING 0x0445_dbe0 0x34db_ccab_dc30_02b3 7
    GET_VEHICLE_PED_IS_USING 0x04bf_5050 0xe5d1_5782_9f6b_52fe 3
    SET_PED_INTO_VEHICLE 0x04bf_8ea0 0x61e3_f9c2_08a4_f29d 5
    SET_VEHICLE_FIXED 0x04a9_3300 0x562e_51a9_867e_ed7d 2
    SET_VEHICLE_ENGINE_HEALTH 0x04a9_3100 0x74b9_ab10_7423_a466 3
    SET_VEHICLE_BODY_HEALTH 0x04a9_1fd0 0x0d73_985f_aa33_551b 3
    SET_VEHICLE_PETROL_TANK_HEALTH 0x04a9_4170 0x1c41_36b3_954d_6e71 3
    SET_VEHICLE_DIRT_LEVEL 0x04a9_2aa0 0x116e_a2f5_8a73_cb9f 3
    SET_VEHICLE_FORWARD_SPEED 0x04a9_33c0 0x60ed_0918_0606_d50b 4
    SET_VEHICLE_ENGINE_ON 0x04a9_3160 0x3465_d187_49b3_05eb 5
    SET_VEHICLE_CAN_BE_VISIBLY_DAMAGED 0x04a9_2270 0x17ee_abe3_b407_ece5 3
    SET_VEHICLE_TYRES_CAN_BURST 0x04a9_4d40 0xcaef_901a_142f_5b16 3
    IS_WAYPOINT_ACTIVE 0x044c_0de0 0x3954_a11b_dfd4_e440 0
    GET_WAYPOINT_COORDS 0x044b_e440 0x3c08_78c4_d64c_f2f8 0
    SET_CLOCK_TIME 0x03cd_69a0 0x04d2_1127_c5ad_3a60 4
    PAUSE_CLOCK 0x03cd_53c0 0x6d40_c881_b2e5_a6f3 2
    SET_TIME_SCALE 0x03e9_1720 0xaf7a_b7a9_697d_509f 1
    SET_WEATHER_TYPE 0x03e9_20d0 0x01f6_a4a5_a6e8_b0e5 7
    CLEAR_WEATHER_TYPE_PERSIST 0x03e8_3470 0xece1_b516_27a2_01a3 0
    CLEAR_PLAYER_WANTED_LEVEL 0x03e8_3400 0x6d73_8559_b1b4_6693 2
    SET_DISABLE_PLAYER_WANTED_LEVEL 0x03e9_1860 0xc6e0_04e4_798b_2ec7 3
    GET_MAX_WANTED_LEVEL 0x03e8_6760 0x1d48_67b5_2fb3_052e 0
    SET_MAX_WANTED_LEVEL 0x03e9_0b70 0x11dc_91e6_d75b_42d3 1
    SET_POLICE_IGNORE_PLAYER 0x03e9_0ff0 0x3cdc_5451_252f_7504 3
    TASK_VEHICLE_DRIVE_WANDER 0x044c_9430 0x62cc_82ff_b7fe_bd6a 7
    TASK_VEHICLE_DRIVE_TO_COORD 0x044c_9120 0x9a62_8858_1d5d_55d0 12
    SET_DRIVE_TASK_CRUISE_SPEED 0x044c_2d50 0x82ce_26f7_a364_7b42 3
    CLEAR_PED_TASKS 0x044b_d630 0xe950_0d32_1e10_c3ed 4
    // It has no name: true while the title plays a scene of its own (after a save is loaded, too).
    IN_A_SCENE 0x04bf_56c0 0x5729_0336_25ed_a6f2 0
}

/// A ped or a vehicle, as the title names it; all zero is none.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Entity(u64, u64);

impl Entity {
    pub fn valid(self) -> bool {
        self != Entity::default()
    }
}

pub type Point = [f32; 3];

fn float(v: f32) -> u64 {
    u64::from(v.to_bits())
}

fn point(p: Point) -> [u64; 2] {
    [u64::from(p[0].to_bits()) | u64::from(p[1].to_bits()) << 32, float(p[2])]
}

fn to_point(cells: [u64; 2]) -> Point {
    [cells[0], cells[0] >> 32, cells[1]].map(|c| f32::from_bits(c as u32))
}

/// How a driver drives: as the title's own traffic does.
const DRIVING_STYLE: u64 = 0x0010_4087;

/// The arguments of `VI_CREATE_VEHICLE_ASYNC` as the title's own calls fill them: a block of 96
/// bytes (the model at 0, -1 at 0x1c, the place at 0x20, the heading at 0x30, two flags from 0x39,
/// -1.0 at 0x54), no cancel token, and the program's token of the task's type.
pub fn vehicle_cells(model: u64, at: Point, heading: f32, token: u32) -> [u64; 14] {
    let [xy, z] = point(at);
    let mut c = [0; 14];
    c[0] = model;
    c[3] = 0xffff_ffff_0000_0000;
    c[4] = xy;
    c[5] = z;
    c[6] = float(heading);
    c[7] = 0x1_0100;
    c[10] = u64::from((-1.0f32).to_bits()) << 32;
    c[13] = u64::from(token);
    c
}

/// Copies `to.len()` bytes at `at`, or false. The kernel copies: where there is no memory it says
/// so, and a plain read would fault.
fn read(at: u64, to: &mut [u8]) -> bool {
    use windows_sys::Win32::System::Diagnostics::Debug::ReadProcessMemory;
    use windows_sys::Win32::System::Threading::GetCurrentProcess;
    if !(0x1_0000..1 << 47).contains(&at) {
        return false;
    }
    let mut done = 0;
    // SAFETY: writes at most `to.len()` bytes into `to`; the kernel checks what it reads.
    let ok = unsafe {
        ReadProcessMemory(GetCurrentProcess(), at as *const _, to.as_mut_ptr().cast(), to.len(), &mut done)
    };
    ok != 0 && done == to.len()
}

fn read_u64(at: u64) -> Option<u64> {
    let mut b = [0; 8];
    read(at, &mut b).then(|| u64::from_le_bytes(b))
}

fn read_u32(at: u64) -> Option<u32> {
    let mut b = [0; 4];
    read(at, &mut b).then(|| u32::from_le_bytes(b))
}

/// The title's static TLS block of this thread; 0 if there is none.
fn tls_block() -> u64 {
    let Some(index) = larp_loader::title_tls_index() else {
        return 0;
    };
    let array: *const u64;
    // SAFETY: gs:[0x58] holds the thread's TLS array.
    unsafe { std::arch::asm!("mov {}, gs:[0x58]", out(reg) array, options(nostack, readonly, preserves_flags)) };
    if array.is_null() {
        return 0;
    }
    // SAFETY: the loader gave the title's image this slot, so every thread's array has it.
    unsafe { array.add(index as usize).read() }
}

/// The script that runs on this thread, by its address; 0 if none does.
fn script_here() -> u64 {
    match tls_block() {
        0 => 0,
        // SAFETY: the block of the title's TLS section, which is longer than this field's end.
        block => unsafe { ((block + TLS_SCRIPT) as *const u64).read() },
    }
}

/// The id a native's handler carries: it opens with pushes, `sub rsp` and `cmp dword [rcx+10h], 0`
/// (the count of arguments), and a `js` leads to `mov r64, [..]; mov r64, id`. None where the code
/// is not that, which a hook on it also makes so. `code` reads the bytes at an offset.
fn own_id(code: impl Fn(usize, &mut [u8]) -> bool) -> Option<u64> {
    let mut head = [0u8; 40];
    if !code(0, &mut head) {
        return None;
    }
    let mut i = 0;
    while i < 24 {
        i += match head[i..] {
            [0x53 | 0x55..=0x57, ..] => 1,
            [0x41, 0x54..=0x57, ..] => 2,
            [0x48, 0x83, 0xec, ..] => 4,
            [0x48, 0x81, 0xec, ..] => 7,
            _ => break,
        };
    }
    if head[i..].get(..4)? != [0x83, 0x79, 0x10, 0] {
        return None;
    }
    i += 4;
    if matches!(head[i..], [0x48 | 0x49, 0x89, ..]) {
        i += 3;
    }
    let cold = match head[i..] {
        [0x78, rel, ..] => (i + 2).checked_add_signed(isize::from(rel as i8))?,
        [0x0f, 0x88, a, b, c, d, ..] => (i + 6).checked_add_signed(i32::from_le_bytes([a, b, c, d]) as isize)?,
        _ => return None,
    };
    let mut block = [0u8; 14];
    if !code(cold, &mut block) {
        return None;
    }
    let load = if block[0] == 0x48 && block[1] == 0x8b { 3 } else { 4 };
    if !matches!(block[load..], [0x48 | 0x49, 0xb8..=0xbf, ..]) {
        return None;
    }
    let id = block.get(load + 2..load + 10)?;
    Some(u64::from_le_bytes(id.try_into().ok()?))
}

/// The title's script world for the length of a tick. Only the tick has one, so a native can be
/// called nowhere else.
pub struct Script {
    base: usize,
    _this_thread: PhantomData<*const ()>,
}

/// How a held task stands.
pub enum Task {
    Running,
    /// The vehicle, or none: the title refused it. The task is let go.
    Done(Option<Entity>),
}

/// A vehicle's task, held by a strong handle of the title's until it is done.
pub struct Pinned {
    /// Kept in one place for as long as the handle lives.
    holder: Box<Cells<4>>,
    /// The heap it was made in: only a script of that heap can look for it and let it go.
    heap: u64,
}

impl Script {
    fn call(&self, native: &Native, cells: &[u64]) -> [u64; 2] {
        let mut args = Cells([0u64; 16]);
        if cells.len() != native.cells || cells.len() > args.0.len() {
            tracing::error!(native = native.name, cells = cells.len(), "dev menu: a native called wrongly, not called");
            return [0; 2];
        }
        args.0[..cells.len()].copy_from_slice(cells);
        let mut ret = Cells([0u64; 16]);
        let mut context =
            Context { args: args.0.as_mut_ptr(), ret: ret.0.as_mut_ptr(), argc: cells.len() as i32, retc: 4 };
        // SAFETY: `install` found the native of this id at this place; its arguments are as many as
        // it reads; a script of the title runs on this thread (`Script` exists in the tick alone).
        unsafe {
            let handler: unsafe extern "C" fn(*mut Context) = std::mem::transmute(self.base + native.rva);
            handler(&mut context);
        }
        // SAFETY: the handler wrote through the pointer; read what is there now.
        let ret = unsafe { std::ptr::read_volatile(&ret.0) };
        [ret[0], ret[1]]
    }

    fn truth(&self, native: &Native, cells: &[u64]) -> bool {
        self.call(native, cells)[0] as u8 != 0
    }

    fn number(&self, native: &Native, cells: &[u64]) -> f32 {
        f32::from_bits(self.call(native, cells)[0] as u32)
    }

    pub fn player(&self) -> Entity {
        let [a, b] = self.call(&PLAYER_PED_ID, &[]);
        Entity(a, b)
    }

    pub fn vehicle_of(&self, ped: Entity) -> Entity {
        let [a, b] = self.call(&GET_VEHICLE_PED_IS_USING, &[ped.0, ped.1, 0]);
        Entity(a, b)
    }

    pub fn exists(&self, e: Entity) -> bool {
        e.valid() && self.truth(&DOES_ENTITY_EXIST, &[e.0, e.1])
    }

    pub fn dead(&self, e: Entity) -> bool {
        self.truth(&IS_ENTITY_DEAD, &[e.0, e.1])
    }

    pub fn place_of(&self, e: Entity) -> Point {
        to_point(self.call(&GET_ENTITY_COORDS, &[e.0, e.1, 0]))
    }

    pub fn put(&self, e: Entity, at: Point) {
        let [xy, z] = point(at);
        self.call(&SET_ENTITY_COORDS, &[e.0, e.1, xy, z, 0, 0, 0, 0, float(-1.0)]);
    }

    /// Radians, as everywhere in the title.
    pub fn heading(&self, e: Entity) -> f32 {
        self.number(&GET_ENTITY_HEADING, &[e.0, e.1])
    }

    pub fn turn(&self, e: Entity, heading: f32) {
        self.call(&SET_ENTITY_HEADING, &[e.0, e.1, float(heading)]);
    }

    pub fn speed(&self, e: Entity) -> f32 {
        self.number(&GET_ENTITY_SPEED, &[e.0, e.1])
    }

    pub fn model(&self, e: Entity) -> u64 {
        self.call(&GET_ENTITY_MODEL, &[e.0, e.1])[0]
    }

    pub fn freeze(&self, e: Entity, on: bool) {
        self.call(&FREEZE_ENTITY_POSITION, &[e.0, e.1, u64::from(on)]);
    }

    pub fn unhurt(&self, e: Entity, on: bool) {
        self.call(&SET_ENTITY_INVINCIBLE, &[e.0, e.1, u64::from(on)]);
    }

    pub fn can_be_damaged(&self, e: Entity, on: bool) {
        self.call(&SET_ENTITY_CAN_BE_DAMAGED, &[e.0, e.1, u64::from(on)]);
    }

    pub fn beside(&self, e: Entity, offset: Point) -> Point {
        let [xy, z] = point(offset);
        to_point(self.call(&GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS, &[e.0, e.1, xy, z]))
    }

    pub fn ground_loaded_round(&self, e: Entity) -> bool {
        self.truth(&HAS_COLLISION_LOADED_AROUND_ENTITY, &[e.0, e.1])
    }

    pub fn ask_for_ground(&self, at: Point) {
        self.call(&REQUEST_COLLISION_AT_COORD, &point(at));
    }

    /// The ground below `at`. Asked only where the ground is loaded round the player.
    pub fn ground(&self, at: Point) -> Option<f32> {
        let [mut z, mut normal] = [Cells([0u64; 2]), Cells([0u64; 2])];
        let [xy, height] = point(at);
        let cells = [xy, height, (&raw mut z) as u64, (&raw mut normal) as u64];
        let found = self.truth(&GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD, &cells);
        // SAFETY: a cell of ours the native wrote.
        let z = f32::from_bits(unsafe { (&raw const z.0[0]).read_volatile() } as u32);
        (found && z.is_finite()).then_some(z)
    }

    /// The water's height at a place, without its waves.
    pub fn water(&self, x: f32, y: f32) -> Option<f32> {
        let mut z = Cells([0u64; 2]);
        let [xy, height] = point([x, y, 500.0]);
        let found = self.truth(&GET_WATER_HEIGHT_NO_WAVES, &[xy, height, (&raw mut z) as u64]);
        // SAFETY: a cell of ours the native wrote.
        let z = f32::from_bits(unsafe { (&raw const z.0[0]).read_volatile() } as u32);
        (found && z.is_finite()).then_some(z)
    }

    /// The road nearest to `at` and its heading: the main ones, or any. Known only near the player.
    pub fn road(&self, at: Point, any: bool) -> Option<(Point, f32)> {
        let [mut node, mut heading] = [Cells([0u64; 2]), Cells([0u64; 2])];
        let [xy, z] = point(at);
        let cells = [xy, z, (&raw mut node) as u64, (&raw mut heading) as u64, u64::from(any), float(3.0), 0];
        let found = self.truth(&GET_CLOSEST_VEHICLE_NODE_WITH_HEADING, &cells);
        // SAFETY: cells of ours the native wrote.
        let (node, heading) =
            unsafe { ((&raw const node.0).read_volatile(), (&raw const heading.0[0]).read_volatile()) };
        let (node, heading) = (to_point(node), f32::from_bits(heading as u32));
        (found && node.iter().all(|c| c.is_finite()) && node != [0.0; 3])
            .then_some((node, if heading.is_finite() { heading } else { 0.0 }))
    }

    pub fn seat(&self, ped: Entity, vehicle: Entity) {
        // The driver's seat is -1.
        self.call(&SET_PED_INTO_VEHICLE, &[ped.0, ped.1, vehicle.0, vehicle.1, u64::from(u32::MAX)]);
    }

    pub fn start_engine(&self, v: Entity) {
        self.call(&SET_VEHICLE_ENGINE_ON, &[v.0, v.1, 1, 1, 0]);
    }

    pub fn fix(&self, v: Entity) {
        self.call(&SET_VEHICLE_FIXED, &[v.0, v.1]);
        for health in [&SET_VEHICLE_ENGINE_HEALTH, &SET_VEHICLE_BODY_HEALTH, &SET_VEHICLE_PETROL_TANK_HEALTH] {
            self.call(health, &[v.0, v.1, float(1000.0)]);
        }
        self.call(&SET_VEHICLE_DIRT_LEVEL, &[v.0, v.1, float(0.0)]);
    }

    pub fn push(&self, v: Entity, speed: f32) {
        self.call(&SET_VEHICLE_FORWARD_SPEED, &[v.0, v.1, float(speed), 0]);
    }

    pub fn harden(&self, v: Entity, on: bool) {
        self.unhurt(v, on);
        self.call(&SET_VEHICLE_CAN_BE_VISIBLY_DAMAGED, &[v.0, v.1, u64::from(!on)]);
        self.call(&SET_VEHICLE_TYRES_CAN_BURST, &[v.0, v.1, u64::from(!on)]);
    }

    pub fn delete(&self, e: Entity) {
        self.call(&SET_ENTITY_AS_MISSION_ENTITY, &[e.0, e.1, 1, 1]);
        let mut named = Cells([e.0, e.1]);
        self.call(&DELETE_ENTITY, &[(&raw mut named) as u64]);
    }

    /// The mark the player set on the map.
    pub fn waypoint(&self) -> Option<Point> {
        self.truth(&IS_WAYPOINT_ACTIVE, &[]).then(|| to_point(self.call(&GET_WAYPOINT_COORDS, &[])))
    }

    pub fn set_time(&self, hour: u32, minute: u32) {
        self.call(&SET_CLOCK_TIME, &[u64::from(hour), u64::from(minute), 0, 0]);
    }

    pub fn stop_clock(&self, stop: bool) {
        self.call(&PAUSE_CLOCK, &[u64::from(stop), 0]);
    }

    pub fn set_pace(&self, part: f32) {
        self.call(&SET_TIME_SCALE, &[float(part)]);
    }

    /// Four bytes of the title's own data, by their place from the image's start; None: no data
    /// of its lies there.
    pub fn peek(&self, at: usize) -> Option<u32> {
        // SAFETY: `datum` found the place in the image's mapped, writable data, on four bytes.
        self.datum(at).map(|p| unsafe { p.read_volatile() })
    }

    /// Writes them, and gives what stood there.
    pub fn poke(&self, at: usize, bits: u32) -> Option<u32> {
        let p = self.datum(at)?;
        // SAFETY: as above. The title may read it at any time, whole: four bytes on four.
        unsafe {
            let was = p.read_volatile();
            p.write_volatile(bits);
            Some(was)
        }
    }

    fn datum(&self, at: usize) -> Option<*mut u32> {
        (at % 4 == 0 && DATA.contains(&at)).then(|| (self.base + at) as *mut u32)
    }

    /// The weather of this name at once and for good, or the title's own again.
    pub fn set_weather(&self, name: Option<&str>) {
        match name {
            Some(name) => self.call(&SET_WEATHER_TYPE, &[u64::from(joaat(name)), 1, 1, 1, float(0.0), 1, 0]),
            None => self.call(&CLEAR_WEATHER_TYPE_PERSIST, &[]),
        };
    }

    pub fn most_wanted(&self) -> u32 {
        self.call(&GET_MAX_WANTED_LEVEL, &[])[0] as u32
    }

    pub fn set_most_wanted(&self, stars: u32) {
        self.call(&SET_MAX_WANTED_LEVEL, &[u64::from(stars)]);
    }

    pub fn unwanted(&self, ped: Entity, on: bool) {
        if on {
            self.call(&CLEAR_PLAYER_WANTED_LEVEL, &[ped.0, ped.1]);
        }
        self.call(&SET_DISABLE_PLAYER_WANTED_LEVEL, &[ped.0, ped.1, u64::from(on)]);
    }

    pub fn police_ignores(&self, ped: Entity, on: bool) {
        self.call(&SET_POLICE_IGNORE_PLAYER, &[ped.0, ped.1, u64::from(on)]);
    }

    pub fn in_a_scene(&self) -> bool {
        self.truth(&IN_A_SCENE, &[])
    }

    pub fn wander(&self, ped: Entity, v: Entity, speed: f32) {
        self.call(&TASK_VEHICLE_DRIVE_WANDER, &[ped.0, ped.1, v.0, v.1, float(speed), DRIVING_STYLE, 0]);
        self.call(&SET_DRIVE_TASK_CRUISE_SPEED, &[ped.0, ped.1, float(speed)]);
    }

    pub fn drive_to(&self, ped: Entity, v: Entity, to: Point, speed: f32) {
        let [xy, z] = point(to);
        let near_enough = float(10.0);
        self.call(
            &TASK_VEHICLE_DRIVE_TO_COORD,
            &[ped.0, ped.1, v.0, v.1, xy, z, float(speed), 0, 0, DRIVING_STYLE, near_enough, float(-1.0)],
        );
        self.call(&SET_DRIVE_TASK_CRUISE_SPEED, &[ped.0, ped.1, float(speed)]);
    }

    pub fn stop_tasks(&self, ped: Entity) {
        self.call(&CLEAR_PED_TASKS, &[ped.0, ped.1, 1, 0]);
    }

    fn in_image(&self, at: u64) -> bool {
        (self.base as u64..self.base as u64 + IMAGE_SIZE).contains(&at)
    }

    /// The program of the script that runs: what the title's builder of tasks asks for as well.
    fn program(&self) -> Option<u64> {
        let script = script_here();
        let table = read_u64(script)?;
        let asks = read_u64(table.checked_add(0x20)?)?;
        if !self.in_image(table) || !self.in_image(asks) {
            return None;
        }
        // SAFETY: the script's own method, in the title's code: the title calls it the same way, on
        // this thread, for each task it makes. It returns the program and changes nothing.
        let program = unsafe {
            let asks: unsafe extern "C" fn(u64) -> u64 = std::mem::transmute(asks as usize);
            asks(script)
        };
        (program != 0).then_some(program)
    }

    /// This program's token for the type whose result is a vehicle: with another the task is
    /// another thing, and the title falls later.
    pub fn vehicle_token(&self) -> Option<u32> {
        let program = self.program()?;
        let count = read_u32(program + PROGRAM_RANGES)?.min(64);
        let table = read_u64(program + PROGRAM_RANGE_TABLE)?;
        const AT_ONCE: u32 = 2048;
        let mut records = vec![0u8; AT_ONCE as usize * RECORD_SIZE as usize];
        for range in 0..u64::from(count) {
            let at = table + range * RANGE_SIZE;
            let (Some(module), Some(tokens)) = (read_u64(at), read_u64(at + 0x10)) else {
                continue;
            };
            let (first, end) = (tokens as u32, (tokens >> 32) as u32);
            let Some(list) = read_u64(module + MODULE_RECORDS) else {
                continue;
            };
            let mut token = first;
            while token < end {
                let n = (end - token).min(AT_ONCE);
                let bytes = &mut records[..n as usize * RECORD_SIZE as usize];
                if !read(list + u64::from(token - first) * RECORD_SIZE, bytes) {
                    break;
                }
                let is_it = |r: &[u8]| {
                    r[RECORD_HASH..RECORD_HASH + 8] == VEHICLE_TASK.to_le_bytes()
                        // Negative: the builder refuses the type.
                        && r[0x6f] & 0x80 == 0
                };
                if let Some(k) = bytes.chunks_exact(RECORD_SIZE as usize).position(is_it) {
                    return Some(token + k as u32);
                }
                token += n;
            }
        }
        None
    }

    /// Asks for a vehicle and holds the task; None if the title gave none that can be held.
    pub fn make_vehicle(&self, model: u64, at: Point, heading: f32, token: u32) -> Option<Pinned> {
        let heap = read_u64(tls_block() + TLS_HEAP).filter(|&h| h != 0)?;
        let task = self.call(&VI_CREATE_VEHICLE_ASYNC, &vehicle_cells(model, at, heading, token))[0];
        if !read(task, &mut [0; 0x40]) {
            return None;
        }
        let mut holder = Box::new(Cells([0u64; 4]));
        // SAFETY: `install` found the helper at this place; the task was made just now, in this call
        // of the title's script, so nothing has moved it; the holder is ours and stays where it is.
        unsafe {
            let pin: unsafe extern "C" fn(*mut u64, u64) = std::mem::transmute(self.base + PIN);
            pin(holder.0.as_mut_ptr(), task);
        }
        (holder.0[0] as u32 != 0).then_some(Pinned { holder, heap })
    }

    /// Looks at a held task. The collector moves it, so its place is asked of the handle each time.
    pub fn look_at(&self, task: &mut Pinned) -> Task {
        if read_u64(tls_block() + TLS_HEAP) != Some(task.heap) {
            return Task::Running;
        }
        let handle = task.holder.0[0] as u32;
        let object = || {
            let slots = read_u64(task.heap + HEAP_SLOTS)?;
            let stride = read_u32(task.heap + HEAP_SLOT_STRIDE)?;
            let slot = read_u64(slots + u64::from(handle >> 4 & 0xff_ffff) * u64::from(stride))?;
            let mut b = [0u8; 0x40];
            read(slot & 0x00ff_ffff_ffff_ffff, &mut b).then_some(b)
        };
        let Some(object) = object() else {
            return Task::Running;
        };
        let cell = |at: usize| object[at..at + 8].iter().rev().fold(0u64, |v, &b| v << 8 | u64::from(b));
        if u64::from(object[0x12]) != DONE {
            return Task::Running;
        }
        let (error, made) = (cell(0x20), Entity(cell(0x28), cell(0x30)));
        // SAFETY: `install` found the helper; the handle is ours, of this heap, and the task is done.
        unsafe {
            let unpin: unsafe extern "C" fn(*mut u64) = std::mem::transmute(self.base + UNPIN);
            unpin(task.holder.0.as_mut_ptr());
        }
        Task::Done((error == 0 && made.valid()).then_some(made))
    }
}

/// The hash of most names of the title (weathers among them), of the name in small letters.
pub fn joaat(name: &str) -> u32 {
    let mut h = 0u32;
    for b in name.bytes() {
        h = h.wrapping_add(u32::from(b.to_ascii_lowercase()));
        h = h.wrapping_add(h << 10);
        h ^= h >> 6;
    }
    h = h.wrapping_add(h << 3);
    h ^= h >> 11;
    h.wrapping_add(h << 15)
}

/// A model's key: the low half of MurmurHash3 x64_128 (seed 0) of its name in small letters.
pub fn model_key(name: &str) -> u64 {
    const C1: u64 = 0x87c3_7b91_1142_53d5;
    const C2: u64 = 0x4cf5_ad43_2745_937f;
    let mix1 = |k: u64| k.wrapping_mul(C1).rotate_left(31).wrapping_mul(C2);
    let mix2 = |k: u64| k.wrapping_mul(C2).rotate_left(33).wrapping_mul(C1);
    let word = |b: &[u8]| b.iter().rev().fold(0u64, |v, &b| v << 8 | u64::from(b));
    let end = |mut k: u64| {
        k = (k ^ k >> 33).wrapping_mul(0xff51_afd7_ed55_8ccd);
        k = (k ^ k >> 33).wrapping_mul(0xc4ce_b9fe_1a85_ec53);
        k ^ k >> 33
    };
    let name = name.to_ascii_lowercase();
    let (mut h1, mut h2) = (0u64, 0u64);
    let blocks = name.as_bytes().chunks_exact(16);
    let tail = blocks.remainder();
    for b in blocks {
        h1 = (h1 ^ mix1(word(&b[..8]))).rotate_left(27).wrapping_add(h2);
        h1 = h1.wrapping_mul(5).wrapping_add(0x52dc_e729);
        h2 = (h2 ^ mix2(word(&b[8..]))).rotate_left(31).wrapping_add(h1);
        h2 = h2.wrapping_mul(5).wrapping_add(0x3849_5ab5);
    }
    let (low, high) = tail.split_at(tail.len().min(8));
    h2 ^= mix2(word(high));
    h1 ^= mix1(word(low));
    h1 ^= name.len() as u64;
    h2 ^= name.len() as u64;
    h1 = h1.wrapping_add(h2);
    h2 = h2.wrapping_add(h1);
    end(h1).wrapping_add(end(h2))
}

// ---------------------------------------------------------------------------
// The tick
// ---------------------------------------------------------------------------

/// Which script our tick runs in.
struct Turn {
    base: usize,
    tick: fn(&Script),
    frame: i32,
    /// The thread chosen, and the frame it was last seen in.
    chosen: Option<(i32, i32)>,
    /// While one is being chosen: since which frame, and who called.
    since: Option<i32>,
    seen: Vec<Seen>,
}

struct Seen {
    thread: i32,
    script: u64,
    frames: u32,
    last: i32,
    /// Its program knows the task that makes a vehicle; None: not looked at yet.
    makes: Option<bool>,
}

static TURN: Mutex<Option<Turn>> = Mutex::new(None);
/// The chosen script by its address: the other scripts' calls leave the hook at once.
static CHOSEN: AtomicU64 = AtomicU64::new(0);
/// The processor's counter at the last tick.
static LAST: AtomicU64 = AtomicU64::new(0);
static BUSY: AtomicBool = AtomicBool::new(false);

/// No two ticks nearer than this many counts of the processor (a millisecond or less).
const GATE: u64 = 2_000_000;
/// After so many (a second or two) without a tick the others' calls are looked at again.
const LOST: u64 = 6_000_000_000;
const CHOOSING_FRAMES: i32 = 60;
const LOST_FRAMES: i32 = 90;

/// In `PLAYER_PED_ID`, before its first instruction.
unsafe extern "C" fn asked_for_player(regs: *mut Regs) {
    // SAFETY: reads the processor's counter.
    let now = unsafe { std::arch::x86_64::_rdtsc() };
    let since = now.wrapping_sub(LAST.load(Ordering::Relaxed));
    if since < GATE || BUSY.load(Ordering::Relaxed) {
        return;
    }
    let chosen = CHOSEN.load(Ordering::Relaxed);
    if chosen != 0 && since < LOST && script_here() != chosen {
        return;
    }
    // SAFETY: the saved registers; rcx is the native's context.
    let argc = unsafe { ((*regs).rcx as *const Context).read().argc };
    // Below zero it is no script's call: the title asks the handler for its id.
    if argc < 0 || BUSY.swap(true, Ordering::Acquire) {
        return;
    }
    if let Ok(mut turn) = TURN.try_lock()
        && let Some(turn) = turn.as_mut()
        && let Some(script) = turn.is_ours()
    {
        (turn.tick)(&script);
        // SAFETY: as above.
        LAST.store(unsafe { std::arch::x86_64::_rdtsc() }, Ordering::Relaxed);
    }
    BUSY.store(false, Ordering::Release);
}

impl Turn {
    fn is_ours(&mut self) -> Option<Script> {
        let script = Script { base: self.base, _this_thread: PhantomData };
        let here = script_here();
        if here == 0 {
            return None;
        }
        let frame = script.call(&GET_FRAME_COUNT, &[])[0] as i32;
        if self.frame == frame && self.chosen.is_some() {
            return None;
        }
        let thread = script.call(&GET_ID_OF_THIS_THREAD, &[])[0] as i32;
        if thread <= 0 {
            return None;
        }
        if let Some((ours, last)) = self.chosen {
            if ours == thread {
                self.chosen = Some((ours, frame));
                self.frame = frame;
                CHOSEN.store(here, Ordering::Relaxed);
                return Some(script);
            }
            if frame.wrapping_sub(last) < LOST_FRAMES {
                return None;
            }
            tracing::info!(thread = ours, "dev menu: the script it ran in is gone, choosing another");
            self.chosen = None;
            self.since = None;
            CHOSEN.store(0, Ordering::Relaxed);
        }
        self.choose(&script, frame, thread, here);
        None
    }

    /// Two or three seconds of looking on: the script that calls on the most frames, of those whose
    /// program can make a vehicle.
    fn choose(&mut self, script: &Script, frame: i32, thread: i32, here: u64) {
        let since = *self.since.get_or_insert_with(|| {
            self.seen.clear();
            frame
        });
        // One program looked through a frame: it is some megabytes.
        let look = self.frame != frame;
        let at = match self.seen.iter().position(|s| s.thread == thread) {
            Some(at) => at,
            None => {
                self.seen.push(Seen { thread, script: here, frames: 1, last: frame, makes: None });
                self.seen.len() - 1
            }
        };
        let seen = &mut self.seen[at];
        if seen.last != frame {
            seen.last = frame;
            seen.frames += 1;
        }
        if look && seen.makes.is_none() {
            seen.makes = Some(script.vehicle_token().is_some());
            self.frame = frame;
        }
        if frame.wrapping_sub(since) < CHOOSING_FRAMES {
            return;
        }
        let rank = |s: &Seen| (s.makes == Some(true), s.frames, std::cmp::Reverse(s.thread));
        if let Some(best) = self.seen.iter().max_by_key(|s| rank(s)) {
            tracing::info!(
                thread = best.thread,
                frames = best.frames,
                of = self.seen.len(),
                makes_vehicles = ?best.makes,
                "dev menu: runs in this script of the title"
            );
            self.chosen = Some((best.thread, frame));
            CHOSEN.store(best.script, Ordering::Relaxed);
        }
        self.seen = Vec::new();
        self.since = None;
    }
}

/// Checks every native and helper and puts the hook in; an error, with nothing changed, if
/// anything is not as it is in build 1.0.2.1.
///
/// # Safety
/// `base` is the mapped image of that build and no title thread runs yet.
pub unsafe fn install(base: usize, tick: fn(&Script)) -> Result<(), String> {
    for native in NATIVES {
        let code = |at: usize, to: &mut [u8]| {
            CODE.contains(&(native.rva + at)) && read((base + native.rva + at) as u64, to)
        };
        if own_id(code) != Some(native.id) {
            return Err(format!("{} is not at {:#x}", native.name, native.rva));
        }
    }
    let helpers: [(&str, usize, &[u8]); 2] = [("pin", PIN, &PIN_PROLOGUE), ("unpin", UNPIN, &UNPIN_PROLOGUE)];
    for (name, rva, first) in helpers {
        let mut there = vec![0; first.len()];
        if !read((base + rva) as u64, &mut there) || there != first {
            return Err(format!("{name} at {rva:#x} is {there:02x?}"));
        }
    }
    let turn = Turn { base, tick, frame: -1, chosen: None, since: None, seen: Vec::new() };
    *TURN.lock().map_err(|e| e.to_string())? = Some(turn);
    // SAFETY: the caller's promise; the prologue is three pushes and `sub rsp`, and the handler's
    // only jump back goes behind them.
    unsafe { callhook::hook_entry(base + PLAYER_PED_ID.rva, &PLAYER_PED_ID_PROLOGUE, asked_for_player) }
        .map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_models_key_is_the_low_half_of_murmur3() {
        assert_eq!(model_key("player_story000_00"), 0x6b13_b6b4_3f95_9856);
        assert_eq!(model_key("Player_Story000_00"), 0x6b13_b6b4_3f95_9856);
        // Of each length round a block's end, and the menu's own names.
        assert_eq!(model_key("prop_am_gurney_01a"), 0x69a9_0ee1_8852_48a2);
        assert_eq!(model_key("bmx"), 0x70d5_4e4d_4361_6bcb);
        assert_eq!(model_key("scorcher"), 0xb8a9_409b_d69c_586c);
        assert_eq!(model_key("inflatabletowring"), 0xb65a_13c5_89da_a389);
        assert_eq!(model_key("speeder700gt"), 0xeed9_24e1_31e0_f119);
    }

    #[test]
    fn joaat_is_the_titles() {
        assert_eq!(joaat("adder"), 0xb779_a091);
        assert_eq!(joaat("SUNNY"), joaat("sunny"));
    }

    #[test]
    fn the_vehicle_block_is_as_the_title_fills_it() {
        let cells = vehicle_cells(0x1122_3344_5566_7788, [1.0, 2.0, 3.0], 0.5, 2810);
        let b: Vec<u8> = cells.iter().flat_map(|c| c.to_le_bytes()).collect();
        let f = |at: usize| f32::from_le_bytes(b[at..at + 4].try_into().unwrap());
        assert_eq!(b[..8], 0x1122_3344_5566_7788u64.to_le_bytes());
        assert_eq!(b[8..0x1c], [0; 20]);
        assert_eq!(b[0x1c..0x20], [0xff; 4]);
        assert_eq!([f(0x20), f(0x24), f(0x28), f(0x30)], [1.0, 2.0, 3.0, 0.5]);
        assert_eq!(b[0x38..0x40], [0, 1, 1, 0, 0, 0, 0, 0]);
        assert_eq!(f(0x54), -1.0);
        // Behind the 96 bytes: no cancel token, and the type's.
        assert_eq!(cells[12..], [0, 2810]);
        assert_eq!(cells.len(), VI_CREATE_VEHICLE_ASYNC.cells);
    }

    #[test]
    fn a_vector_is_two_cells() {
        let p = [-562.7, 34.1, 5.25];
        assert_eq!(to_point(point(p)), p);
    }

    #[test]
    fn a_handler_tells_its_id_and_a_hooked_one_does_not() {
        // PLAYER_PED_ID's, with the call and the copy between left out.
        let mut code = vec![0x56, 0x57, 0x53, 0x48, 0x83, 0xec, 0x30, 0x83, 0x79, 0x10, 0, 0x48, 0x89, 0xce, 0x78, 0x37];
        code.resize(0x47, 0x90);
        code.extend([0x48, 0x8b, 0x06, 0x48, 0xb9]);
        code.extend(0x6471_f11f_f69d_8a77u64.to_le_bytes());
        code.resize(0x80, 0xcc);
        let read_in = |code: &[u8]| {
            let code = code.to_vec();
            own_id(move |at, to| code.get(at..at + to.len()).map(|b| to.copy_from_slice(b)).is_some())
        };
        assert_eq!(read_in(&code), Some(PLAYER_PED_ID.id));
        code[..5].copy_from_slice(&[0xe9, 1, 2, 3, 4]);
        assert_eq!(read_in(&code), None);
        assert_eq!(read_in(&[0xcc; 8]), None);
    }

    #[test]
    fn no_native_is_listed_twice() {
        for (n, a) in NATIVES.iter().enumerate() {
            assert!(CODE.contains(&a.rva), "{}", a.name);
            assert!(NATIVES[n + 1..].iter().all(|b| b.rva != a.rva && b.id != a.id), "{}", a.name);
        }
    }
}
