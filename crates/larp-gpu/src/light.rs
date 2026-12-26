//! TENSOR: an upscaler of the layer's own, the fourth answer of [`crate::dlss`]: for cards on which FSR 4 costs too much. On
//! a GTX 1650 at 1920x1080 that takes 4 ms of each frame and 93 MB of the card, and the title's own TAAU 3 ms.
//!
//! Three compute programs (`light.hlsl`). One group of threads measures how bright the picture is: the title gives neither an
//! exposure nor colours that have one. The next runs at the size the title draws at: of each pixel's neighbourhood the
//! middle colour and its spread, gathered over the last frames, the motion of its nearest thing, and whether the pixel was
//! hidden in the frame before.
//! The last runs at the size shown: the past picture is brought along the motion by a cubic filter, held to what the
//! neighbourhood can bear out, and this frame's four nearest samples are added, each with a word that fades with its
//! distance from the pixel. What is known of a pixel is kept beside its colour, so a still picture gathers the detail of
//! all the title's jittered frames. The sharpening asked for ([`crate::sharpen`]) is done in the same step.
//!
//! The ideas are those of the known temporal upscalers (Epic's TAAU, AMD's FSR 2, Qualcomm's SGSR 2); the code is ours.
//!
//! `LARP_LIGHT_HLSL=<file>` takes the programs from a file and again whenever it changes, for the bench.

use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, OnceLock, PoisonError};
use std::time::SystemTime;

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use crate::barriers::{ACCESS_SHADER_RESOURCE, LAYOUT_UNORDERED_ACCESS, around, record_textures};
use crate::dlssfg::View;
use crate::ffx;
use crate::fsr::DispatchUpscale;
use crate::object::This;

const SOURCE: &str = include_str!("light.hlsl");

/// The constants of the programs, as `light.hlsl` names them.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
struct Given {
    drawn: [u32; 2],
    shown: [u32; 2],
    jitter: [f32; 2],
    jitter_was: [f32; 2],
    to_drawn: [f32; 2],
    to_shown: [f32; 2],
    vectors: [f32; 2],
    texel_drawn: [f32; 2],
    texel_shown: [f32; 2],
    fixed: f32,
    sharpness: f32,
    fresh: u32,
    narrow: f32,
    usual: f32,
    grain: f32,
    per_metre: f32,
    /// Whether the way of the camera is known.
    camera: u32,
    spare: [f32; 2],
    /// [`View::picture_to_picture_of`], from this frame to the one before.
    to_was: [[f32; 4]; 4],
}

const CONSTANTS: u32 = (size_of::<Given>() / 4) as u32;
const _: () = assert!(CONSTANTS == 44);

/// How fast a sample's word fades with its distance from the pixel, for each pixel shown: `exp(-2.29 d^2)`, the fit of a
/// Blackman-Harris window that temporal filters commonly use, as a power of two.
const FADES: f32 = 2.29 / std::f32::consts::LN_2;

/// What that comes to over all places a sample may have in a pixel shown, of a frame that draws as many as are shown.
const USUAL: f32 = std::f32::consts::PI / 2.29;

/// Its nearest plane in metres, where it names none.
const NEAREST: f32 = 0.05;

fn given(
    title: &DispatchUpscale,
    jitter_was: [f32; 2],
    fresh: bool,
    drawn_textures: [u32; 2],
    shown_textures: [u32; 2],
    sharpness: f32,
    frame: u64,
    to_was: Option<[[f32; 4]; 4]>,
) -> Given {
    let (drawn, shown) = (title.render, title.upscale);
    let ratio = |a: u32, b: u32| a as f32 / b.max(1) as f32;
    let to_shown = [ratio(shown[0], drawn[0]), ratio(shown[1], drawn[1])];
    let scale = |v: f32| if v == 0.0 { 1.0 } else { v };
    Given {
        drawn,
        shown,
        jitter: title.jitter,
        jitter_was,
        to_drawn: [ratio(drawn[0], shown[0]), ratio(drawn[1], shown[1])],
        to_shown,
        vectors: title.vectors_scale.map(scale),
        texel_drawn: drawn_textures.map(|side| 1.0 / side.max(1) as f32),
        texel_shown: shown_textures.map(|side| 1.0 / side.max(1) as f32),
        fixed: 0.0,
        sharpness,
        fresh: u32::from(fresh),
        narrow: FADES * to_shown[0] * to_shown[1],
        usual: USUAL / (to_shown[0] * to_shown[1]).max(1.0),
        // (The golden ratio's steps: the numbers of near frames lie far apart.)
        grain: (frame as f64 * 0.618_033_988_75).fract() as f32,
        per_metre: 1.0 / near_plane(title.planes),
        camera: u32::from(to_was.is_some()),
        spare: [if MEND.on() { 0.0 } else { 1.0 }, 0.0],
        to_was: to_was.unwrap_or_default(),
    }
}

/// The nearest plane of the two the title names: with an inverted depth either may come first.
pub(crate) fn near_plane(planes: [f32; 2]) -> f32 {
    let near = planes.into_iter().filter(|p| p.is_finite() && *p > 0.0).fold(f32::INFINITY, f32::min);
    if (0.001..10.0).contains(&near) { near } else { NEAREST }
}

/// `LARP_LIGHT_PAST=0`: each frame is shown by itself, coarse and restless: what is still wrong is not the past's work.
static KEEPS: crate::live::Live = crate::live::Live::new("LARP_LIGHT_PAST", true);

/// `LARP_LIGHT_MEND=0`: a sample that is no number is black, as it was: then the title's own holes show.
static MEND: crate::live::Live = crate::live::Live::new("LARP_LIGHT_MEND", true);

/// Why it was given up for the run.
static GIVEN_UP: OnceLock<String> = OnceLock::new();
static MADE: AtomicU64 = AtomicU64::new(0);
static EVALUATED: AtomicU64 = AtomicU64::new(0);
static SKIPPED: AtomicU64 = AtomicU64::new(0);

fn give_up(why: String) {
    if GIVEN_UP.set(why.clone()).is_ok() {
        tracing::warn!("the light upscaler: given up for the run: {why}");
        crate::dlss::missing(crate::dlss::LIGHT, &why);
    }
}

/// Whether it can answer: always, unless it was given up.
pub fn ready() -> bool {
    GIVEN_UP.get().is_none()
}

/// For the launch's report: nothing has to be there.
pub fn prepare() -> Result<String, String> {
    Ok("the layer's own, no files needed".to_owned())
}

/// `LARP_LIGHT_WORKED=0`: the last program takes this frame's samples from the title's picture and brings each into the
/// numbers it works in, four a pixel shown, as it did before the one ahead of it wrote them down for it.
static WORKED: crate::live::Live = crate::live::Live::new("LARP_LIGHT_WORKED", true);

/// Views for one dispatch: two tables of seven that are read and four that are written (u0 to u2 and u4).
const READ: u32 = 7;
const WRITTEN: u32 = 4;
const TABLE: u32 = READ + WRITTEN;
/// Dispatches whose views last until their lists have run.
const RING: u32 = 16;

/// What the programs are recorded with.
struct Programs {
    views: ID3D12DescriptorHeap,
    cpu: usize,
    gpu: u64,
    step: u32,
    next: AtomicU32,
    root: ID3D12RootSignature,
    /// The programs, the state of the file they are from, if one was named, and which were made.
    made: Mutex<Made>,
}

/// PASS 0, 1 and 2, and the last two again as they are without [`WORKED`].
type All = [ID3D12PipelineState; 5];

struct Made {
    all: All,
    from: Option<SystemTime>,
    /// Replaced ones: lists on their way may still name them.
    old: Vec<All>,
    looked: u32,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Programs {}
// SAFETY: as above.
unsafe impl Sync for Programs {}

/// The file the programs are taken from instead, for the bench.
fn file() -> Option<&'static PathBuf> {
    static FILE: OnceLock<Option<PathBuf>> = OnceLock::new();
    FILE.get_or_init(|| std::env::var_os("LARP_LIGHT_HLSL").filter(|v| !v.is_empty()).map(PathBuf::from)).as_ref()
}

fn stamp(file: &std::path::Path) -> Option<SystemTime> {
    std::fs::metadata(file).ok()?.modified().ok()
}

fn programs(device: &ID3D12Device) -> Option<&'static Programs> {
    static PROGRAMS: OnceLock<Option<Programs>> = OnceLock::new();
    PROGRAMS
        .get_or_init(|| Programs::new(device).map_err(|e| give_up(format!("its programs were not made ({e})"))).ok())
        .as_ref()
}

fn compile(source: &str, pass: u32, worked: bool) -> windows::core::Result<Vec<u8>> {
    use windows::core::s;
    let worked = u32::from(worked);
    crate::host::compile(&format!("#define PASS {pass}\n#define WORKED {worked}\n{source}"), s!("main"), s!("cs_5_1"))
}

fn make(device: &ID3D12Device, root: &ID3D12RootSignature, source: &str) -> windows::core::Result<All> {
    let one = |pass: u32, worked: bool| {
        let code = compile(source, pass, worked)?;
        // SAFETY: the description points at the live code and root signature.
        unsafe {
            device.CreateComputePipelineState::<ID3D12PipelineState>(&D3D12_COMPUTE_PIPELINE_STATE_DESC {
                pRootSignature: std::mem::transmute_copy(root),
                CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
                ..Default::default()
            })
        }
    };
    Ok([one(0, true)?, one(1, true)?, one(2, true)?, one(1, false)?, one(2, false)?])
}

impl Programs {
    fn new(device: &ID3D12Device) -> windows::core::Result<Programs> {
        let kind = D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV;
        let range = |kind, count, register, at| D3D12_DESCRIPTOR_RANGE {
            RangeType: kind,
            NumDescriptors: count,
            BaseShaderRegister: register,
            RegisterSpace: 0,
            OffsetInDescriptorsFromTableStart: at,
        };
        let ranges = [
            range(D3D12_DESCRIPTOR_RANGE_TYPE_SRV, READ, 0, 0),
            range(D3D12_DESCRIPTOR_RANGE_TYPE_UAV, 3, 0, READ),
            range(D3D12_DESCRIPTOR_RANGE_TYPE_UAV, 1, 4, READ + 3),
        ];
        let params = [
            crate::host::root_param_constants(0, CONSTANTS),
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE {
                        NumDescriptorRanges: ranges.len() as u32,
                        pDescriptorRanges: ranges.as_ptr(),
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
            // The measured brightness: written by PASS 0 (u3), read by the others (b1).
            crate::host::root_param_descriptor(D3D12_ROOT_PARAMETER_TYPE_UAV, 3),
            crate::host::root_param_descriptor(D3D12_ROOT_PARAMETER_TYPE_CBV, 1),
        ];
        let sampler = |filter, at| D3D12_STATIC_SAMPLER_DESC {
            Filter: filter,
            AddressU: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressV: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressW: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            ShaderRegister: at,
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            ..Default::default()
        };
        let samplers = [sampler(D3D12_FILTER_MIN_MAG_MIP_POINT, 0), sampler(D3D12_FILTER_MIN_MAG_LINEAR_MIP_POINT, 1)];
        let desc = D3D12_ROOT_SIGNATURE_DESC {
            NumParameters: params.len() as u32,
            pParameters: params.as_ptr(),
            NumStaticSamplers: samplers.len() as u32,
            pStaticSamplers: samplers.as_ptr(),
            Flags: D3D12_ROOT_SIGNATURE_FLAG_NONE,
        };
        // SAFETY: the description points at live parameters, ranges and samplers; the blob's bytes are used before it is
        // dropped; plain heap creation.
        unsafe {
            let mut blob: Option<windows::Win32::Graphics::Direct3D::ID3DBlob> = None;
            D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None)?;
            let blob = blob.ok_or_else(windows::core::Error::empty)?;
            let bytes = std::slice::from_raw_parts(blob.GetBufferPointer().cast::<u8>(), blob.GetBufferSize());
            let root: ID3D12RootSignature = device.CreateRootSignature(0, bytes)?;
            let views: ID3D12DescriptorHeap = device.CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC {
                Type: kind,
                NumDescriptors: RING * 2 * TABLE,
                Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE,
                NodeMask: 0,
            })?;
            let from = file().and_then(|file| stamp(file));
            let named = file().and_then(|file| std::fs::read_to_string(file).ok());
            let all = match named.as_deref().map(|named| make(device, &root, named)) {
                Some(Ok(all)) => all,
                Some(Err(e)) => {
                    tracing::warn!("the light upscaler: the file's programs were not made, its own are used ({e})");
                    make(device, &root, SOURCE)?
                }
                None => make(device, &root, SOURCE)?,
            };
            Ok(Programs {
                cpu: views.GetCPUDescriptorHandleForHeapStart().ptr,
                gpu: views.GetGPUDescriptorHandleForHeapStart().ptr,
                step: device.GetDescriptorHandleIncrementSize(kind),
                views,
                next: AtomicU32::new(0),
                root,
                made: Mutex::new(Made { all, from, old: Vec::new(), looked: 0 }),
            })
        }
    }

    /// The programs, made again where the file they were named from has changed.
    fn all(&self, device: &ID3D12Device) -> All {
        let mut made = self.made.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(file) = file() {
            made.looked += 1;
            let now = if made.looked.is_multiple_of(16) { stamp(file) } else { made.from };
            if now.is_some() && now != made.from {
                made.from = now;
                match std::fs::read_to_string(file).map_err(windows::core::Error::from).and_then(|s| make(device, &self.root, &s)) {
                    Ok(all) => {
                        let was = std::mem::replace(&mut made.all, all);
                        made.old.push(was);
                        tracing::info!("the light upscaler: its programs were taken from the file again");
                    }
                    Err(e) => tracing::warn!("the light upscaler: the file's programs were not made, the old ones stay ({e})"),
                }
            }
        }
        made.all.clone()
    }
}

/// A texture of ours; between two uses it is in the layout for unordered access.
fn texture(device: &ID3D12Device, size: [u32; 2], format: DXGI_FORMAT) -> windows::core::Result<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(size[0]),
        Height: size[1],
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain creation of a texture.
    unsafe {
        device.CreateCommittedResource(
            &heap,
            D3D12_HEAP_FLAG_NONE,
            &desc,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            None,
            &mut made,
        )?;
    }
    let made = made.ok_or_else(windows::core::Error::empty)?;
    crate::hostmem::committed(crate::hostmem::Pool::Sharpen, &heap, &made);
    Ok(made)
}

/// The buffer of the measured brightness: zeroes until the first frame, which takes that for nothing known.
fn brightness(device: &ID3D12Device) -> windows::core::Result<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: u64::from(D3D12_CONSTANT_BUFFER_DATA_PLACEMENT_ALIGNMENT),
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain creation of a buffer.
    unsafe {
        device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COMMON, None, &mut made)?;
    }
    let made = made.ok_or_else(windows::core::Error::empty)?;
    crate::hostmem::committed(crate::hostmem::Pool::Sharpen, &heap, &made);
    Ok(made)
}

/// The buffer from one use to the other; between lists it is in neither, and the first use there takes it as it needs.
fn turned(buffer: &ID3D12Resource, from: D3D12_RESOURCE_STATES, to: D3D12_RESOURCE_STATES) -> D3D12_RESOURCE_BARRIER {
    D3D12_RESOURCE_BARRIER {
        Type: D3D12_RESOURCE_BARRIER_TYPE_TRANSITION,
        Flags: D3D12_RESOURCE_BARRIER_FLAG_NONE,
        Anonymous: D3D12_RESOURCE_BARRIER_0 {
            Transition: std::mem::ManuallyDrop::new(D3D12_RESOURCE_TRANSITION_BARRIER {
                // SAFETY: a borrowed pointer of the same layout, not released by the barrier.
                pResource: unsafe { std::mem::transmute_copy(buffer) },
                Subresource: D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES,
                StateBefore: from,
                StateAfter: to,
            }),
        },
    }
}

const COLOUR: DXGI_FORMAT = DXGI_FORMAT_R16G16B16A16_FLOAT;
const DEPTH: DXGI_FORMAT = DXGI_FORMAT_R16_FLOAT;

/// The last context's textures, for the next one's: those of the size that stays are kept, 33 MB of the 55, and only the
/// others made anew. `LARP_LIGHT_KEPT=0`: each context makes its own, as before.
static KEPT: Mutex<Option<(u64, Arc<Textures>)>> = Mutex::new(None);
static KEEPS_TEXTURES: crate::live::Live = crate::live::Live::new("LARP_LIGHT_KEPT", true);
/// The title's frame resets so far: two contexts between which none was may both be in use, and share nothing.
static RESETS: AtomicU64 = AtomicU64::new(0);

/// The title makes its upscaler's context anew: `stays`, this one's.
pub(crate) fn leaves(stays: bool) {
    RESETS.fetch_add(1, Relaxed);
    if !stays && let Some((_, textures)) = KEPT.lock().unwrap_or_else(PoisonError::into_inner).take() {
        crate::host::retire(textures);
    }
}

/// What a context keeps on the card: with the size drawn of 1120x624 and 1920x1080 shown 55 MB.
struct Textures {
    drawn: [u32; 2],
    shown: [u32; 2],
    /// Written in turn: the past and the present.
    past: [ID3D12Resource; 2],
    depth: [ID3D12Resource; 2],
    middle: [ID3D12Resource; 2],
    moved: ID3D12Resource,
    /// This frame's samples in the numbers the programs work in.
    worked: ID3D12Resource,
    /// What PASS 0 measures.
    light: ID3D12Resource,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Textures {}
// SAFETY: as above.
unsafe impl Sync for Textures {}

fn bytes(drawn: [u32; 2], shown: [u32; 2]) -> u64 {
    let pixels = |size: [u32; 2]| u64::from(size[0]) * u64::from(size[1]);
    pixels(shown) * 2 * 8 + pixels(drawn) * (4 * 8 + 2 * 2)
}

impl Textures {
    /// Those for these sizes, with what fits of `old`, that nothing sent from here on uses otherwise. (All of them rest in
    /// one state between lists, and a context that knows no frame before reads none.)
    fn new(
        device: &ID3D12Device,
        drawn: [u32; 2],
        shown: [u32; 2],
        old: Option<&Textures>,
    ) -> windows::core::Result<Textures> {
        let same_shown = old.filter(|old| old.shown == shown);
        let same_drawn = old.filter(|old| old.drawn == drawn);
        let all = bytes(drawn, shown);
        let kept = [same_shown.map(|_| bytes([0; 2], shown)), same_drawn.map(|_| bytes(drawn, [0; 2]))];
        crate::room::for_many(all - kept.iter().flatten().sum::<u64>());
        let pair = |old: Option<&[ID3D12Resource; 2]>, size, format| match old {
            Some(pair) => Ok(pair.clone()),
            None => Ok::<_, windows::core::Error>([texture(device, size, format)?, texture(device, size, format)?]),
        };
        Ok(Textures {
            drawn,
            shown,
            past: pair(same_shown.map(|old| &old.past), shown, COLOUR)?,
            depth: pair(same_drawn.map(|old| &old.depth), drawn, DEPTH)?,
            middle: pair(same_drawn.map(|old| &old.middle), drawn, COLOUR)?,
            moved: same_drawn.map_or_else(|| texture(device, drawn, COLOUR), |old| Ok(old.moved.clone()))?,
            worked: same_drawn.map_or_else(|| texture(device, drawn, COLOUR), |old| Ok(old.worked.clone()))?,
            light: match old {
                Some(old) => old.light.clone(),
                None => brightness(device)?,
            },
        })
    }

    /// [`Textures::new`] for a context, with those of the one before the last frame reset, and kept for the next.
    fn for_context(device: &ID3D12Device, drawn: [u32; 2], shown: [u32; 2]) -> windows::core::Result<Arc<Textures>> {
        if !KEEPS_TEXTURES.on() {
            return Textures::new(device, drawn, shown, None).map(Arc::new);
        }
        let resets = RESETS.load(Relaxed);
        let mut kept = KEPT.lock().unwrap_or_else(PoisonError::into_inner);
        let old = kept.take_if(|(made, _)| *made != resets).map(|(_, textures)| textures);
        let made = Arc::new(Textures::new(device, drawn, shown, old.as_deref())?);
        // (What does not fit the new size goes once the lists that read it have run.)
        if let Some(old) = old {
            crate::host::retire(old);
        }
        *kept = Some((resets, made.clone()));
        Ok(made)
    }
}

#[derive(Default)]
struct Past {
    textures: Option<Arc<Textures>>,
    /// Which of the pairs the next frame writes.
    turn: usize,
    /// The frame before; none: nothing is known of one.
    was: Option<Before>,
}

/// What is kept of a frame for the next one.
#[derive(Clone, Copy)]
struct Before {
    jitter: [f32; 2],
    drawn: [u32; 2],
    shown: [u32; 2],
    /// The title's camera, if it is known.
    view: Option<View>,
}

/// The layer's side of a context the title made.
pub(crate) struct Context {
    max_drawn: [u32; 2],
    max_shown: [u32; 2],
    inverted: bool,
    past: Mutex<Past>,
}

pub(crate) fn create(max_drawn: [u32; 2], max_shown: [u32; 2], inverted: bool) -> Context {
    // (The programs are made here, while the title waits for its new sizes, and not in the first frame.)
    if let Some(host) = crate::host::host() {
        let _ = programs(&host.device);
    }
    Context { max_drawn, max_shown, inverted, past: Mutex::default() }
}

/// The format the title's texture is read in, by its own.
pub(crate) fn read_as(format: DXGI_FORMAT) -> DXGI_FORMAT {
    match format {
        DXGI_FORMAT_R32_TYPELESS | DXGI_FORMAT_D32_FLOAT => DXGI_FORMAT_R32_FLOAT,
        DXGI_FORMAT_R32G8X24_TYPELESS | DXGI_FORMAT_D32_FLOAT_S8X24_UINT => DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS,
        DXGI_FORMAT_R24G8_TYPELESS | DXGI_FORMAT_D24_UNORM_S8_UINT => DXGI_FORMAT_R24_UNORM_X8_TYPELESS,
        DXGI_FORMAT_R16_TYPELESS | DXGI_FORMAT_D16_UNORM => DXGI_FORMAT_R16_UNORM,
        DXGI_FORMAT_R32G32B32A32_TYPELESS => DXGI_FORMAT_R32G32B32A32_FLOAT,
        DXGI_FORMAT_R32G32_TYPELESS => DXGI_FORMAT_R32G32_FLOAT,
        DXGI_FORMAT_R16G16B16A16_TYPELESS => DXGI_FORMAT_R16G16B16A16_FLOAT,
        DXGI_FORMAT_R16G16_TYPELESS => DXGI_FORMAT_R16G16_FLOAT,
        DXGI_FORMAT_R10G10B10A2_TYPELESS => DXGI_FORMAT_R10G10B10A2_UNORM,
        DXGI_FORMAT_R8G8B8A8_TYPELESS => DXGI_FORMAT_R8G8B8A8_UNORM,
        DXGI_FORMAT_B8G8R8A8_TYPELESS => DXGI_FORMAT_B8G8R8A8_UNORM,
        DXGI_FORMAT_B8G8R8X8_TYPELESS => DXGI_FORMAT_B8G8R8X8_UNORM,
        DXGI_FORMAT_R8G8_TYPELESS => DXGI_FORMAT_R8G8_UNORM,
        DXGI_FORMAT_R8_TYPELESS => DXGI_FORMAT_R8_UNORM,
        other => other,
    }
}

pub(crate) fn read_view(format: DXGI_FORMAT) -> D3D12_SHADER_RESOURCE_VIEW_DESC {
    D3D12_SHADER_RESOURCE_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
        Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
        Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 {
            Texture2D: D3D12_TEX2D_SRV { MostDetailedMip: 0, MipLevels: 1, ..Default::default() },
        },
    }
}

pub(crate) fn written_view(format: DXGI_FORMAT) -> D3D12_UNORDERED_ACCESS_VIEW_DESC {
    D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV { MipSlice: 0, PlaneSlice: 0 } },
    }
}

/// `ffxDispatch` on a context of ours: the programs recorded into the title's host list where the dispatch stands.
pub(crate) fn dispatch(ctx: &Context, title: &DispatchUpscale, flags: u32, title_list: This) -> u32 {
    let _zone = larp_tracy::zone!("upscaler: light");
    let Some(host) = crate::host::host() else { return ffx::ERROR };
    let Some(programs) = programs(&host.device) else { return ffx::ERROR };
    let fits = |size: [u32; 2], most: [u32; 2]| size[0] > 0 && size[1] > 0 && size[0] <= most[0] && size[1] <= most[1];
    if !ctx.inverted || !fits(title.render, ctx.max_drawn) || !fits(title.upscale, ctx.max_shown) {
        skipped(&format!(
            "asked for {:?} to {:?} on a context of {:?} to {:?}, depth inverted {}",
            title.render, title.upscale, ctx.max_drawn, ctx.max_shown, ctx.inverted
        ));
        return ffx::ERROR;
    }
    let mut code = ffx::ERROR;
    let mut ran = false;
    let mut anew = false;
    crate::list::with_state(title_list, |list, state| {
        ran = true;
        crate::fsr::with_resources(list, title, |resources, _| {
            let [Some(colour), Some(depth), Some(vectors), _, reactive, veil, Some(out)] = *resources else {
                skipped("a resource the title named has no host copy");
                return;
            };
            let mut past = ctx.past.lock().unwrap_or_else(PoisonError::into_inner);
            let textures = match &past.textures {
                Some(textures) => textures.clone(),
                // SAFETY: a plain query of a live texture.
                None if !crate::sharpen::usable(&host.device, read_as(unsafe { out.GetDesc() }.Format)) => {
                    // SAFETY: as above.
                    give_up(format!("the output's format {} cannot be written", unsafe { out.GetDesc() }.Format.0));
                    return;
                }
                None => match Textures::for_context(&host.device, ctx.max_drawn, ctx.max_shown) {
                    Ok(textures) => {
                        MADE.fetch_add(1, Relaxed);
                        tracing::info!(
                            drawn = format_args!("{}x{}", ctx.max_drawn[0], ctx.max_drawn[1]),
                            shown = format_args!("{}x{}", ctx.max_shown[0], ctx.max_shown[1]),
                            mb = bytes(ctx.max_drawn, ctx.max_shown) >> 20,
                            // SAFETY: plain queries of live textures.
                            formats = ?unsafe { [colour, depth, vectors, out].map(|t| t.GetDesc().Format.0) },
                            "the light upscaler: its textures are made"
                        );
                        past.textures.insert(textures).clone()
                    }
                    Err(e) => {
                        give_up(format!("its textures were not made ({e})"));
                        return;
                    }
                },
            };
            let now = past.turn;
            past.turn = 1 - now;
            let camera = crate::dlssfg::camera_now();
            anew = crate::cuts::anew(title.reset != 0, camera.as_ref());
            let view = camera.and_then(|camera| View::new(&camera, title.planes, title.fov, ctx.inverted));
            let known = past.was.replace(Before { jitter: title.jitter, drawn: title.render, shown: title.upscale, view });
            drop(past);
            let known = known.filter(|was| !anew && KEEPS.on() && was.drawn == title.render && was.shown == title.upscale);
            let jitter_was = known.map_or(title.jitter, |was| was.jitter);
            let to_was = view.zip(known.and_then(|was| was.view)).map(|(now, was)| now.picture_to_picture_of(&was));
            let frame = u64::from(programs.next.fetch_add(1, Relaxed));
            let sharpness = crate::sharpen::strength();
            let given = given(title, jitter_was, known.is_none(), textures.drawn, textures.shown, sharpness, frame, to_was);
            let slot = frame as u32 % RING * 2 * TABLE;
            let at = |place: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: programs.cpu + ((slot + place) * programs.step) as usize };
            let read = |place: u32, texture: Option<&ID3D12Resource>, or: DXGI_FORMAT| {
                // SAFETY: a live texture (or none, with a format of its own); a slot of our heap.
                unsafe {
                    let view = read_view(texture.map_or(or, |t| read_as(t.GetDesc().Format)));
                    host.device.CreateShaderResourceView(texture, Some(&view), at(place));
                }
                crate::shows::wrote(at(place), texture, "as the light upscaler reads it");
            };
            let write = |place: u32, texture: Option<&ID3D12Resource>, or: DXGI_FORMAT| {
                // SAFETY: as above.
                unsafe {
                    let view = written_view(texture.map_or(or, |t| read_as(t.GetDesc().Format)));
                    host.device.CreateUnorderedAccessView(texture, None::<&ID3D12Resource>, Some(&view), at(place));
                }
                crate::shows::wrote(at(place), texture, "as the light upscaler writes it");
            };
            let was = 1 - now;
            // The first program's.
            read(0, Some(colour), COLOUR);
            read(1, Some(depth), DEPTH);
            read(2, Some(vectors), DXGI_FORMAT_R16G16_FLOAT);
            read(3, reactive, DXGI_FORMAT_R8_UNORM);
            read(4, Some(&textures.depth[was]), DEPTH);
            read(5, Some(&textures.middle[was]), COLOUR);
            read(6, veil, DXGI_FORMAT_R8_UNORM);
            write(READ, Some(&textures.middle[now]), COLOUR);
            write(READ + 1, Some(&textures.moved), COLOUR);
            write(READ + 2, Some(&textures.depth[now]), DEPTH);
            write(READ + 3, Some(&textures.worked), COLOUR);
            // The second's.
            read(TABLE, Some(colour), COLOUR);
            read(TABLE + 1, Some(&textures.middle[now]), COLOUR);
            read(TABLE + 2, Some(&textures.moved), COLOUR);
            read(TABLE + 3, Some(&textures.past[was]), COLOUR);
            read(TABLE + 4, Some(&textures.worked), COLOUR);
            for place in 5..READ {
                read(TABLE + place, None, COLOUR);
            }
            write(TABLE + READ, Some(&textures.past[now]), COLOUR);
            write(TABLE + READ + 1, Some(out), COLOUR);
            write(TABLE + READ + 2, None, COLOUR);
            write(TABLE + READ + 3, None, COLOUR);
            let turn = |texture: &ID3D12Resource| around(texture, [0; 6], LAYOUT_UNORDERED_ACCESS, ACCESS_SHADER_RESOURCE);
            let [depth_read, depth_back] = turn(&textures.depth[was]);
            let [past_read, past_back] = turn(&textures.past[was]);
            let [old_read, old_back] = turn(&textures.middle[was]);
            let [middle_read, middle_back] = turn(&textures.middle[now]);
            let [moved_read, moved_back] = turn(&textures.moved);
            let [worked_read, worked_back] = turn(&textures.worked);
            let all = programs.all(&host.device);
            let [drawn, last] = if WORKED.on() { [&all[1], &all[2]] } else { [&all[3], &all[4]] };
            let light = &textures.light;
            let (measured, bound) = (D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_VERTEX_AND_CONSTANT_BUFFER);
            let l = &list.list;
            let table = |of: u32| D3D12_GPU_DESCRIPTOR_HANDLE { ptr: programs.gpu + u64::from((slot + of * TABLE) * programs.step) };
            let groups = |size: [u32; 2]| (size[0].div_ceil(8), size[1].div_ceil(8));
            // SAFETY: an open list; our heap, root signature and programs live for the process, our textures as long as the
            // list holds them, the title's through its frame.
            unsafe {
                crate::cardzones::own(list, "layer: upscaler (TENSOR), as drawn");
                record_textures(l, &[depth_read, past_read, old_read]);
                l.SetDescriptorHeaps(&[Some(programs.views.clone())]);
                l.SetComputeRootSignature(&programs.root);
                l.SetComputeRoot32BitConstants(0, CONSTANTS, (&raw const given).cast(), 0);
                l.SetPipelineState(&all[0]);
                l.SetComputeRootDescriptorTable(1, table(0));
                l.SetComputeRootUnorderedAccessView(2, light.GetGPUVirtualAddress());
                l.Dispatch(1, 1, 1);
                l.ResourceBarrier(&[turned(light, measured, bound)]);
                l.SetPipelineState(drawn);
                l.SetComputeRootConstantBufferView(3, light.GetGPUVirtualAddress());
                let (x, y) = groups(title.render);
                l.Dispatch(x, y, 1);
                crate::cardzones::own(list, "layer: upscaler (TENSOR), as shown");
                record_textures(l, &[middle_read, moved_read, worked_read]);
                l.SetPipelineState(last);
                l.SetComputeRootDescriptorTable(1, table(1));
                let (x, y) = groups(title.upscale);
                l.Dispatch(x, y, 1);
                record_textures(l, &[depth_back, past_back, old_back, middle_back, moved_back, worked_back]);
                l.ResourceBarrier(&[turned(light, bound, measured)]);
            }
            for program in &all {
                list.keep(program);
            }
            list.hold(Box::new(textures));
            code = ffx::OK;
        });
        if code != ffx::OK {
            return;
        }
        state.after_foreign(list);
        EVALUATED.fetch_add(1, Relaxed);
        crate::fsr::tell_frame_generation(list, title_list, title, flags, Some(anew));
    });
    if !ran {
        skipped("the list the title named has no host list");
    }
    code
}

fn skipped(why: &str) {
    SKIPPED.fetch_add(1, Relaxed);
    static SAID: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
    if !SAID.swap(true, Relaxed) {
        tracing::warn!("the light upscaler: a dispatch recorded nothing, the output keeps what it had: {why} (said once; counted)");
    }
}

/// The report's line (diagnostics builds).
#[cfg(feature = "diagnostics")]
pub(crate) fn report(frames: f64) -> String {
    format!(
        "TENSOR {:.2} dispatched, {:.2} with nothing recorded; since the start its textures were made {} times",
        EVALUATED.swap(0, Relaxed) as f64 / frames,
        SKIPPED.swap(0, Relaxed) as f64 / frames,
        MADE.load(Relaxed),
    )
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// (Of `crate::recycle`'s test on the card.) A context after a frame reset has the last one's textures of the size that
    /// stayed; two between which none was share nothing, nor do two with another way of upscaling between them.
    pub(crate) fn contexts_share(device: &ID3D12Device) {
        let make = |drawn| Textures::for_context(device, drawn, [1920, 1080]).expect("textures");
        let (large, small) = ([1120, 624], [960, 544]);
        let one = make(large);
        leaves(true);
        let two = make(small);
        assert!(one.past == two.past && one.light == two.light && one.moved != two.moved && one.depth != two.depth);
        let beside = make(small);
        assert!(beside.past[0] != two.past[0] && beside.depth[0] != two.depth[0]);
        leaves(true);
        let again = make(small);
        assert!(again.past == beside.past && again.moved == beside.moved && again.middle == beside.middle);
        leaves(false);
        assert!(make(small).past[0] != again.past[0]);
    }

    #[test]
    fn the_programs_compile() {
        for (pass, worked) in [(0, true), (1, true), (2, true), (1, false), (2, false)] {
            let code = compile(SOURCE, pass, worked).unwrap_or_else(|e| panic!("program {pass}: {e}"));
            assert!(code.len() > 1000, "program {pass}: {} bytes", code.len());
        }
    }

    fn asked(render: [u32; 2], jitter: [f32; 2]) -> DispatchUpscale {
        // SAFETY: plain values and null pointers.
        let mut title: DispatchUpscale = unsafe { std::mem::zeroed() };
        title.render = render;
        title.upscale = [1920, 1080];
        title.jitter = jitter;
        title.vectors_scale = [1.0, 0.0];
        title
    }

    #[test]
    fn the_constants_follow_the_sizes_and_the_frame_before() {
        let now = given(&asked([960, 544], [0.25, -0.5]), [0.125, 0.0], false, [960, 544], [1920, 1080], 0.3, 7, None);
        assert_eq!((now.drawn, now.shown, now.fresh), ([960, 544], [1920, 1080], 0));
        assert_eq!((now.jitter, now.jitter_was), ([0.25, -0.5], [0.125, 0.0]));
        assert_eq!((now.to_drawn[0], now.to_shown[0]), (0.5, 2.0));
        assert!((now.to_shown[1] * now.to_drawn[1] - 1.0).abs() < 1e-6);
        // A scale the title leaves at nothing counts as one.
        assert_eq!(now.vectors, [1.0, 1.0]);
        assert_eq!(now.texel_drawn, [1.0 / 960.0, 1.0 / 544.0]);
        // A pixel shown away, half a pixel drawn, a sample's word is a tenth.
        let word = (-now.narrow * 0.25).exp2();
        assert!((0.095..0.11).contains(&word), "{word}");
        // Of four pixels shown to one drawn each is told a third of a sample a frame.
        assert!((0.33..0.36).contains(&now.usual), "{}", now.usual);
        assert!((0.0..1.0).contains(&now.grain));
        assert_eq!((now.camera, now.to_was), (0, [[0.0; 4]; 4]));
    }

    #[test]
    fn the_way_of_the_camera_is_told_where_it_is_known() {
        let way = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.25, 0.0, 1.0, 0.0], [0.0, 0.5, 0.0, 1.0]];
        let title = asked([960, 544], [0.0; 2]);
        let now = given(&title, [0.0; 2], false, [960, 544], [1920, 1080], 0.3, 7, Some(way));
        assert_eq!((now.camera, now.to_was), (1, way));
    }

    #[test]
    fn it_takes_half_of_what_fsr_4_does() {
        assert_eq!(bytes([1120, 624], [1920, 1080]) >> 20, 55);
        assert_eq!(bytes([640, 368], [1920, 1080]) >> 20, 39);
    }

    #[test]
    fn the_nearest_plane_is_found_whichever_comes_first() {
        assert_eq!(near_plane([0.1, 10_000.0]), 0.1);
        assert_eq!(near_plane([f32::MAX, 0.1]), 0.1);
        assert_eq!(near_plane([f32::INFINITY, 0.2]), 0.2);
        assert_eq!(near_plane([0.0, 0.0]), NEAREST);
        assert_eq!(near_plane([f32::NAN, 5000.0]), NEAREST);
    }
}
