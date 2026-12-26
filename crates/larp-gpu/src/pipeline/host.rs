//! Host pipelines for title pipelines (decision 0007, step 3): the
//! title's graphics state with the translated shaders, under a root
//! signature of our own that the translated shaders' bindings define
//! (`larp_shader::emit`): per stage one block of root constants for the
//! user data, root views for the title's root views, static samplers for
//! the immediate samplers, and directly indexed heaps.

use std::borrow::Cow;
use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock, RwLock};

use larp_shader::emit::{ROOT_CBV_SPACE, SAMPLER_SPACE, USER_DATA_SPACE};
use windows::Win32::Graphics::Direct3D::ID3DBlob;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::{Interface, PCSTR};

use super::{Shader, Translated};
use crate::host::host;

/// A stream's graphics state, owned (the title's stream lives only for the
/// creation call). Subobjects the stream leaves out keep D3D12's defaults.
pub(crate) struct GraphicsState {
    blend: D3D12_BLEND_DESC,
    sample_mask: u32,
    rasterizer: D3D12_RASTERIZER_DESC,
    depth: D3D12_DEPTH_STENCIL_DESC,
    depth_bounds: bool,
    /// Input elements, their names pointing into `names`.
    inputs: Vec<D3D12_INPUT_ELEMENT_DESC>,
    names: Vec<CString>,
    strip_cut: D3D12_INDEX_BUFFER_STRIP_CUT_VALUE,
    pub(crate) topology: D3D12_PRIMITIVE_TOPOLOGY_TYPE,
    pub(crate) targets: D3D12_RT_FORMAT_ARRAY,
    depth_format: DXGI_FORMAT,
    samples: DXGI_SAMPLE_DESC,
    described: OnceLock<String>,
}

// SAFETY: plain values; the input elements' names point into the state's own `names`, which nothing changes once the
// state is shared (`read` takes it whole).
unsafe impl Send for GraphicsState {}
// SAFETY: as above.
unsafe impl Sync for GraphicsState {}

/// TENSOR: pipelines of the same graphics state hold one between them, with its text (`LARP_SHARED_STATES=0`: each its
/// own). A start lists a hundred thousand pipelines and each kept some kilobytes of it for the whole run.
static SHARED_STATES: crate::live::Live = crate::live::Live::new("LARP_SHARED_STATES", true);

/// The states shared so far, by the hash of their text, which holds everything a state does
/// ([`GraphicsState::describe`]) and is what tells two pipelines apart (`super::make::key_of`).
static STATES: std::sync::Mutex<Option<std::collections::HashMap<[u8; 32], Arc<GraphicsState>>>> =
    std::sync::Mutex::new(None);

/// For the memory line: pipelines given a state, and the different ones that are shared.
pub(crate) static STATES_GIVEN: [std::sync::atomic::AtomicU64; 2] = [const { std::sync::atomic::AtomicU64::new(0) }; 2];

/// `state`, or the one like it that another pipeline holds already.
pub(super) fn shared_state(state: Box<GraphicsState>) -> Arc<GraphicsState> {
    use std::sync::atomic::Ordering::Relaxed;
    STATES_GIVEN[0].fetch_add(1, Relaxed);
    if !SHARED_STATES.on() {
        return Arc::from(state);
    }
    let text = *blake3::hash(state.describe().as_bytes()).as_bytes();
    let mut states = STATES.lock().unwrap_or_else(|e| e.into_inner());
    let one = states.get_or_insert_default().entry(text).or_insert_with(|| {
        STATES_GIVEN[1].fetch_add(1, Relaxed);
        Arc::from(state)
    });
    Arc::clone(one)
}

impl Default for GraphicsState {
    fn default() -> Self {
        let target = D3D12_RENDER_TARGET_BLEND_DESC {
            SrcBlend: D3D12_BLEND_ONE,
            DestBlend: D3D12_BLEND_ZERO,
            BlendOp: D3D12_BLEND_OP_ADD,
            SrcBlendAlpha: D3D12_BLEND_ONE,
            DestBlendAlpha: D3D12_BLEND_ZERO,
            BlendOpAlpha: D3D12_BLEND_OP_ADD,
            LogicOp: D3D12_LOGIC_OP_NOOP,
            RenderTargetWriteMask: D3D12_COLOR_WRITE_ENABLE_ALL.0 as u8,
            ..Default::default()
        };
        let keep = D3D12_DEPTH_STENCILOP_DESC {
            StencilFailOp: D3D12_STENCIL_OP_KEEP,
            StencilDepthFailOp: D3D12_STENCIL_OP_KEEP,
            StencilPassOp: D3D12_STENCIL_OP_KEEP,
            StencilFunc: D3D12_COMPARISON_FUNC_ALWAYS,
        };
        GraphicsState {
            blend: D3D12_BLEND_DESC {
                RenderTarget: [target; 8],
                ..Default::default()
            },
            sample_mask: u32::MAX,
            rasterizer: D3D12_RASTERIZER_DESC {
                FillMode: D3D12_FILL_MODE_SOLID,
                CullMode: D3D12_CULL_MODE_BACK,
                DepthClipEnable: true.into(),
                ..Default::default()
            },
            depth: D3D12_DEPTH_STENCIL_DESC {
                DepthEnable: true.into(),
                DepthWriteMask: D3D12_DEPTH_WRITE_MASK_ALL,
                DepthFunc: D3D12_COMPARISON_FUNC_LESS,
                StencilReadMask: 0xff,
                StencilWriteMask: 0xff,
                FrontFace: keep,
                BackFace: keep,
                ..Default::default()
            },
            depth_bounds: false,
            inputs: Vec::new(),
            names: Vec::new(),
            strip_cut: D3D12_INDEX_BUFFER_STRIP_CUT_VALUE_DISABLED,
            topology: D3D12_PRIMITIVE_TOPOLOGY_TYPE_UNDEFINED,
            targets: D3D12_RT_FORMAT_ARRAY::default(),
            depth_format: DXGI_FORMAT_UNKNOWN,
            samples: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            described: OnceLock::new(),
        }
    }
}

impl GraphicsState {
    /// Whether this pipeline draws depth-tested color world geometry that is
    /// safe to compile asynchronously on background workers while skipping
    /// draws for 1–2 frames. Depth-only passes (`NumRenderTargets == 0`, e.g.
    /// static shadow-cache cascades and shadow maps) stay synchronous so the
    /// shadow cache never commits with dropped casters for the first 15–30 s
    /// of play; fullscreen lighting, post-processing, and UI also stay
    /// synchronous.
    pub(crate) fn is_depth_tested_geometry(&self) -> bool {
        self.depth.DepthEnable.as_bool()
            && self.depth_format != DXGI_FORMAT_UNKNOWN
            && self.targets.NumRenderTargets > 0
    }

    /// TENSOR: whether it draws the console's rectangles by their depth, which no
    /// thing of the world is made of: the title's tiled lighting, one draw for
    /// each class of material (hair, eyes, skin), whose tiles have the depth
    /// that says the class.
    pub(crate) fn paints_tiles(&self) -> bool {
        self.topology.0 == RECTANGLES && self.is_depth_tested_geometry()
    }
}

/// Integer render target formats: D3D12 cannot blend into them.
fn integer_format(f: DXGI_FORMAT) -> bool {
    matches!(
        f,
        DXGI_FORMAT_R32G32B32A32_UINT
            | DXGI_FORMAT_R32G32B32A32_SINT
            | DXGI_FORMAT_R32G32B32_UINT
            | DXGI_FORMAT_R32G32B32_SINT
            | DXGI_FORMAT_R16G16B16A16_UINT
            | DXGI_FORMAT_R16G16B16A16_SINT
            | DXGI_FORMAT_R32G32_UINT
            | DXGI_FORMAT_R32G32_SINT
            | DXGI_FORMAT_R10G10B10A2_UINT
            | DXGI_FORMAT_R8G8B8A8_UINT
            | DXGI_FORMAT_R8G8B8A8_SINT
            | DXGI_FORMAT_R16G16_UINT
            | DXGI_FORMAT_R16G16_SINT
            | DXGI_FORMAT_R32_UINT
            | DXGI_FORMAT_R32_SINT
            | DXGI_FORMAT_R8G8_UINT
            | DXGI_FORMAT_R8G8_SINT
            | DXGI_FORMAT_R16_UINT
            | DXGI_FORMAT_R16_SINT
            | DXGI_FORMAT_R8_UINT
            | DXGI_FORMAT_R8_SINT
    )
}

/// The title's blend state as the host takes it: blending off on integer
/// render targets. The console ignores blending there, and titles leave it
/// on (the world sets it on an `R8_UINT` target), but D3D12 does not allow
/// it: vkd3d-proton refuses such a pipeline with `E_INVALIDARG` ("using
/// integer format is not supported"), and its draws are lost. With one
/// description for every target, each target gets its own copy so the
/// others keep theirs.
fn host_blend(blend: &D3D12_BLEND_DESC, targets: &D3D12_RT_FORMAT_ARRAY) -> D3D12_BLEND_DESC {
    let count = (targets.NumRenderTargets as usize).min(8);
    let per_target = blend.IndependentBlendEnable.as_bool();
    let blends = |i: usize| {
        blend.RenderTarget[if per_target { i } else { 0 }]
            .BlendEnable
            .as_bool()
    };
    let mut host = *blend;
    if (0..count).any(|i| integer_format(targets.RTFormats[i]) && blends(i)) {
        if !per_target {
            host.IndependentBlendEnable = true.into();
            host.RenderTarget = [blend.RenderTarget[0]; 8];
        }
        for i in 0..count {
            if integer_format(targets.RTFormats[i]) {
                host.RenderTarget[i].BlendEnable = false.into();
            }
        }
    } else if count == 1 && per_target && dual_source(&host.RenderTarget[0]) {
        // Both pixel outputs feed RT0. With independent blending on, D3D12
        // can reject the PSO if even an unused target still enables blending.
        for target in &mut host.RenderTarget[1..] {
            target.BlendEnable = false.into();
        }
    }
    host
}

fn dual_source(t: &D3D12_RENDER_TARGET_BLEND_DESC) -> bool {
    t.BlendEnable.as_bool()
        && [t.SrcBlend, t.DestBlend, t.SrcBlendAlpha, t.DestBlendAlpha]
            .into_iter()
            .any(|factor| {
                matches!(
                    factor,
                    D3D12_BLEND_SRC1_COLOR
                        | D3D12_BLEND_INV_SRC1_COLOR
                        | D3D12_BLEND_SRC1_ALPHA
                        | D3D12_BLEND_INV_SRC1_ALPHA
                )
            })
}

impl GraphicsState {
    /// Takes in one subobject of a stream: its type, then its data at +4
    /// (+8 for those holding pointers). Whether it took anything from it.
    ///
    /// # Safety
    /// `at` points at a whole subobject of type `kind`.
    pub(crate) unsafe fn read(&mut self, kind: u32, at: *const u8) -> bool {
        // Invalidate before reading or returning early so a caller's failed
        // or partial update can never leave a stale cached description.
        self.described.take();
        // SAFETY: the caller passes a whole subobject.
        unsafe {
            let data = at.add(4);
            match kind {
                8 => self.blend = data.cast::<D3D12_BLEND_DESC>().read_unaligned(),
                9 => self.sample_mask = data.cast::<u32>().read_unaligned(),
                10 => self.rasterizer = data.cast::<D3D12_RASTERIZER_DESC>().read_unaligned(),
                11 => {
                    self.depth = data.cast::<D3D12_DEPTH_STENCIL_DESC>().read_unaligned();
                    self.depth_bounds = false;
                }
                21 => {
                    let d = data.cast::<D3D12_DEPTH_STENCIL_DESC1>().read_unaligned();
                    self.depth_bounds = d.DepthBoundsTestEnable.as_bool();
                    self.depth = D3D12_DEPTH_STENCIL_DESC {
                        DepthEnable: d.DepthEnable,
                        DepthWriteMask: d.DepthWriteMask,
                        DepthFunc: d.DepthFunc,
                        StencilEnable: d.StencilEnable,
                        StencilReadMask: d.StencilReadMask,
                        StencilWriteMask: d.StencilWriteMask,
                        FrontFace: d.FrontFace,
                        BackFace: d.BackFace,
                    };
                }
                12 => {
                    let layout = at.add(8).cast::<D3D12_INPUT_LAYOUT_DESC>().read_unaligned();
                    if layout.pInputElementDescs.is_null() {
                        return false;
                    }
                    let elements = std::slice::from_raw_parts(
                        layout.pInputElementDescs,
                        layout.NumElements as usize,
                    );
                    self.names = elements
                        .iter()
                        .map(|e| CStr::from_ptr(e.SemanticName.0.cast()).to_owned())
                        .collect();
                    self.inputs = elements
                        .iter()
                        .zip(&self.names)
                        .map(|(e, name)| D3D12_INPUT_ELEMENT_DESC {
                            SemanticName: PCSTR(name.as_ptr().cast()),
                            Format: DXGI_FORMAT(
                                crate::resource::pc_format(e.Format.0 as u32) as i32
                            ),
                            ..*e
                        })
                        .collect();
                }
                13 => {
                    self.strip_cut =
                        D3D12_INDEX_BUFFER_STRIP_CUT_VALUE(data.cast::<i32>().read_unaligned())
                }
                14 => {
                    self.topology =
                        D3D12_PRIMITIVE_TOPOLOGY_TYPE(data.cast::<i32>().read_unaligned())
                }
                15 => {
                    self.targets = data.cast::<D3D12_RT_FORMAT_ARRAY>().read_unaligned();
                    for f in &mut self.targets.RTFormats {
                        f.0 = crate::resource::target_format(crate::resource::pc_format(
                            f.0 as u32,
                        )) as i32;
                    }
                }
                16 => {
                    let f = data.cast::<u32>().read_unaligned();
                    self.depth_format = DXGI_FORMAT(crate::resource::pc_format(f) as i32);
                }
                17 => self.samples = data.cast::<DXGI_SAMPLE_DESC>().read_unaligned(),
                _ => return false,
            }
        }
        true
    }

    /// Everything the state holds, as text: part of a pipeline's name in
    /// its blob on disk and of the key a title pipeline has across runs.
    /// Cached across calls for the current state.
    pub(crate) fn describe(&self) -> &str {
        self.described.get_or_init(|| self.format_description())
    }

    fn format_description(&self) -> String {
        use std::fmt::Write as _;
        let mut out = String::with_capacity(512);
        let bounds = if self.depth_bounds { " depth-bounds" } else { "" };
        let _ = write!(
            out,
            "{:?} {} {:?} {:?}{bounds} [",
            self.blend, self.sample_mask, self.rasterizer, self.depth,
        );
        let mut input = String::with_capacity(64);
        for (i, (e, name)) in self.inputs.iter().zip(&self.names).enumerate() {
            if i > 0 {
                out.push_str(", ");
            }
            input.clear();
            let _ = write!(
                input,
                "{name:?} {} {} {} {} {} {}",
                e.SemanticIndex, e.Format.0, e.InputSlot, e.AlignedByteOffset, e.InputSlotClass.0, e.InstanceDataStepRate
            );
            let _ = write!(out, "{input:?}");
        }
        let _ = write!(
            out,
            "] {} {} {:?} {} {:?}",
            self.strip_cut.0, self.topology.0, self.targets, self.depth_format.0, self.samples
        );
        out
    }

    #[cfg(test)]
    fn describe_legacy(&self) -> String {
        let inputs: Vec<String> = self
            .inputs
            .iter()
            .zip(&self.names)
            .map(|(e, name)| {
                format!(
                    "{name:?} {} {} {} {} {} {}",
                    e.SemanticIndex, e.Format.0, e.InputSlot, e.AlignedByteOffset, e.InputSlotClass.0, e.InstanceDataStepRate
                )
            })
            .collect();
        let bounds = if self.depth_bounds {
            " depth-bounds"
        } else {
            ""
        };
        format!(
            "{:?} {} {:?} {:?}{bounds} {inputs:?} {} {} {:?} {} {:?}",
            self.blend,
            self.sample_mask,
            self.rasterizer,
            self.depth,
            self.strip_cut.0,
            self.topology.0,
            self.targets,
            self.depth_format.0,
            self.samples
        )
    }

    /// The targets it draws to, as text: their formats and the depth
    /// format (`make::listed`'s choice of quad mask variants).
    pub(crate) fn target_set(&self) -> String {
        format!("{:?} {}", self.targets, self.depth_format.0)
    }

    fn depth1(&self) -> D3D12_DEPTH_STENCIL_DESC1 {
        let d = &self.depth;
        D3D12_DEPTH_STENCIL_DESC1 {
            DepthEnable: d.DepthEnable,
            DepthWriteMask: d.DepthWriteMask,
            DepthFunc: d.DepthFunc,
            StencilEnable: d.StencilEnable,
            StencilReadMask: d.StencilReadMask,
            StencilWriteMask: d.StencilWriteMask,
            FrontFace: d.FrontFace,
            BackFace: d.BackFace,
            DepthBoundsTestEnable: self.depth_bounds.into(),
        }
    }

    /// The vertex buffer slots the input layout reads.
    fn slots(&self) -> u32 {
        self.inputs
            .iter()
            .fold(0, |m, e| m | 1 << e.InputSlot.min(31))
    }

    /// The input elements with their byte offsets worked out.
    fn elements(&self) -> Vec<Input> {
        let mut next = [0u32; 32];
        self.inputs
            .iter()
            .map(|e| {
                let slot = e.InputSlot.min(31) as usize;
                let format = e.Format.0 as u32;
                let offset = if e.AlignedByteOffset == D3D12_APPEND_ALIGNED_ELEMENT {
                    next[slot]
                } else {
                    e.AlignedByteOffset
                };
                let bytes = crate::resource::element(format).map_or(0, |(b, _)| b as u32);
                next[slot] = offset + bytes;
                Input {
                    slot: slot as u32,
                    offset,
                    format,
                    per_instance: e.InputSlotClass == D3D12_INPUT_CLASSIFICATION_PER_INSTANCE_DATA,
                }
            })
            .collect()
    }
}

/// One input element: vertex buffer slot, byte offset, format.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Input {
    pub(crate) slot: u32,
    pub(crate) offset: u32,
    pub(crate) format: u32,
    pub(crate) per_instance: bool,
}

/// Groups per-vertex inputs by slot in layout order. D3D12 input layouts
/// have at most 32 elements, so both endpoints fit in a byte.
fn input_layout(mut inputs: Vec<Input>) -> (Arc<[Input]>, [(u8, u8); 32]) {
    inputs.retain(|input| !input.per_instance);
    inputs.sort_by_key(|input| input.slot);
    let mut ranges = [(0, 0); 32];
    let mut cursor = 0;
    for (slot, range) in ranges.iter_mut().enumerate() {
        let start = cursor;
        while cursor < inputs.len() && inputs[cursor].slot == slot as u32 {
            cursor += 1;
        }
        *range = (start as u8, cursor as u8);
    }
    (inputs.into(), ranges)
}

/// The console's own primitive topology types.
const RECTANGLES: i32 = 19;
const QUADS: i32 = 32;

/// How a `RECTANGLES` (`TOPO(19)`) pipeline turns each 3-vertex console
/// rectangle into two triangles on the host.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum RectMode {
    /// Not a rectangle pipeline, or falls back to CPU vertex-buffer expansion.
    None,
    /// Completed in a host geometry stage (`larp_shader::emit::rect_list_gs`):
    /// draws go out as 3 vertices per rectangle.
    GeometryShader,
    /// Completed directly in a zero-GS vertex shader replacement: no GS stage
    /// is attached and `draw` / `indirect` expand counts `3 -> 6` vertices per
    /// rectangle into a native `TRIANGLELIST`.
    ExpandTriangles,
}

/// Vertex shader hashes whose replacement (`shaders/replace/<hash>.vertex.hlsl`)
/// expands each console 3-vertex rectangle into 6 triangle-list vertices without
/// a geometry shader, reading only system values (`SV_VertexID`/`SV_InstanceID`).
/// Sorted for binary search.
const ZERO_GS_RECT_VS: &[&str] = &[
    "1d7b30217b395cd8", // tiled-lighting TOPO(19) VS
    "23f70fe3863757dc", // tiled-lighting TOPO(19) VS
    "25ebc92075b62822", // tiled-lighting TOPO(19) VS
    "72c739b61097456d", // tiled-lighting TOPO(19) VS
    "e732a8b4bea4c0dd", // VS_TileGridDefaultPass (DoF composite)
];

/// Parsed DXBC `ISG1`/`OSG1` signature element for zero-GS compatibility checks.
struct DxbcSigElem<'a> {
    name: &'a [u8],
    index: u32,
    sys_val: u32,
    register: u32,
    mask: u8,
    rw_mask: u8,
}

/// Parses a DXBC `ISG1`/`OSG1` part into its signature elements.
fn parse_dxbc_sig(part: &[u8]) -> Option<Vec<DxbcSigElem<'_>>> {
    let u32_at = |at: usize| -> Option<u32> {
        let bytes: [u8; 4] = part.get(at..at + 4)?.try_into().ok()?;
        Some(u32::from_le_bytes(bytes))
    };
    let count = u32_at(0)? as usize;
    let base = u32_at(4)? as usize;
    let mut out = Vec::with_capacity(count);
    for i in 0..count {
        let at = base.checked_add(32usize.checked_mul(i)?)?;
        let name_at = u32_at(at + 4)? as usize;
        let name = part.get(name_at..)?.split(|&b| b == 0).next()?;
        out.push(DxbcSigElem {
            name,
            index: u32_at(at + 8)?,
            sys_val: u32_at(at + 12)?,
            register: u32_at(at + 20)?,
            mask: *part.get(at + 24)?,
            rw_mask: *part.get(at + 25)?,
        });
    }
    Some(out)
}

/// TENSOR: what a pipeline's pixel program reads of its mesh program's vertex outputs ([`outputs_read`]).
#[derive(Debug, Default, PartialEq, Eq)]
struct OutputsRead {
    /// The components read of those stored.
    read: Vec<larp_shader::emit::ReadOutput>,
    /// The number of those stored and not read.
    unread: u32,
    /// The number of those read and not stored.
    unstored: u32,
}

/// TENSOR: what a pipeline's pixel program (`pixel`, its host code; none: the pipeline has no such stage,
/// and nothing is read) reads of the vertex outputs its mesh program (`mesh`) stores, system values
/// aside. `None` where the two do not fit as expected.
fn outputs_read(mesh: &[u8], pixel: Option<&[u8]>) -> Option<OutputsRead> {
    use larp_shader::{Container, FourCC};
    let mesh = Container::parse(mesh).ok()?;
    let outputs = parse_dxbc_sig(mesh.part(FourCC::OSG1)?.data)?;
    let pixel = match pixel {
        Some(code) => Some(Container::parse(code).ok()?),
        None => None,
    };
    let inputs = match &pixel {
        Some(pixel) => parse_dxbc_sig(pixel.part(FourCC::ISG1)?.data)?,
        None => Vec::new(),
    };
    let mut found = OutputsRead::default();
    for o in outputs.iter().filter(|o| o.sys_val == 0) {
        // (Of an output the second mask is what is never written; of an input, what is read.)
        let stored = o.mask & !o.rw_mask;
        let mut wanted = 0;
        for i in inputs.iter().filter(|i| i.sys_val == 0 && i.index == o.index && i.name.eq_ignore_ascii_case(o.name)) {
            if i.register != o.register || i.mask & !o.mask != 0 {
                return None;
            }
            wanted |= i.rw_mask;
        }
        found.unread += (stored & !wanted).count_ones();
        found.unstored += (wanted & !stored).count_ones();
        if stored & wanted != 0 {
            let name = std::str::from_utf8(o.name).ok()?.to_owned();
            found.read.push(larp_shader::emit::ReadOutput { name, index: o.index, mask: stored & wanted });
        }
    }
    Some(found)
}

/// TENSOR: whether what the host binds for the translation `whole` serves `less`, the same program without
/// some of its stores: they bind the same, except that too few reads of the title's heap may be left in
/// `less` for the root view of its bytes (`larp_shader::emit::SLOT_RECORDS`). The code of neither counts.
fn bound_by(less: &larp_shader::emit::HostShader, whole: &larp_shader::emit::HostShader) -> bool {
    use larp_shader::emit::{HostShader, SLOT_RECORDS};
    let mut serves = HostShader { dxil: less.dxil.clone(), ..whole.clone() };
    if !less.root_srvs.contains(&SLOT_RECORDS) {
        serves.root_srvs.retain(|&slot| slot != SLOT_RECORDS);
    }
    *less == serves
}

/// TENSOR: the code of mesh program `mesh`, whose translation is `t` with the code `code`, for a pipeline
/// with the pixel program `pixel`: the same without storing the vertex outputs that program never reads
/// (`larp_shader::emit::translate_read_by`). `None` where it reads all, for a replacement, whose own source
/// stores what it stores, for a program no timed run saw at work (`larp_shader::emit::timed`: its pipelines
/// stay those a driver has built), and with `LARP_MESH_STORE_UNREAD=1`.
fn code_read_by(mesh: &Shader, t: &Translated, code: &[u8], pixel: Option<&[u8]>) -> Option<Arc<[u8]>> {
    static STORE_ALL: std::sync::LazyLock<bool> =
        std::sync::LazyLock::new(|| std::env::var("LARP_MESH_STORE_UNREAD").is_ok_and(|v| v.trim() == "1"));
    if t.replaced || *STORE_ALL || !larp_shader::emit::timed(&mesh.container) {
        return None;
    }
    let whole = |why: &str| {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::warn!(hash = %mesh.hash, "mesh outputs: all are stored in a pipeline (said once): {why}"));
        UNREAD[2].fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        None
    };
    let Some(OutputsRead { read, unread, .. }) = outputs_read(code, pixel) else {
        return whole("its pixel program's inputs do not fit them");
    };
    if unread == 0 {
        return None;
    }
    let mut made = match crate::shader_cache::host_shader_read_by(&mesh.container, &read) {
        Ok(made) => made,
        Err(e) => return whole(&e),
    };
    let dxil = std::mem::take(&mut made.dxil);
    // (Its bindings are the translation's: only stores are left out. The pipeline is bound by those.)
    if !bound_by(&made, &t.host) {
        return whole("the translation without the unread ones binds otherwise");
    }
    UNREAD[0].fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    UNREAD[1].fetch_add(u64::from(unread), std::sync::atomic::Ordering::Relaxed);
    Some(Arc::from(dxil))
}

/// TENSOR: how many words of two halves a mesh program that stores `floats` components for each of up to `vertices`
/// vertices needs for one more of its groups to run at a time on a GeForce with 48 KB for them (as a GTX 1650
/// has: a group takes the room of one component more than it stores). From 48 components on one group runs, from 32
/// on two. For three and four the words cost what they brought, and other counts of vertices were not measured.
fn words_wanted(floats: u32, vertices: u32) -> u8 {
    match floats {
        _ if vertices.next_multiple_of(32) != 128 => 0,
        48.. => u8::try_from(floats - 47).unwrap_or(0),
        32..=47 => (floats - 31) as u8,
        _ => 0,
    }
}

/// TENSOR: what to ask the translator for so that mesh program `mesh` stores two halves in a word where pixel program
/// `pixel` can take them apart (their host code; [`larp_shader::emit::ReadOutput::words`]), if fewer components would
/// let more groups run ([`words_wanted`]).
fn halves_to_ask(mesh: &[u8], pixel: &[u8]) -> Option<Vec<larp_shader::emit::ReadOutput>> {
    use larp_shader::emit::ReadOutput;
    use larp_shader::{Container, FourCC};
    let OutputsRead { mut read, unstored: 0, .. } = outputs_read(mesh, Some(pixel))? else { return None };
    let (first, second) = (Container::parse(mesh).ok()?, Container::parse(pixel).ok()?);
    let outputs = parse_dxbc_sig(first.part(FourCC::OSG1)?.data)?;
    let inputs = parse_dxbc_sig(second.part(FourCC::ISG1)?.data)?;
    let of_system: u32 = outputs.iter().filter(|o| o.sys_val != 0).map(|o| o.mask.count_ones()).sum();
    let floats = of_system + read.iter().map(|r| r.mask.count_ones()).sum::<u32>();
    let words = words_wanted(floats, larp_shader::emit::most_vertices(mesh)?);
    if words == 0 {
        return None;
    }
    let plain = larp_shader::emit::plain_inputs(pixel)?;
    let mut halves = Vec::new();
    for r in &read {
        let input = inputs.iter().find(|i| i.sys_val == 0 && i.index == r.index && i.name.eq_ignore_ascii_case(r.name.as_bytes()))?;
        let here = plain.iter().filter(|p| p.0 == input.register).fold(0, |all, p| all | p.1);
        let mask = r.mask & input.mask & here;
        if mask != 0 {
            halves.push(ReadOutput { mask, ..r.clone() }.as_halves());
        }
    }
    if halves.iter().map(|h| h.mask.count_ones()).sum::<u32>() < 2 * u32::from(words) {
        return None;
    }
    let rows = outputs.iter().chain(&inputs).map(|e| e.register).filter(|&r| r != u32::MAX);
    let row = rows.max()? + 1;
    read.extend(halves);
    read.push(ReadOutput::words(row, words));
    Some(read)
}

/// TENSOR: what to ask the translator for so that a pixel program reads what the mesh program made for `ask`
/// ([`halves_to_ask`]) stores in words (`mesh`: its host code). None where it stores none.
fn halves_stored(mesh: &[u8], ask: &[larp_shader::emit::ReadOutput]) -> Option<Vec<larp_shader::emit::ReadOutput>> {
    use larp_shader::emit::{PACKED_INDEX, ReadOutput};
    let container = larp_shader::Container::parse(mesh).ok()?;
    let outputs = parse_dxbc_sig(container.part(larp_shader::FourCC::OSG1)?.data)?;
    let (words, list) = ask.split_last()?;
    let of = |name: &str, index: u32| outputs.iter().find(move |o| o.sys_val == 0 && o.index == index && o.name.eq_ignore_ascii_case(name.as_bytes()));
    of("TEXCOORD", PACKED_INDEX).filter(|o| o.register == words.index)?;
    let mut packed = Vec::new();
    for r in list {
        // (An entry says what is read, or, under another name, what of it may be packed.)
        let stored = of(&r.name, r.index).map_or(0, |o| o.mask & !o.rw_mask);
        let gone = ReadOutput { mask: r.mask & !stored, ..r.clone() }.as_halves();
        if gone.mask != 0 && list.iter().any(|l| l.name == gone.name && l.index == gone.index && l.mask & gone.mask == gone.mask) {
            packed.push(gone);
        }
    }
    if packed.iter().map(|p| p.mask.count_ones()).sum::<u32>() != 2 * u32::from(words.mask) {
        return None;
    }
    packed.push(words.clone());
    Some(packed)
}

/// TENSOR: what to ask the translator for so that mesh program `mesh` hands on by `plan` (`larp_shader::emit::meaning`)
/// what pixel program `pixel` reads of it (their host code), the plan last: that alone for the second.
fn meaning_to_ask(mesh: &[u8], pixel: &[u8], plan: &str) -> Option<Vec<larp_shader::emit::ReadOutput>> {
    use larp_shader::{Container, FourCC};
    let OutputsRead { mut read, unstored: 0, .. } = outputs_read(mesh, Some(pixel))? else { return None };
    let (first, second) = (Container::parse(mesh).ok()?, Container::parse(pixel).ok()?);
    let outputs = parse_dxbc_sig(first.part(FourCC::OSG1)?.data)?;
    let inputs = parse_dxbc_sig(second.part(FourCC::ISG1)?.data)?;
    let rows = outputs.iter().chain(&inputs).map(|e| e.register).filter(|&r| r != u32::MAX);
    read.push(larp_shader::emit::ReadOutput::meant(rows.max()? + 1, plan)?);
    Some(read)
}

/// TENSOR: the code of a mesh program and its pixel program (each with its translation and that one's code) that hand
/// some components on packed, so that more groups of the first run at a time: by what they mean where the pair has a
/// plan for that ([`meaning_to_ask`]; not with `LARP_MESH_MEANT=0`), else two in a word, as halves
/// ([`halves_to_ask`]). None, and the pipeline is as ever, where that would let no more run or the program has not
/// the halves for it; for replacements; on another card than a GeForce (what is known of the room for
/// outputs is known of those), or one that gives pixel programs no barycentrics; for a program no timed run saw at work
/// (`larp_shader::emit::may_pack`); and with `LARP_MESH_PACK=0`.
fn codes_packed(mesh: (&Shader, &Translated, &[u8]), pixel: (&Shader, &Translated, &[u8])) -> Option<[Arc<[u8]>; 2]> {
    static ON: std::sync::LazyLock<bool> =
        std::sync::LazyLock::new(|| std::env::var("LARP_MESH_PACK").map_or(true, |v| v.trim() != "0"));
    let ours = mesh.1.replaced || pixel.1.replaced;
    let may = !ours && *ON && larp_shader::emit::host_nvidia() && larp_shader::emit::may_pack(&mesh.0.container);
    if !may || !host()?.barycentrics() {
        return None;
    }
    static MEANT: std::sync::LazyLock<bool> =
        std::sync::LazyLock::new(|| std::env::var("LARP_MESH_MEANT").map_or(true, |v| v.trim() != "0"));
    let made = |shader: &Shader, t: &Translated, ask: &[larp_shader::emit::ReadOutput]| {
        let mut made = crate::shader_cache::host_shader_read_by(&shader.container, ask).ok()?;
        let dxil = std::mem::take(&mut made.dxil);
        bound_by(&made, &t.host).then(|| Arc::<[u8]>::from(dxil))
    };
    // (The second has to read just what the first stores: one that could not be made so is the translation as ever.)
    let fit = |first: &[u8], second: &[u8]| outputs_read(first, Some(second)).is_some_and(|r| (r.unread, r.unstored) == (0, 0));
    let count = |words: Option<&larp_shader::emit::ReadOutput>| {
        PACKED[0].fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        PACKED[1].fetch_add(words.map_or(0, |words| words.mask.into()), std::sync::atomic::Ordering::Relaxed);
    };
    if *MEANT && let Some(plan) = larp_shader::emit::meaning(&mesh.0.container, &pixel.0.container) {
        let by_plan = || {
            let ask = meaning_to_ask(mesh.2, pixel.2, plan)?;
            let first = made(mesh.0, mesh.1, &ask)?;
            let second = made(pixel.0, pixel.1, std::slice::from_ref(ask.last()?))?;
            fit(&first, &second).then(|| (count(ask.last()), [first, second]).1)
        };
        if let Some(both) = by_plan() {
            return Some(both);
        }
        tracing::warn!(mesh = %mesh.0.hash, pixel = %pixel.0.hash, "host pipeline: a plan for what a pair hands on does not fit");
    }
    let ask = halves_to_ask(mesh.2, pixel.2)?;
    let first = made(mesh.0, mesh.1, &ask)?;
    let stored = halves_stored(&first, &ask)?;
    let second = made(pixel.0, pixel.1, &stored)?;
    if !fit(&first, &second) {
        return None;
    }
    count(stored.last());
    Some([first, second])
}

/// TENSOR: our own code for a mesh program and its pixel program together ([`crate::shader_replace::pair`]), with
/// few enough components between them for more groups to run at a time. For what [`codes_packed`] is for, and where
/// neither has a replacement of its own; what the second reads the first has to store, in the same places. (What the
/// second takes a vertex at a time dxc does not list as read, so nothing is said of what it leaves unread.)
fn codes_of_pair(mesh: (&Shader, &Translated), pixel: (&Shader, &Translated)) -> Option<[Arc<[u8]>; 2]> {
    if mesh.1.replaced || pixel.1.replaced || !larp_shader::emit::host_nvidia() || !host()?.barycentrics() {
        return None;
    }
    let [first, second] =
        crate::shader_replace::pair((&mesh.0.hash, &mesh.1.host), (&pixel.0.hash, &pixel.1.host))?;
    if outputs_read(first, Some(second)).is_none_or(|r| r.unstored > 0) {
        tracing::warn!(mesh = %mesh.0.hash, pixel = %pixel.0.hash, "host pipeline: the two programs of a pair do not fit");
        return None;
    }
    OWN_PAIRS.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    Some([first.into(), second.into()])
}

/// TENSOR: the pipelines made of a pair of our own ([`codes_of_pair`]). Read by the "host pipelines: all made" line.
pub(crate) static OWN_PAIRS: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// TENSOR: the pipelines whose programs hand halves on two in a word ([`codes_packed`]), and those words in all of them.
/// Read by the "host pipelines: all made" line.
pub(crate) static PACKED: [std::sync::atomic::AtomicU64; 2] = [const { std::sync::atomic::AtomicU64::new(0) }; 2];

/// TENSOR: the pipelines whose mesh program stores less than it did ([`code_read_by`]), the components
/// left out in all of them, and the pipelines where they could not be. Read by the "host pipelines: all
/// made" line.
pub(crate) static UNREAD: [std::sync::atomic::AtomicU64; 3] = [const { std::sync::atomic::AtomicU64::new(0) }; 3];

/// Whether a `RECTANGLES` (`TOPO(19)`) pipeline can bypass `rect_list_gs` and
/// run in `RectMode::ExpandTriangles`:
/// - the vertex shader is in [`ZERO_GS_RECT_VS`] and its replacement is active;
/// - the replacement VS reads zero vertex-buffer inputs (`ISG1` has only
///   system values) and exports `SV_Position`;
/// - the pixel shader (if present) does not require `SV_PrimitiveID`,
///   `SV_Barycentrics`, or `AttributeAtVertex` (`SFI0` bit 17 = `0x2_0000`),
///   and every non-system-value input it reads is exported by the VS.
fn zero_gs_rect_eligible(vs_hash: &str, vs_replaced: bool, vs_dxil: &[u8], ps_dxil: Option<&[u8]>) -> bool {
    if !vs_replaced || ZERO_GS_RECT_VS.binary_search(&vs_hash).is_err() {
        return false;
    }
    let Ok(vs) = larp_shader::Container::parse(vs_dxil) else {
        return false;
    };
    // Confirm the replacement VS reads no IA vertex buffer inputs.
    if let Some(isg) = vs.part(larp_shader::FourCC::ISG1) {
        let Some(inputs) = parse_dxbc_sig(isg.data) else {
            return false;
        };
        if inputs.iter().any(|e| e.sys_val == 0) {
            return false;
        }
    }
    let Some(osg) = vs.part(larp_shader::FourCC::OSG1).and_then(|p| parse_dxbc_sig(p.data)) else {
        return false;
    };
    // D3D_NAME_POSITION == 1.
    if !osg.iter().any(|e| e.sys_val == 1) {
        return false;
    }
    let Some(ps_bytes) = ps_dxil else {
        return true;
    };
    let Ok(ps) = larp_shader::Container::parse(ps_bytes) else {
        return false;
    };
    // D3D_SHADER_REQUIRES_BARYCENTRICS (covers SV_Barycentrics and AttributeAtVertex).
    const D3D_SHADER_REQUIRES_BARYCENTRICS: u32 = 0x2_0000;
    if let Some(sfi) = ps.part(larp_shader::FourCC::SFI0) {
        let Some(flags) = sfi.data.get(0..4).and_then(|b| b.try_into().ok()).map(u32::from_le_bytes) else {
            return false;
        };
        if flags & D3D_SHADER_REQUIRES_BARYCENTRICS != 0 {
            return false;
        }
    }
    if let Some(isg) = ps.part(larp_shader::FourCC::ISG1) {
        let Some(inputs) = parse_dxbc_sig(isg.data) else {
            return false;
        };
        for inp in inputs {
            // Reject SV_PrimitiveID (7) and SV_Barycentrics (23): splitting one
            // rectangle into two triangles changes primitive ID and barycentrics.
            if inp.sys_val == 7 || inp.sys_val == 23 {
                return false;
            }
            if inp.sys_val == 0 && inp.rw_mask != 0 {
                let matched = osg.iter().any(|o| {
                    o.sys_val == 0
                        && o.index == inp.index
                        && o.name.eq_ignore_ascii_case(inp.name)
                        && (o.mask & inp.mask) == inp.mask
                });
                if !matched {
                    return false;
                }
            }
        }
    }
    true
}

/// One stage of a host pipeline and where its bindings go.
pub(crate) struct Stage {
    pub(crate) shader: Arc<Shader>,
    /// The root parameter of its user data, and its size in dwords.
    pub(crate) user_data: Option<(u32, u32)>,
    /// Root parameters of its root views: (title root parameter, ours).
    pub(crate) root_cbvs: Vec<(u8, u32)>,
    pub(crate) root_srvs: Vec<(u8, u32)>,
    /// Root UAVs: one-view tables.
    pub(crate) root_uavs: Vec<(u8, u32)>,
    /// The program walks structures by the sites table
    /// (`larp_shader::emit::sites::listed`) and binds no host structure
    /// view: what `crate::rt::walks_bound` is told of at each bind.
    pub(crate) walks_listed: bool,
    /// Its replacement picks structures from the view heap
    /// (`crate::shader_replace::heap_structures`): each bind keeps what the
    /// heap's structure slots show (`crate::rt::heap_structures`).
    pub(crate) heap_structures: bool,
    /// The stage runs its program's quad mask variant (`Shader::quad_translated`).
    pub(crate) quad: bool,
    /// The stage fell back to the unreplaced translation after D3D12 refused
    /// a pipeline that used a shader replacement (`Shader::unreplaced_translated`).
    pub(crate) fallback: bool,
    /// What a bind reads of the stage's program ([`Plan`]).
    pub(crate) plan: Arc<Plan>,
}

/// What a bind of a stage reads of its program alone, laid out once when
/// the host pipeline is made (`crate::draw`'s `bind` and `table_lists`).
pub(crate) struct Plan {
    /// It reads its view tables through lists (`t<SLOT_TABLES>`).
    pub(crate) lists: bool,
    /// It reads title memory by address (`t<SLOT_MEMORY>`); it traces a
    /// host structure (a structure view's root SRV).
    pub(crate) memory: bool,
    pub(crate) structures: bool,
    /// The root SRV slots whose raw view's early bytes the shader adds
    /// (`USER_VIEW_BIAS`), one bit per slot.
    pub(crate) biased: [u64; 4],
    /// The user-data entry that holds structure view k's title address:
    /// (root parameter, dword).
    pub(crate) structure_user: [Option<(u8, u32)>; larp_shader::emit::sites::RTAS_VIEWS as usize],
    /// The used-resource entries read through tables.
    pub(crate) table_used: Vec<larp_shader::UsedResource>,
    /// The tables whose user-data dword the stage reads or whose entries it
    /// names, by root parameter in order.
    pub(crate) tables: Vec<TablePlan>,
    /// TENSOR: the root parameter with the title's table of instance buffers, where the program picks its textures by the
    /// numbers in a row of one of them (`crate::pictures`).
    pub(crate) rows: Option<u8>,
}

/// One table of a [`Plan`].
pub(crate) struct TablePlan {
    pub(crate) slot: u8,
    /// Its used-resource entries.
    pub(crate) used: Vec<larp_shader::UsedResource>,
    /// The kind the stage names entry k as (its first used-resource entry
    /// there), for k up to the highest entry it names.
    pub(crate) named: Vec<Option<larp_shader::ResourceType>>,
    /// The entries it names, a bit each (entry k: bit k % 64 of word
    /// k / 64): what a bind tests a list's owed entries against.
    pub(crate) named_bits: Vec<u64>,
    /// The views it picks by a root constant (`root_indexed_views`).
    pub(crate) indexed: Vec<larp_shader::resource::RootIndexedView>,
    /// The entries the shader moves halves through (`half_views`), in order,
    /// each once; and their dwords as the shader gives them.
    pub(crate) halves: Vec<u32>,
    pub(crate) half_dwords: Vec<u32>,
    /// The entries whose dword the shader takes as a view's slot alone
    /// (`slot_views`), as bits (entry k is bit k % 64 of word k / 64);
    /// `every_slot`: every entry of the table. At the others a buffer
    /// view's bytes may be named by their place.
    pub(crate) slot_bits: Vec<u64>,
    pub(crate) every_slot: bool,
    /// The constant views in the table the shader reads (`constant_reads`):
    /// dword of the view, end of its reads at fixed offsets, reads at
    /// computed ones. Diagnostics builds.
    #[cfg(feature = "diagnostics")]
    pub(crate) constant_reads: Vec<(u32, u32, u32)>,
}

impl Plan {
    pub(super) fn of(t: &Translated) -> Plan {
        use larp_shader::RootType;
        use larp_shader::emit::{SLOT_MEMORY, SLOT_TABLES, USER_VIEW_BIAS, sites};
        let host = &t.host;
        let mut biased = [0u64; 4];
        for u in host.user_data.iter().filter(|u| u.root == RootType::Other(USER_VIEW_BIAS)) {
            biased[usize::from(u.slot / 64)] |= 1 << (u.slot % 64);
        }
        let mut structure_user = [None; sites::RTAS_VIEWS as usize];
        for (k, user) in structure_user.iter_mut().enumerate() {
            *user = host
                .user_data
                .iter()
                .find(|u| u.root == RootType::Other(sites::USER_RTAS + k as u32))
                .map(|u| (u.slot, u.dword));
        }
        let table_used: Vec<_> = t.used.iter().filter(|u| u.root == RootType::Table).copied().collect();
        let mut slots: Vec<u8> = host
            .user_data
            .iter()
            .filter(|u| u.root == RootType::Table)
            .map(|u| u.slot)
            .chain(table_used.iter().map(|u| u.slot))
            .collect();
        slots.sort_unstable();
        slots.dedup();
        let tables: Vec<TablePlan> = slots
            .into_iter()
            .map(|slot| {
                let used: Vec<_> = table_used.iter().filter(|u| u.slot == slot).copied().collect();
                let mut named = Vec::new();
                for u in &used {
                    let k = (u.table_offset_dwords / 8) as usize;
                    if named.len() <= k {
                        named.resize(k + 1, None);
                    }
                    named[k].get_or_insert(u.kind);
                }
                let mut named_bits = vec![0u64; named.len().div_ceil(64)];
                for (k, _) in named.iter().enumerate().filter(|(_, kind)| kind.is_some()) {
                    named_bits[k / 64] |= 1 << (k % 64);
                }
                let half_dwords: Vec<u32> = host.half_views.iter().filter(|h| h.0 == slot).map(|h| h.1).collect();
                let mut halves: Vec<u32> = half_dwords.iter().map(|d| d / 8).collect();
                halves.sort_unstable();
                halves.dedup();
                TablePlan {
                    slot,
                    used,
                    named,
                    named_bits,
                    indexed: host.root_indexed_views.iter().filter(|v| v.table_slot == slot).copied().collect(),
                    halves,
                    half_dwords,
                    slot_bits: {
                        let mut bits = Vec::new();
                        for v in host.slot_views.iter().filter(|v| v.0 == slot && v.1 != larp_shader::emit::EVERY_ENTRY) {
                            let at = v.1 as usize / 64;
                            if bits.len() <= at {
                                bits.resize(at + 1, 0u64);
                            }
                            bits[at] |= 1 << (v.1 % 64);
                        }
                        bits
                    },
                    every_slot: host.slot_views.contains(&(slot, larp_shader::emit::EVERY_ENTRY)),
                    #[cfg(feature = "diagnostics")]
                    constant_reads: host
                        .constant_reads
                        .iter()
                        .filter(|r| r.0 == slot)
                        .map(|&(_, dword, end, computed)| (dword, end, computed))
                        .collect(),
                }
            })
            .collect();
        let rows = host
            .user_data
            .iter()
            .find(|u| u.index == crate::pictures::TABLE && u.root == RootType::Table)
            .filter(|_| host.user_data.iter().any(|u| u.index == crate::pictures::ROW))
            .map(|u| u.slot)
            .filter(|&slot| {
                let named = |t: &TablePlan| t.named.get(crate::pictures::ROWS as usize).is_some_and(Option::is_some);
                tables.iter().any(|t| t.slot == slot && named(t))
            });
        Plan {
            rows,
            lists: host.root_srvs.contains(&SLOT_TABLES),
            memory: host.root_srvs.contains(&SLOT_MEMORY),
            structures: host.root_srvs.iter().any(|&s| sites::is_rtas_slot(s)),
            biased,
            structure_user,
            table_used,
            tables,
        }
    }

    /// Whether the shader adds the early bytes of root SRV `slot`'s raw view.
    pub(crate) fn biased(&self, slot: u8) -> bool {
        self.biased[usize::from(slot / 64)] & 1 << (slot % 64) != 0
    }
}

impl Stage {
    pub(crate) fn translated(&self) -> &Translated {
        if self.quad {
            self.shader.quad_translated()
        } else if self.fallback {
            self.shader.unreplaced_translated()
        } else {
            self.shader.translated()
        }
        .expect("host pipelines are made from translated shaders")
    }
}

/// Serializes the first `SetPipelineState` of each host PSO across threads
/// (vodka #2656, HombaGay420, by AURA ef5232c).
///
/// With deferred lists several translation threads can bind the same new PSO
/// at the same moment. On NVIDIA drivers (seen by others on 621.24 and 621.47,
/// RTX 3080 to RTX 5050) two such first binds have faulted together on one
/// driver object: `nvwgf2umx.dll` reads `0x444` from a null pointer, or the
/// driver fast-fails (0xC0000409) a moment later. D3D12 allows the overlap; the
/// driver presumably finishes per-PSO work on its first bind and does not
/// guard that against a second thread. One thread now binds first while the
/// others for that PSO wait; every later bind skips the lock after one load of
/// the flag. The locks are striped by PSO address so first binds of different
/// PSOs mostly still run in parallel. `LARP_PSO_FIRST_BIND_LOCK=0` turns this
/// off.
#[derive(Default)]
pub(crate) struct FirstBind(AtomicBool);

/// Lock stripes for [`FirstBind`]: a power of two.
const FIRST_BIND_STRIPES: usize = 64;

static FIRST_BIND_LOCKS: [Mutex<()>; FIRST_BIND_STRIPES] = [const { Mutex::new(()) }; FIRST_BIND_STRIPES];

fn first_bind_lock() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| first_bind_lock_of(std::env::var("LARP_PSO_FIRST_BIND_LOCK").ok().as_deref()))
}

/// On unless the variable is `0`, `off`, `false` or `no`.
fn first_bind_lock_of(raw: Option<&str>) -> bool {
    !raw.map(str::trim).is_some_and(|v| ["0", "off", "false", "no"].iter().any(|off| v.eq_ignore_ascii_case(off)))
}

/// The stripe for the object at `key`: its low bits are alignment, so the
/// address is mixed before the stripe is taken of it.
fn first_bind_stripe(key: usize) -> usize {
    let mixed = (key as u64 >> 4).wrapping_mul(0x9E37_79B9_7F4A_7C15);
    (mixed >> 58) as usize & (FIRST_BIND_STRIPES - 1)
}

impl FirstBind {
    /// Runs `bind` for the object at `key`: under its stripe's lock until a
    /// first bind of it has returned, then without any lock.
    #[inline]
    pub(crate) fn run<R>(&self, key: usize, bind: impl FnOnce() -> R) -> R {
        // (Acquire, a plain load on x86-64: whatever the finished first bind
        // did happens before ours.)
        if self.0.load(Ordering::Acquire) || !first_bind_lock() {
            return bind();
        }
        self.run_locked(key, bind)
    }

    #[cold]
    #[inline(never)]
    fn run_locked<R>(&self, key: usize, bind: impl FnOnce() -> R) -> R {
        // `SetPipelineState` returns nothing and does not call back into the
        // layer, so a poisoned stripe guards nothing broken.
        let _held = FIRST_BIND_LOCKS[first_bind_stripe(key)].lock().unwrap_or_else(|e| e.into_inner());
        let result = bind();
        self.0.store(true, Ordering::Release);
        result
    }
}

pub(crate) struct HostPipeline {
    /// A compute pipeline (else graphics).
    pub(crate) compute: bool,
    /// A mesh pipeline (graphics without vertex input).
    pub(crate) mesh: bool,
    pub(crate) pso: ID3D12PipelineState,
    pub(crate) root: ID3D12RootSignature,
    /// Pre-cast `IUnknown` handles so `State::bind` skips COM `QueryInterface` per switch (`larpcity/larp#4234`).
    pub(crate) pso_unk: Option<windows::core::IUnknown>,
    pub(crate) root_unk: Option<windows::core::IUnknown>,
    /// Whether any thread has bound `pso` yet.
    first_bind: FirstBind,
    /// Whether it is one of those shaded coarser.
    pub(crate) coarse: crate::coarse::Known,
    /// Vertex, then pixel stage, or the compute stage.
    pub(crate) stages: Vec<Stage>,
    /// The vertex buffer slots it reads (bit per slot).
    pub(crate) slots: u32,
    pub(crate) inputs: Arc<[Input]>,
    pub(crate) input_ranges: [(u8, u8); 32],
    /// How `RECTANGLES` (`TOPO(19)`) draws are completed on the host:
    /// geometry stage (`rect_list_gs`), zero-GS vertex expansion
    /// (`ExpandTriangles`), or CPU fallback (`None`).
    pub(crate) rects: RectMode,
    /// Its shaders, for reports of slow submissions.
    pub(crate) name: Arc<str>,
    /// Its depth, stencil, cull and blend state in short, for the frame
    /// listing (empty for compute).
    #[cfg_attr(not(feature = "diagnostics"), allow(dead_code))]
    pub(crate) state: String,
    /// The title's sample count and sample mask for it (1 and all enabled for
    /// compute): what the quad sample mask is compared with
    /// (`crate::draw::State::quad_class`).
    pub(crate) samples: u32,
    pub(crate) sample_mask: u32,
    /// A quad mask variant (`super::quad_pipeline`) of a title pipeline with
    /// no pixel stage, which it was given (`super::quad_mask_stage`).
    pub(crate) quad_stage: bool,
    /// What the card's time spent in it goes under (`crate::cardzones::pipeline`): made at its
    /// first mark and kept for the run.
    pub(crate) card_name: std::sync::OnceLock<&'static str>,
    /// Precomputed `(root_param, dword_index)` for `USER_GROUP_BASE` on compute pipelines.
    pub(crate) group_base: Option<(u32, u32)>,
    /// TENSOR: the states with the other code of its programs, by its set, for the bench
    /// (`crate::shader_replace::SECOND`); none in a run that compares nothing.
    second: Option<&'static Seconds>,
}

/// TENSOR: a state with the code of one set in place of its programs' own.
struct Second {
    set: usize,
    pso: ID3D12PipelineState,
    unk: Option<windows::core::IUnknown>,
    first: FirstBind,
}

/// TENSOR: a pipeline's second states and what they are made of, for the whole run: when the code is read again
/// ([`seconds_again`]) new states take their place. The old ones are not freed, a list may run them yet.
pub(crate) struct Seconds {
    shaders: Vec<Arc<Shader>>,
    graphics: Option<Arc<GraphicsState>>,
    root: ID3D12RootSignature,
    now: std::sync::atomic::AtomicPtr<Vec<Second>>,
}

// SAFETY: device objects any thread may use, as those of `HostPipeline`, and values nothing changes.
unsafe impl Send for Seconds {}
// SAFETY: as above; `now` points at states that are whole and stay.
unsafe impl Sync for Seconds {}

/// Those of all pipelines made in this run.
static SECONDS: Mutex<Vec<&'static Seconds>> = Mutex::new(Vec::new());

impl Seconds {
    fn all(&self) -> &'static [Second] {
        // SAFETY: null or a leaked, finished list (`make`).
        unsafe { self.now.load(Ordering::Acquire).as_ref() }.map_or(&[], |all| all)
    }

    /// The state of the set that is turned on, if one is and the pipeline has code of it.
    fn on(&self) -> Option<&'static Second> {
        self.all().iter().find(|second| crate::shader_replace::SECOND[second.set].on())
    }

    /// Makes the states of `sets` anew, beside those of the others: how many were made, and how many the host refused.
    fn make(&self, sets: &[usize]) -> [usize; 2] {
        let kept = self.all().iter().filter(|second| !sets.contains(&second.set));
        let mut all: Vec<Second> = kept
            .map(|s| Second { set: s.set, pso: s.pso.clone(), unk: s.unk.clone(), first: FirstBind::default() })
            .collect();
        let (mut count, there) = ([0; 2], crate::shader_replace::second_sets(self.shaders.iter().map(|s| (&*s.hash, s.stage))));
        for &set in sets.iter().filter(|set| there.contains(set)) {
            let made = crate::shader_replace::making_second(set, || {
                HostPipeline::build(&self.shaders, self.graphics.as_deref(), false, false, true)
            });
            tracing::info!(shaders = ?self.shaders, set, made = made.is_some(), "a second state to compare with");
            // (Its bindings are the first one's: the same root signature.)
            let made = made.filter(|made| made.root == self.root);
            count[usize::from(made.is_none())] += 1;
            all.extend(made.map(|made| Second { set, pso: made.pso, unk: made.pso_unk, first: made.first_bind }));
        }
        self.now.store(Box::into_raw(Box::new(all)), Ordering::Release);
        count
    }
}

/// Makes the second states anew whose code `changed` (set, hash, stage) says is new, gone or other, on four threads:
/// how many were made, and how many the host refused.
pub(crate) fn seconds_again(changed: impl Fn(usize, &str, &str) -> bool + Sync) -> [usize; 2] {
    let all = SECONDS.lock().unwrap_or_else(|e| e.into_inner()).clone();
    let sets = |s: &Seconds| -> Vec<usize> {
        (0..crate::shader_replace::SECOND.len()).filter(|&set| s.shaders.iter().any(|p| changed(set, &p.hash, p.stage))).collect()
    };
    let work: Vec<_> = all.into_iter().map(|s| (s, sets(s))).filter(|(_, sets)| !sets.is_empty()).collect();
    let (next, count) = (std::sync::atomic::AtomicUsize::new(0), Mutex::new([0; 2]));
    std::thread::scope(|scope| {
        for _ in 0..4 {
            scope.spawn(|| {
                while let Some((s, sets)) = work.get(next.fetch_add(1, Ordering::Relaxed)) {
                    let made = s.make(sets);
                    let mut count = count.lock().unwrap_or_else(|e| e.into_inner());
                    *count = [count[0] + made[0], count[1] + made[1]];
                }
            });
        }
    });
    count.into_inner().unwrap_or_else(|e| e.into_inner())
}

/// Logs a pipeline that gets no host pipeline, once per reason.
fn refuse(reason: &'static str, shaders: &[Arc<Shader>]) -> Option<HostPipeline> {
    static SEEN: std::sync::Mutex<Vec<&str>> = std::sync::Mutex::new(Vec::new());
    let mut seen = SEEN.lock().unwrap_or_else(|e| e.into_inner());
    if !seen.contains(&reason) {
        seen.push(reason);
        tracing::warn!(?shaders, "host pipeline: none for this pipeline, {reason}");
    }
    None
}

/// The dwords `params` take of the 64 a root signature has: one for each constant and each table, two for
/// a view.
fn root_dwords(params: &[D3D12_ROOT_PARAMETER1]) -> u32 {
    params
        .iter()
        .map(|p| match p.ParameterType {
            D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE => 1,
            // SAFETY: a parameter of constants holds that variant.
            D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS => unsafe { p.Anonymous.Constants.Num32BitValues },
            _ => 2,
        })
        .sum()
}

/// TENSOR: whether a pipeline's table of raw view shifts (`SLOT_SHIFTS`) is bound as a one-view table and
/// not as a root view: for compute programs. NVIDIA's compiler takes what it reads at an address made with a
/// word from a root view as different for each lane, and so read each buffer 32 times a wave through the
/// texture units where a wave needs it once; from a view in a table it sees one value and hoists the reads.
/// Of the title's programs measured on a GTX 1650 most ran in 0.4 to 0.9 of their time with it, the same
/// bytes read. In the stages of a draw nothing is hoisted either way and the root view is the cheaper one.
/// `LARP_SHIFT_TABLE=0`: a root view in all.
pub(crate) fn shift_table(compute: bool) -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    compute && *ON.get_or_init(|| !std::env::var_os("LARP_SHIFT_TABLE").is_some_and(|v| v == "0"))
}

impl Stage {
    /// What a bind of the stage reads of it and of its program and plan
    /// ([`super::expect`]).
    fn lines(&self, lines: &mut super::Lines) {
        let t = self.translated();
        // (The program's cell says at one of its ends whether it holds one.)
        lines.of(&t.stores);
        lines.of(&t.stores_by_address);
        lines.of(&t.host.half_views);
        lines.of(&t.host.user_data);
        lines.of(&t.host.user_data[..]);
        lines.of(&*self.plan);
        lines.of(&self.plan.tables[..]);
        for table in &self.plan.tables {
            lines.of(&table.named_bits[..]);
            lines.of(&table.slot_bits[..]);
            lines.of(&table.named[..]);
            lines.of(&table.halves[..]);
            lines.of(&table.half_dwords[..]);
            lines.of(&table.indexed[..]);
        }
        lines.of(&self.root_cbvs[..]);
        lines.of(&self.root_srvs[..]);
        lines.of(&self.root_uavs[..]);
    }
}

impl HostPipeline {
    /// What a draw or dispatch reads of it ([`super::expect`]).
    pub(crate) fn lines(&self, lines: &mut super::Lines) {
        lines.of(&self.compute);
        lines.of(&self.mesh);
        lines.of(&self.rects);
        lines.of(&self.slots);
        lines.of(&self.stages);
        lines.of(&self.pso);
        lines.of(&self.root);
        lines.of(&self.pso_unk);
        lines.of(&self.root_unk);
        lines.of(&self.first_bind);
        lines.of(&self.second);
        lines.of(&self.stages[..]);
        for stage in &self.stages {
            stage.lines(lines);
        }
    }

    /// A host pipeline for vertex and pixel shaders with the graphics
    /// state `g`, or for one compute shader. With `quad`, the quad mask
    /// variant of the graphics one (`super::quad_pipeline`).
    pub(crate) fn new(shaders: &[Arc<Shader>], g: Option<&Arc<GraphicsState>>, quad: bool) -> Option<HostPipeline> {
        let mut made = Self::build(shaders, g.map(|g| &**g), quad, false, true)?;
        if !quad && crate::shader_replace::compares() {
            let seconds: &'static Seconds = Box::leak(Box::new(Seconds {
                shaders: shaders.to_vec(),
                graphics: g.cloned(),
                root: made.root.clone(),
                now: Default::default(),
            }));
            SECONDS.lock().unwrap_or_else(|e| e.into_inner()).push(seconds);
            let sets = crate::shader_replace::second_sets(shaders.iter().map(|s| (&*s.hash, s.stage)));
            if !sets.is_empty() {
                seconds.make(&sets);
            }
            made.second = Some(seconds);
        }
        Some(made)
    }

    /// The state the card runs now, the same pre-cast, and the turn its first bind takes.
    pub(crate) fn now(&self) -> (&ID3D12PipelineState, Option<&windows::core::IUnknown>, &FirstBind) {
        match self.second.and_then(Seconds::on) {
            Some(second) => (&second.pso, second.unk.as_ref(), &second.first),
            None => (&self.pso, self.pso_unk.as_ref(), &self.first_bind),
        }
    }

    /// (`rooted`: with the root view of the title's heap for the programs that read one,
    /// `larp_shader::emit::root_records`; without, for a root signature it has no room in, those programs'
    /// translations that need none.)
    fn build(
        shaders: &[Arc<Shader>],
        g: Option<&GraphicsState>,
        quad: bool,
        fallback: bool,
        rooted: bool,
    ) -> Option<HostPipeline> {
        let _zone = larp_tracy::zone!("host pipeline", "{shaders:?}");
        // For the report when the host device is removed: what this thread
        // has on disk from here on.
        super::blobs::label(format!("{shaders:?}"));
        let find = |stage| shaders.iter().find(|s| s.stage == stage);
        let compute = match shaders {
            [cs] if cs.stage == "compute" => Some(cs),
            _ => None,
        };
        if compute.is_none()
            && shaders
                .iter()
                .any(|s| !matches!(s.stage, "vertex" | "pixel" | "mesh"))
        {
            return refuse(
                "only vertex, mesh, pixel and compute stages are translated",
                shaders,
            );
        }
        let mesh = find("mesh");
        if quad && compute.is_some() {
            return refuse("a quad mask variant of a compute pipeline", shaders);
        }
        // The variant's pixel stage where the pipeline has none.
        let quad_stage = match (quad, find("pixel"), mesh.or(find("vertex"))) {
            (true, None, Some(first)) => Some(super::quad_mask_stage(first)?),
            _ => None,
        };
        // Each stage, and whether it runs its program's quad mask variant.
        let stages = if let Some(cs) = compute {
            vec![(cs, D3D12_SHADER_VISIBILITY_ALL, false)]
        } else {
            let first = match (mesh, find("vertex")) {
                (Some(ms), _) => (ms, D3D12_SHADER_VISIBILITY_MESH, false),
                (None, Some(vs)) => (vs, D3D12_SHADER_VISIBILITY_VERTEX, false),
                (None, None) => return refuse("no vertex or mesh shader", shaders),
            };
            let mut stages = vec![first];
            stages.extend(find("pixel").map(|ps| (ps, D3D12_SHADER_VISIBILITY_PIXEL, quad)));
            stages.extend(quad_stage.as_ref().map(|ps| (ps, D3D12_SHADER_VISIBILITY_PIXEL, false)));
            stages
        };
        if mesh.is_some() && !host()?.mesh_shaders() {
            return refuse("the host GPU has no mesh shaders (or no shader model 6.6)", shaders);
        }
        fn translation(s: &Shader, quad: bool, fallback: bool) -> Option<&Translated> {
            if quad {
                s.quad_translated()
            } else if fallback && s.translated().is_some_and(|t| t.replaced) {
                s.unreplaced_translated()
            } else {
                s.translated()
            }
        }
        let can_fallback =
            !fallback && stages.iter().any(|&(s, _, q)| !q && s.translated().is_some_and(|t| t.replaced));
        for &(s, _, quad) in &stages {
            translation(s, quad, fallback)?;
        }
        let reads_records = |s: &Shader, quad: bool| {
            translation(s, quad, fallback).is_some_and(|t| t.host.root_srvs.contains(&larp_shader::emit::SLOT_RECORDS))
        };
        let mut dxils: Vec<Option<Arc<[u8]>>> = stages
            .iter()
            .map(|&(s, _, quad)| {
                if !rooted && reads_records(s, quad) {
                    return match crate::shader_cache::host_shader_without_records(&s.container, quad) {
                        Ok(made) => Some(Arc::from(made.dxil)),
                        Err(error) => {
                            tracing::warn!(%error, hash = %s.hash, "host pipeline: a program does not translate without the root view of the title's heap");
                            None
                        }
                    };
                }
                crate::shader_replace::second_code(&s.hash, s.stage).or_else(|| s.dxil_bytes(quad, fallback))
            })
            .collect();
        if dxils.iter().any(Option::is_none) {
            tracing::warn!(?shaders, "host pipeline: shader DXIL unavailable");
            return None;
        }
        // TENSOR: the mesh program stores only what this pipeline's pixel program reads.
        if let (Some(ms), Some(Some(code))) = (mesh, dxils.first())
            && crate::shader_replace::second_code(&ms.hash, ms.stage).is_none()
        {
            let pixel = dxils.get(1).and_then(|d| d.as_deref());
            let t = translation(ms, false, fallback)?;
            // (Our own programs leave out what no pixel program of the title's list reads: one that reads
            // it after all gets the translation, which stores it.)
            if t.replaced && outputs_read(code, pixel).is_some_and(|r| r.unstored > 0) {
                tracing::warn!(
                    ?shaders,
                    "host pipeline: the pixel program reads what the mesh program's replacement does not store, made of \
                     the translations"
                );
                return Self::build(shaders, g, quad, true, rooted);
            }
            let whole = rooted || !reads_records(ms, false);
            // TENSOR: and hands the pixel program two halves in a word where that lets more of its groups run, or
            // the two are our own for that.
            let packed = match (find("pixel"), pixel) {
                (Some(ps), Some(read_by))
                    if whole
                        && !quad
                        && (rooted || !reads_records(ps, false))
                        && crate::shader_replace::second_code(&ps.hash, ps.stage).is_none() =>
                {
                    let read = translation(ps, false, fallback)?;
                    codes_of_pair((ms, t), (ps, read)).or_else(|| codes_packed((ms, t, code), (ps, read, read_by)))
                }
                _ => None,
            };
            if let Some([first, second]) = packed {
                dxils[0] = Some(first);
                dxils[1] = Some(second);
            } else if whole && let Some(less) = code_read_by(ms, t, code, pixel) {
                dxils[0] = Some(less);
            }
        }
        if compute.is_none() && g.is_none() {
            return refuse("graphics state not kept (plain description)", shaders);
        }
        let host = host()?;
        let any_stage_stores = stages.iter().any(|&(s, _, quad)| translation(s, quad, fallback).is_none_or(|t| t.stores));
        // System root SRVs bound to the same GPU VA in every stage (the heap's
        // shifts/strides tables and the title-memory directory): when both
        // stages of a graphics pipeline declare one, share a single root
        // parameter (`SHADER_VISIBILITY_ALL`, bounded by the `DENY_*` flags) to
        // shrink the root signature and skip duplicate root-view binds.
        // TENSOR: and the title's heap by address (`SLOT_RECORDS`), whose bytes the
        // feed's copies and shaders write while lists run.
        let is_shared_sys_srv = |slot: u8| {
            slot == larp_shader::emit::SLOT_SHIFTS
                || slot == larp_shader::emit::SLOT_STRIDES
                || slot == larp_shader::emit::SLOT_MEMORY
                || slot == larp_shader::emit::SLOT_RECORDS
        };
        let both_use_sys_srv = |slot: u8| -> bool {
            compute.is_none()
                && stages.len() >= 2
                && is_shared_sys_srv(slot)
                && stages.iter().all(|&(s, _, q)| {
                    translation(s, q, fallback).is_some_and(|tr| tr.host.root_srvs.contains(&slot))
                })
        };
        let mut shared_sys_srvs: Vec<(u8, u32)> = Vec::new();

        // The root signature the translated shaders' bindings define.
        let mut params: Vec<D3D12_ROOT_PARAMETER1> = Vec::new();
        // The ranges table parameters point at, alive until the root
        // signature is made.
        let mut ranges: Vec<Box<D3D12_DESCRIPTOR_RANGE1>> = Vec::new();
        let mut samplers = Vec::new();
        // Where the driver keeps the static samplers (`super::samplers`).
        let mut places: Vec<u8> = Vec::new();
        let mut bound = Vec::new();
        for &(shader, visibility, quad) in &stages {
            let translated = translation(shader, quad, fallback)?;
            let t = &translated.host;
            let stage_fallback = fallback && !quad && shader.translated().is_some_and(|t| t.replaced);
            let mut stage = Stage {
                shader: shader.clone(),
                user_data: None,
                root_cbvs: Vec::new(),
                root_srvs: Vec::new(),
                root_uavs: Vec::new(),
                walks_listed: !t.root_srvs.iter().any(|&s| larp_shader::emit::sites::is_rtas_slot(s))
                    && u64::from_str_radix(&shader.hash, 16).is_ok_and(larp_shader::emit::sites::listed),
                heap_structures: !stage_fallback && crate::shader_replace::heap_structures(&shader.hash),
                quad,
                fallback: stage_fallback,
                plan: translated.plan(),
            };
            let dwords = t.user_data_dwords();
            if dwords > 0 {
                stage.user_data = Some((params.len() as u32, dwords));
                params.push(D3D12_ROOT_PARAMETER1 {
                    ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
                    Anonymous: D3D12_ROOT_PARAMETER1_0 {
                        Constants: D3D12_ROOT_CONSTANTS {
                            ShaderRegister: 0,
                            RegisterSpace: USER_DATA_SPACE,
                            Num32BitValues: dwords,
                        },
                    },
                    ShaderVisibility: visibility,
                });
            }
            for (slots, kind, out) in [
                (
                    &t.root_cbvs,
                    D3D12_ROOT_PARAMETER_TYPE_CBV,
                    &mut stage.root_cbvs,
                ),
                (
                    &t.root_srvs,
                    D3D12_ROOT_PARAMETER_TYPE_SRV,
                    &mut stage.root_srvs,
                ),
                (
                    &t.root_uavs,
                    D3D12_ROOT_PARAMETER_TYPE_UAV,
                    &mut stage.root_uavs,
                ),
            ] {
                for &slot in slots {
                    if !rooted && slot == larp_shader::emit::SLOT_RECORDS {
                        continue;
                    }
                    let uav = kind == D3D12_ROOT_PARAMETER_TYPE_UAV;
                    // A one-view table: the title's root UAVs, a view of
                    // the buffer's host copy whose size bounds the shader's
                    // writes, and our table lists (`SLOT_TABLES`), which the
                    // view of the scratch chunk bounds. Everything else is a
                    // root descriptor: the title's root SRVs and constant
                    // views, at their bytes in the host copy
                    // (`crate::draw`), and ours (the tables of strides and
                    // of raw view shifts, the directory of title memory by
                    // address and its fault notes, ray tracing's). TENSOR: the
                    // table of raw view shifts is a one-view table for a compute
                    // program (`shift_table`).
                    let shifts = slot == larp_shader::emit::SLOT_SHIFTS && shift_table(compute.is_some());
                    let tabled = if uav {
                        !(slot == larp_shader::emit::SLOT_FAULTS
                            || slot == larp_shader::emit::sites::SLOT_RT_COUNTS
                            || crate::rt::is_positions_slot(slot))
                    } else {
                        kind == D3D12_ROOT_PARAMETER_TYPE_SRV && (slot == larp_shader::emit::SLOT_TABLES || shifts)
                    };
                    if tabled {
                        // Descriptors for both `SLOT_TABLES` and root UAV
                        // one-view tables are written before
                        // `Set*RootDescriptorTable` and held in `self.dynamic`
                        // until GPU execution finishes (never volatile). For
                        // `SLOT_TABLES`, the scratch chunk is CPU-written
                        // before `ExecuteCommandLists` and read-only on the
                        // GPU, unlocking scalar/uniform constant-cache loads
                        // on NVIDIA Ampere.
                        // The shifts are written by the CPU while earlier lists run.
                        let range_flags = if uav || shifts {
                            D3D12_DESCRIPTOR_RANGE_FLAG_DATA_VOLATILE
                        } else {
                            D3D12_DESCRIPTOR_RANGE_FLAG_DATA_STATIC_WHILE_SET_AT_EXECUTE
                        };
                        ranges.push(Box::new(D3D12_DESCRIPTOR_RANGE1 {
                            RangeType: if uav {
                                D3D12_DESCRIPTOR_RANGE_TYPE_UAV
                            } else {
                                D3D12_DESCRIPTOR_RANGE_TYPE_SRV
                            },
                            NumDescriptors: 1,
                            BaseShaderRegister: u32::from(slot),
                            RegisterSpace: ROOT_CBV_SPACE,
                            Flags: range_flags,
                            OffsetInDescriptorsFromTableStart: 0,
                        }));
                        let range: *const D3D12_DESCRIPTOR_RANGE1 = &**ranges.last()?;
                        out.push((slot, params.len() as u32));
                        params.push(D3D12_ROOT_PARAMETER1 {
                            ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                            Anonymous: D3D12_ROOT_PARAMETER1_0 {
                                DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE1 {
                                    NumDescriptorRanges: 1,
                                    pDescriptorRanges: range,
                                },
                            },
                            ShaderVisibility: visibility,
                        });
                        continue;
                    }
                    if kind == D3D12_ROOT_PARAMETER_TYPE_SRV && both_use_sys_srv(slot) {
                        if let Some(&(_, param)) = shared_sys_srvs.iter().find(|&&(s, _)| s == slot) {
                            out.push((slot, param));
                            continue;
                        }
                        let param = params.len() as u32;
                        shared_sys_srvs.push((slot, param));
                        out.push((slot, param));
                        params.push(D3D12_ROOT_PARAMETER1 {
                            ParameterType: kind,
                            Anonymous: D3D12_ROOT_PARAMETER1_0 {
                                Descriptor: D3D12_ROOT_DESCRIPTOR1 {
                                    ShaderRegister: u32::from(slot),
                                    RegisterSpace: ROOT_CBV_SPACE,
                                    Flags: D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE,
                                },
                            },
                            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
                        });
                        continue;
                    }
                    let desc_flags = if kind == D3D12_ROOT_PARAMETER_TYPE_CBV {
                        D3D12_ROOT_DESCRIPTOR_FLAG_DATA_STATIC_WHILE_SET_AT_EXECUTE
                    } else if kind == D3D12_ROOT_PARAMETER_TYPE_SRV {
                        if is_shared_sys_srv(slot) {
                            // CPU-written asynchronously while GPU executes.
                            D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE
                        } else if larp_shader::emit::sites::is_rtas_slot(slot) || !any_stage_stores {
                            D3D12_ROOT_DESCRIPTOR_FLAG_DATA_STATIC_WHILE_SET_AT_EXECUTE
                        } else {
                            D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE
                        }
                    } else {
                        D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE
                    };
                    out.push((slot, params.len() as u32));
                    params.push(D3D12_ROOT_PARAMETER1 {
                        ParameterType: kind,
                        Anonymous: D3D12_ROOT_PARAMETER1_0 {
                            Descriptor: D3D12_ROOT_DESCRIPTOR1 {
                                ShaderRegister: u32::from(slot),
                                RegisterSpace: ROOT_CBV_SPACE,
                                Flags: desc_flags,
                            },
                        },
                        ShaderVisibility: visibility,
                    });
                }
            }
            places.extend(super::samplers::places(&host.device, &t.static_samplers));
            for (n, s) in t.static_samplers.iter().enumerate() {
                samplers.push(D3D12_STATIC_SAMPLER_DESC {
                    Filter: D3D12_FILTER(s.filter as i32),
                    AddressU: D3D12_TEXTURE_ADDRESS_MODE(s.address[0] as i32),
                    AddressV: D3D12_TEXTURE_ADDRESS_MODE(s.address[1] as i32),
                    AddressW: D3D12_TEXTURE_ADDRESS_MODE(s.address[2] as i32),
                    MipLODBias: s.mip_lod_bias,
                    MaxAnisotropy: s.max_anisotropy,
                    ComparisonFunc: D3D12_COMPARISON_FUNC(s.comparison as i32),
                    BorderColor: D3D12_STATIC_BORDER_COLOR(s.border as i32),
                    MinLOD: s.min_lod,
                    MaxLOD: s.max_lod,
                    ShaderRegister: n as u32,
                    RegisterSpace: SAMPLER_SPACE,
                    ShaderVisibility: visibility,
                });
            }
            bound.push(stage);
        }
        // TENSOR: more than D3D12 takes, for the root view of the title's heap: as without it.
        if rooted && root_dwords(&params) > 64 && stages.iter().any(|&(s, _, quad)| reads_records(s, quad)) {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| {
                tracing::warn!(?shaders, "host root signature: no room for the root view of the title's heap, made without (said once)");
            });
            return Self::build(shaders, g, quad, fallback, false);
        }
        let has_pixel = stages.iter().any(|&(_, vis, _)| vis == D3D12_SHADER_VISIBILITY_PIXEL);
        let zero_gs_rect = compute.is_none()
            && mesh.is_none()
            && g.is_some_and(|g| g.topology.0 == RECTANGLES)
            && stages.first().is_some_and(|&(vs_shader, _, vs_quad)| {
                let Some(vs_t) = translation(vs_shader, vs_quad, fallback) else {
                    return false;
                };
                let ps_dxil = dxils.get(1).and_then(|o| o.as_deref());
                zero_gs_rect_eligible(&vs_shader.hash, vs_t.replaced, dxils[0].as_deref().unwrap_or(&[]), ps_dxil)
            });
        let has_inputs =
            compute.is_none() && mesh.is_none() && !zero_gs_rect && g.is_some_and(|g| !g.inputs.is_empty());
        let flags = root_flags(compute.is_some(), mesh.is_some(), has_pixel, has_inputs, host.mesh_shaders());
        let (root, root_blob) = match root_signature(&host.device, &params, &samplers, flags) {
            Ok(root) => root,
            Err(e) if can_fallback => {
                tracing::warn!(
                    error = %e,
                    ?shaders,
                    "host root signature: refused with a shader replacement, retrying with the translation"
                );
                return Self::build(shaders, g, quad, true, rooted);
            }
            Err(e) => {
                tracing::warn!(error = %e, ?shaders, "host root signature: refused");
                return None;
            }
        };
        // Only names the cached blobs from here on.
        let root_blob: Cow<'_, [u8]> = if places.is_empty() {
            Cow::Borrowed(&root_blob)
        } else {
            let mut combined = Vec::with_capacity(root_blob.len() + places.len());
            combined.extend_from_slice(&root_blob);
            combined.extend_from_slice(&places);
            Cow::Owned(combined)
        };
        let code = |i: usize| {
            dxils.get(i).and_then(|o| o.as_deref()).map_or(
                D3D12_SHADER_BYTECODE::default(),
                |bytes| D3D12_SHADER_BYTECODE {
                    pShaderBytecode: bytes.as_ptr().cast(),
                    BytecodeLength: bytes.len(),
                },
            )
        };
        if compute.is_some() {
            let desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
                // SAFETY: a borrowed pointer the description never releases.
                pRootSignature: unsafe { std::mem::transmute_copy(&root) },
                CS: code(0),
                ..Default::default()
            };
            let name = super::blobs::name("compute", &root_blob, &[code_bytes(&code(0))], "");
            // Before the host compiles it: a crash in the driver's compiler
            // leaves this line without the "made" line after it.
            tracing::trace!(?shaders, "host pipeline: creating");
            let made = super::blobs::pipeline(
                &name,
                "compute",
                // SAFETY: the description points at live data; the cached
                // blob outlives the call.
                |cached| unsafe {
                    host.device.CreateComputePipelineState(&*with_cached(&desc, cached, |d, c| d.CachedPSO = c))
                },
            );
            let pso = match made {
                Ok(pso) => pso,
                // Its blob is on disk: not made now (`super::blobs::unless_on_disk`).
                Err(_) if super::blobs::passed_over() => return None,
                Err(e) if can_fallback => {
                    tracing::warn!(
                        error = %e,
                        ?shaders,
                        "host pipeline: refused with a shader replacement, retrying with the translation"
                    );
                    host.log_messages();
                    return Self::build(shaders, g, quad, true, rooted);
                }
                Err(e) => {
                    tracing::warn!(error = %e, ?shaders, "host pipeline: refused");
                    host.log_messages();
                    return None;
                }
            };
            tracing::trace!(?shaders, "host pipeline: made");
            crate::host::name(&pso, || format!("{shaders:?}"));
            let group_base = bound.first().and_then(|stage| {
                let (param, _) = stage.user_data?;
                let base = larp_shader::RootType::Other(larp_shader::emit::USER_GROUP_BASE);
                let word = stage.translated().host.user_data.iter().find(|u| u.root == base)?;
                Some((param, word.index))
            });
            let pso_unk = pso.cast::<windows::core::IUnknown>().ok();
            let root_unk = root.cast::<windows::core::IUnknown>().ok();
            return Some(HostPipeline {
                compute: true,
                mesh: false,
                pso,
                root,
                pso_unk,
                root_unk,
                first_bind: FirstBind::default(),
                coarse: Default::default(),
                stages: bound,
                name: format!("{shaders:?}").into(),
                slots: 0,
                inputs: Arc::from([]),
                input_ranges: [(0, 0); 32],
                rects: RectMode::None,
                state: String::new(),
                samples: 1,
                sample_mask: u32::MAX,
                quad_stage: false,
                card_name: std::sync::OnceLock::new(),
                group_base,
                second: None,
            });
        }
        let Some(g) = g else {
            return refuse("graphics state not kept (plain description)", shaders);
        };
        let depth_bounds = if g.depth_bounds {
            if host.depth_bounds() {
                true
            } else {
                static SEEN: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
                if SEEN.fetch_add(1, std::sync::atomic::Ordering::Relaxed) < 4 {
                    tracing::warn!(
                        "depth bounds test: a pipeline enables it and the host GPU does not support it, its draws pass \
                         at every depth"
                    );
                }
                false
            }
        } else {
            false
        };
        // The variant's sample mask: all enabled, the quad mask in its place.
        let sample_mask = if quad { u32::MAX } else { g.sample_mask };
        let state: Cow<'_, str> = if quad {
            Cow::Owned(format!("{} quad mask", g.describe()))
        } else {
            Cow::Borrowed(g.describe())
        };
        if mesh.is_some() {
            // "triangles": the stream names its topology (`mesh_pipeline`).
            let name = super::blobs::name(
                "mesh triangles",
                &root_blob,
                &[code_bytes(&code(0)), code_bytes(&code(1))],
                &state,
            );
            // Before the host compiles it: a crash in the driver's compiler
            // leaves this line without the "made" line after it.
            tracing::trace!(?shaders, "host pipeline: creating");
            let pso = match mesh_pipeline(&host.device, &root, code(0), code(1), g, sample_mask, depth_bounds, &name) {
                Ok(pso) => pso,
                // Its blob is on disk: not made now (`super::blobs::unless_on_disk`).
                Err(_) if super::blobs::passed_over() => return None,
                Err(e) if can_fallback => {
                    tracing::warn!(
                        error = %e,
                        ?shaders,
                        "host mesh pipeline: refused with a shader replacement, retrying with the translation"
                    );
                    host.log_messages();
                    return Self::build(shaders, Some(g), quad, true, rooted);
                }
                Err(e) => {
                    tracing::warn!(error = %e, ?shaders, "host mesh pipeline: refused");
                    host.log_messages();
                    return None;
                }
            };
            tracing::trace!(?shaders, "host mesh pipeline: made");
            crate::host::name(&pso, || format!("{shaders:?}"));
            let pso_unk = pso.cast::<windows::core::IUnknown>().ok();
            let root_unk = root.cast::<windows::core::IUnknown>().ok();
            return Some(HostPipeline {
                compute: false,
                mesh: true,
                pso,
                root,
                pso_unk,
                root_unk,
                first_bind: FirstBind::default(),
                coarse: Default::default(),
                stages: bound,
                name: format!("{shaders:?}").into(),
                slots: 0,
                inputs: Arc::from([]),
                input_ranges: [(0, 0); 32],
                rects: RectMode::None,
                state: String::new(),
                samples: g.samples.Count.max(1),
                sample_mask: g.sample_mask,
                quad_stage: quad_stage.is_some(),
                card_name: std::sync::OnceLock::new(),
                group_base: None,
                second: None,
            });
        }

        // A pipeline the title makes for rectangles gets a geometry stage
        // that completes each one from the three vertices the vertex
        // shader made — unless a zero-GS vertex replacement is active and
        // expands each rectangle directly into two CCW triangles (`3 -> 6`
        // vertices), eliminating NVIDIA Ampere's GS VPC/serializer overhead.
        let mut rect_gs = None;
        if g.topology.0 == RECTANGLES && !zero_gs_rect {
            let vs = dxils[0].as_deref()?;
            match larp_shader::emit::rect_list_gs(vs, dxils.get(1).and_then(|o| o.as_deref())) {
                Ok(gs) => rect_gs = Some(gs),
                Err(e) => tracing::warn!(error = %e, ?shaders, "rectangle geometry stage: not made, the draws fall back"),
            }
        } else if zero_gs_rect {
            tracing::debug!(?shaders, "host pipeline: zero-GS TOPO(19) rectangle expansion active");
        }
        let mut desc = D3D12_GRAPHICS_PIPELINE_STATE_DESC {
            // SAFETY: a borrowed pointer the description never releases.
            pRootSignature: unsafe { std::mem::transmute_copy(&root) },
            VS: code(0),
            PS: code(1),
            GS: rect_gs.as_ref().map_or(D3D12_SHADER_BYTECODE::default(), |gs| {
                D3D12_SHADER_BYTECODE {
                    pShaderBytecode: gs.as_ptr().cast(),
                    BytecodeLength: gs.len(),
                }
            }),
            BlendState: host_blend(&g.blend, &g.targets),
            SampleMask: sample_mask,
            RasterizerState: g.rasterizer,
            DepthStencilState: g.depth,
            InputLayout: if zero_gs_rect {
                D3D12_INPUT_LAYOUT_DESC::default()
            } else {
                D3D12_INPUT_LAYOUT_DESC {
                    pInputElementDescs: g.inputs.as_ptr(),
                    NumElements: g.inputs.len() as u32,
                }
            },
            IBStripCutValue: g.strip_cut,
            // The console's rectangle and quad types draw as triangles on
            // the host (see `draw`).
            PrimitiveTopologyType: match g.topology.0 {
                RECTANGLES | QUADS => D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
                _ => g.topology,
            },
            NumRenderTargets: g.targets.NumRenderTargets,
            RTVFormats: g.targets.RTFormats,
            DSVFormat: g.depth_format,
            SampleDesc: g.samples,
            ..Default::default()
        };
        // A pipeline with the geometry stage or zero-GS rectangle expansion
        // has a name of its own on disk; the others keep theirs.
        let name = |gs: Option<&Vec<u8>>| match gs {
            Some(gs) => super::blobs::name(
                "graphics rectangles",
                &root_blob,
                &[code_bytes(&code(0)), code_bytes(&code(1)), &gs[..]],
                &state,
            ),
            None if zero_gs_rect => super::blobs::name(
                "graphics rectangles zero-gs",
                &root_blob,
                &[code_bytes(&code(0)), code_bytes(&code(1))],
                &state,
            ),
            None => super::blobs::name(
                "graphics",
                &root_blob,
                &[code_bytes(&code(0)), code_bytes(&code(1))],
                &state,
            ),
        };
        let make = |desc: &D3D12_GRAPHICS_PIPELINE_STATE_DESC, name: &str| {
            if depth_bounds {
                return graphics_depth_bounds_pipeline(&host.device, &root, desc, g.depth1(), name);
            }
            super::blobs::pipeline(
                name,
                "graphics",
                // SAFETY: the description points at live data; the cached
                // blob outlives the call.
                |cached| unsafe {
                    host.device.CreateGraphicsPipelineState(&*with_cached(desc, cached, |d, c| d.CachedPSO = c))
                },
            )
        };
        // Before the host compiles it: a crash in the driver's compiler
        // leaves this line without the "made" line after it.
        tracing::trace!(?shaders, "host pipeline: creating");
        let mut made = make(&desc, &name(rect_gs.as_ref()));
        if made.is_err() && super::blobs::passed_over() {
            // Its blob is on disk: not made now (`super::blobs::unless_on_disk`).
            return None;
        }
        if made.is_err() && rect_gs.is_some() {
            // The host refused the geometry stage: once more without it.
            tracing::warn!(?shaders, "host pipeline: refused with the rectangle geometry stage, made again without it");
            host.log_messages();
            desc.GS = D3D12_SHADER_BYTECODE::default();
            rect_gs = None;
            made = make(&desc, &name(None));
        }
        let pso = match made {
            Ok(pso) => pso,
            Err(e) if can_fallback => {
                tracing::warn!(
                    error = %e,
                    ?shaders,
                    "host pipeline: refused with a shader replacement, retrying with the translation"
                );
                host.log_messages();
                return Self::build(shaders, Some(g), quad, true, rooted);
            }
            Err(e) => {
                tracing::warn!(error = %e, ?shaders, "host pipeline: refused");
                host.log_messages();
                return None;
            }
        };
        tracing::trace!(?shaders, "host pipeline: made");
        crate::host::name(&pso, || format!("{shaders:?}"));
        tracing::trace!(
            ?shaders,
            depth = ?g.depth,
            depth_bounds,
            dsv = g.depth_format.0,
            targets = ?&g.targets.RTFormats[..g.targets.NumRenderTargets.min(8) as usize],
            blend = ?g.blend.RenderTarget[0],
            cull = g.rasterizer.CullMode.0,
            "host pipeline: graphics state"
        );
        let (inputs, input_ranges) = input_layout(if zero_gs_rect { Vec::new() } else { g.elements() });
        let pso_unk = pso.cast::<windows::core::IUnknown>().ok();
        let root_unk = root.cast::<windows::core::IUnknown>().ok();
        Some(HostPipeline {
            compute: false,
            mesh: false,
            pso,
            root,
            pso_unk,
            root_unk,
            first_bind: FirstBind::default(),
            coarse: Default::default(),
            stages: bound,
            name: format!("{shaders:?}").into(),
            slots: if zero_gs_rect { 0 } else { g.slots() },
            inputs,
            input_ranges,
            rects: if zero_gs_rect {
                RectMode::ExpandTriangles
            } else if rect_gs.is_some() {
                RectMode::GeometryShader
            } else {
                RectMode::None
            },
            samples: g.samples.Count.max(1),
            sample_mask: g.sample_mask,
            quad_stage: quad_stage.is_some(),
            card_name: std::sync::OnceLock::new(),
            group_base: None,
            second: None,
            state: {
                let (d, r, b) = (&g.depth, &g.rasterizer, &g.blend.RenderTarget[0]);
                let face = |f: &D3D12_DEPTH_STENCILOP_DESC| {
                    format!(
                        "fail {} depth-fail {} pass {} func {}",
                        f.StencilFailOp.0, f.StencilDepthFailOp.0, f.StencilPassOp.0, f.StencilFunc.0
                    )
                };
                let bounds = if depth_bounds { " bounds true" } else { "" };
                format!(
                    "depth {} write {} func {}{bounds}; stencil {} read {:#x} write {:#x} front [{}] back [{}]; cull {} front-ccw {}; blend {} src {} dst {} op {} mask {:#x}",
                    d.DepthEnable.as_bool(),
                    d.DepthWriteMask.0,
                    d.DepthFunc.0,
                    d.StencilEnable.as_bool(),
                    d.StencilReadMask,
                    d.StencilWriteMask,
                    face(&d.FrontFace),
                    face(&d.BackFace),
                    r.CullMode.0,
                    r.FrontCounterClockwise.as_bool(),
                    b.BlendEnable.as_bool(),
                    b.SrcBlend.0,
                    b.DestBlend.0,
                    b.BlendOp.0,
                    b.RenderTargetWriteMask
                )
            },
        })
    }
}

/// The host's cached pipeline in `cached` (none: an empty one), as a
/// description or a stream gives it at creation (`pipeline::blobs`).
fn cached_pso(cached: Option<&[u8]>) -> D3D12_CACHED_PIPELINE_STATE {
    cached.map_or(D3D12_CACHED_PIPELINE_STATE::default(), |bytes| D3D12_CACHED_PIPELINE_STATE {
        pCachedBlob: bytes.as_ptr().cast(),
        CachedBlobSizeInBytes: bytes.len(),
    })
}

/// A copy of `desc` with `cached` set in it by `set` (`pipeline::blobs`).
/// Bit for bit, and never dropped: the description's root signature is a
/// borrowed pointer that neither copy releases.
fn with_cached<D>(
    desc: &D,
    cached: Option<&[u8]>,
    set: impl FnOnce(&mut D, D3D12_CACHED_PIPELINE_STATE),
) -> std::mem::ManuallyDrop<D> {
    // SAFETY: a plain description; the copy is never dropped (above).
    let mut copy = std::mem::ManuallyDrop::new(unsafe { std::ptr::read(desc) });
    set(&mut copy, cached_pso(cached));
    copy
}

/// A stream subobject: its type, then its description, pointer-aligned.
#[repr(C, align(8))]
struct Sub<T>(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE, T);

fn stream_pipeline<S>(
    device: &ID3D12Device,
    stream: &mut S,
    name: &str,
    kind: &str,
) -> windows::core::Result<ID3D12PipelineState> {
    use windows::core::Interface;
    /// The stream with a cached pipeline after its subobjects
    /// (`pipeline::blobs`).
    #[repr(C)]
    struct Cached<S> {
        stream: std::mem::ManuallyDrop<S>,
        cached: Sub<D3D12_CACHED_PIPELINE_STATE>,
    }
    let desc = D3D12_PIPELINE_STATE_STREAM_DESC {
        SizeInBytes: size_of::<S>(),
        pPipelineStateSubobjectStream: std::ptr::from_mut(stream).cast(),
    };
    let device = device.cast::<ID3D12Device2>()?;
    super::blobs::pipeline(
        name,
        kind,
        |cached| match cached {
            // SAFETY: the stream holds whole subobjects pointing at live data.
            None => unsafe { device.CreatePipelineState(&desc) },
            Some(_) => {
                let mut with = Cached {
                    // SAFETY: subobjects of plain data and borrowed
                    // pointers, copied bit for bit and never dropped.
                    stream: std::mem::ManuallyDrop::new(unsafe { std::ptr::read(&*stream) }),
                    cached: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_CACHED_PSO, cached_pso(cached)),
                };
                let desc = D3D12_PIPELINE_STATE_STREAM_DESC {
                    SizeInBytes: size_of::<Cached<S>>(),
                    pPipelineStateSubobjectStream: std::ptr::from_mut(&mut with).cast(),
                };
                // SAFETY: as above; the cached blob outlives the call.
                unsafe { device.CreatePipelineState(&desc) }
            }
        },
    )
}

/// A graphics pipeline enabling the depth bounds test: `D3D12_GRAPHICS_PIPELINE_STATE_DESC`
/// has no field for `DepthBoundsTestEnable`, so it is created and loaded as a
/// pipeline-state stream with `DEPTH_STENCIL1`.
fn graphics_depth_bounds_pipeline(
    device: &ID3D12Device,
    root: &ID3D12RootSignature,
    d: &D3D12_GRAPHICS_PIPELINE_STATE_DESC,
    depth: D3D12_DEPTH_STENCIL_DESC1,
    name: &str,
) -> windows::core::Result<ID3D12PipelineState> {
    use windows::core::Interface;
    #[repr(C)]
    struct Stream {
        root: Sub<*mut std::ffi::c_void>,
        vs: Sub<D3D12_SHADER_BYTECODE>,
        ps: Sub<D3D12_SHADER_BYTECODE>,
        blend: Sub<D3D12_BLEND_DESC>,
        mask: Sub<u32>,
        raster: Sub<D3D12_RASTERIZER_DESC>,
        depth: Sub<D3D12_DEPTH_STENCIL_DESC1>,
        input: Sub<D3D12_INPUT_LAYOUT_DESC>,
        strip_cut: Sub<D3D12_INDEX_BUFFER_STRIP_CUT_VALUE>,
        topology: Sub<D3D12_PRIMITIVE_TOPOLOGY_TYPE>,
        targets: Sub<D3D12_RT_FORMAT_ARRAY>,
        dsv: Sub<DXGI_FORMAT>,
        samples: Sub<DXGI_SAMPLE_DESC>,
    }
    #[repr(C)]
    struct StreamGs {
        base: Stream,
        gs: Sub<D3D12_SHADER_BYTECODE>,
    }
    let targets = D3D12_RT_FORMAT_ARRAY {
        RTFormats: d.RTVFormats,
        NumRenderTargets: d.NumRenderTargets,
    };
    let base = Stream {
        root: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_ROOT_SIGNATURE, root.as_raw()),
        vs: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_VS, d.VS),
        ps: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PS, d.PS),
        blend: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_BLEND, d.BlendState),
        mask: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_MASK, d.SampleMask),
        raster: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RASTERIZER, d.RasterizerState),
        depth: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL1, depth),
        input: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_INPUT_LAYOUT, d.InputLayout),
        strip_cut: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_IB_STRIP_CUT_VALUE, d.IBStripCutValue),
        topology: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PRIMITIVE_TOPOLOGY, d.PrimitiveTopologyType),
        targets: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RENDER_TARGET_FORMATS, targets),
        dsv: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL_FORMAT, d.DSVFormat),
        samples: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_DESC, d.SampleDesc),
    };
    if d.GS.pShaderBytecode.is_null() {
        let mut stream = base;
        stream_pipeline(device, &mut stream, name, "graphics")
    } else {
        let mut stream = StreamGs {
            base,
            gs: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_GS, d.GS),
        };
        stream_pipeline(device, &mut stream, name, "graphics")
    }
}

/// A mesh pipeline from the title's graphics state: the pipeline-state
/// stream form (no input layout).
///
/// The stream names a triangle topology, which D3D12 does not need for a
/// mesh shader but the debug layer wants to agree with the shader (1323).
/// The translation makes triangle mesh shaders only (`mesh_prologue`
/// refuses others).
fn mesh_pipeline(
    device: &ID3D12Device,
    root: &ID3D12RootSignature,
    ms: D3D12_SHADER_BYTECODE,
    ps: D3D12_SHADER_BYTECODE,
    g: &GraphicsState,
    sample_mask: u32,
    depth_bounds: bool,
    name: &str,
) -> windows::core::Result<ID3D12PipelineState> {
    use windows::core::Interface;
    #[repr(C)]
    struct Stream<D> {
        root: Sub<*mut std::ffi::c_void>,
        ms: Sub<D3D12_SHADER_BYTECODE>,
        ps: Sub<D3D12_SHADER_BYTECODE>,
        blend: Sub<D3D12_BLEND_DESC>,
        mask: Sub<u32>,
        raster: Sub<D3D12_RASTERIZER_DESC>,
        depth: Sub<D>,
        targets: Sub<D3D12_RT_FORMAT_ARRAY>,
        dsv: Sub<DXGI_FORMAT>,
        samples: Sub<DXGI_SAMPLE_DESC>,
        topology: Sub<D3D12_PRIMITIVE_TOPOLOGY_TYPE>,
    }
    let build = |depth: Sub<_>| {
        let mut stream = Stream {
            root: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_ROOT_SIGNATURE, root.as_raw()),
            ms: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_MS, ms),
            ps: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PS, ps),
            blend: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_BLEND, host_blend(&g.blend, &g.targets)),
            mask: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_MASK, sample_mask),
            raster: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RASTERIZER, g.rasterizer),
            depth,
            targets: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RENDER_TARGET_FORMATS, g.targets),
            dsv: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL_FORMAT, g.depth_format),
            samples: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_DESC, g.samples),
            topology: Sub(
                D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PRIMITIVE_TOPOLOGY,
                D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
            ),
        };
        stream_pipeline(device, &mut stream, name, "mesh")
    };
    if depth_bounds {
        let mut stream = Stream {
            root: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_ROOT_SIGNATURE, root.as_raw()),
            ms: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_MS, ms),
            ps: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PS, ps),
            blend: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_BLEND, host_blend(&g.blend, &g.targets)),
            mask: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_MASK, sample_mask),
            raster: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RASTERIZER, g.rasterizer),
            depth: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL1, g.depth1()),
            targets: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RENDER_TARGET_FORMATS, g.targets),
            dsv: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL_FORMAT, g.depth_format),
            samples: Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_SAMPLE_DESC, g.samples),
            topology: Sub(
                D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PRIMITIVE_TOPOLOGY,
                D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
            ),
        };
        stream_pipeline(device, &mut stream, name, "mesh")
    } else {
        build(Sub(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL, g.depth))
    }
}

/// The bytes of shader code (none for an absent stage).
fn code_bytes<'a>(code: &'a D3D12_SHADER_BYTECODE) -> &'a [u8] {
    if code.pShaderBytecode.is_null() {
        return &[];
    }
    // SAFETY: a translation's own bytes, alive while its shader is.
    unsafe { std::slice::from_raw_parts(code.pShaderBytecode.cast::<u8>(), code.BytecodeLength) }
}

/// Root signature flags tailored to the active stages of the pipeline.
/// Denying unused stages lets NVIDIA's driver omit per-stage root-argument
/// state updates and avoid IA setup on mesh or input-less vertex draws.
fn root_flags(
    compute: bool,
    mesh: bool,
    has_pixel: bool,
    has_inputs: bool,
    mesh_shaders: bool,
) -> D3D12_ROOT_SIGNATURE_FLAGS {
    let mut flags = D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED
        | D3D12_ROOT_SIGNATURE_FLAG_SAMPLER_HEAP_DIRECTLY_INDEXED;
    if compute {
        return flags;
    }
    flags |= D3D12_ROOT_SIGNATURE_FLAG_DENY_HULL_SHADER_ROOT_ACCESS
        | D3D12_ROOT_SIGNATURE_FLAG_DENY_DOMAIN_SHADER_ROOT_ACCESS
        | D3D12_ROOT_SIGNATURE_FLAG_DENY_GEOMETRY_SHADER_ROOT_ACCESS;
    if mesh {
        flags |= D3D12_ROOT_SIGNATURE_FLAG_DENY_VERTEX_SHADER_ROOT_ACCESS
            | D3D12_ROOT_SIGNATURE_FLAG_DENY_AMPLIFICATION_SHADER_ROOT_ACCESS;
    } else {
        if has_inputs {
            flags |= D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT;
        }
        if mesh_shaders {
            flags |= D3D12_ROOT_SIGNATURE_FLAG_DENY_AMPLIFICATION_SHADER_ROOT_ACCESS
                | D3D12_ROOT_SIGNATURE_FLAG_DENY_MESH_SHADER_ROOT_ACCESS;
        }
    }
    if !has_pixel {
        flags |= D3D12_ROOT_SIGNATURE_FLAG_DENY_PIXEL_SHADER_ROOT_ACCESS;
    }
    flags
}

#[derive(Hash, PartialEq, Eq)]
enum RootParamKey {
    Constants { reg: u32, space: u32, count: u32, vis: i32 },
    Descriptor { kind: i32, reg: u32, space: u32, flags: i32, vis: i32 },
    Table1 { range_type: i32, reg: u32, space: u32, flags: i32, vis: i32 },
}

#[derive(Hash, PartialEq, Eq)]
struct StaticSamplerKey {
    filter: i32,
    address: [i32; 3],
    mip_lod_bias: u32,
    max_anisotropy: u32,
    comparison: i32,
    border: i32,
    min_lod: u32,
    max_lod: u32,
    reg: u32,
    space: u32,
    vis: i32,
}

#[derive(Hash, PartialEq, Eq)]
struct RootKey {
    device: usize,
    flags: i32,
    params: Vec<RootParamKey>,
    samplers: Vec<StaticSamplerKey>,
}

struct CachedRoot(ID3D12RootSignature, Arc<[u8]>);
// SAFETY: D3D12 root signatures are immutable, free-threaded COM objects.
unsafe impl Send for CachedRoot {}
// SAFETY: as above.
unsafe impl Sync for CachedRoot {}

static ROOT_CACHE: RwLock<Option<HashMap<RootKey, CachedRoot>>> = RwLock::new(None);

fn root_key(
    device: &ID3D12Device,
    params: &[D3D12_ROOT_PARAMETER1],
    samplers: &[D3D12_STATIC_SAMPLER_DESC],
    flags: D3D12_ROOT_SIGNATURE_FLAGS,
) -> RootKey {
    let params = params
        .iter()
        .map(|p| {
            // SAFETY: union arm matches `p.ParameterType`; single-range tables
            // point to live `D3D12_DESCRIPTOR_RANGE1` owned by our caller.
            unsafe {
                match p.ParameterType {
                    D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS => {
                        let c = p.Anonymous.Constants;
                        RootParamKey::Constants {
                            reg: c.ShaderRegister,
                            space: c.RegisterSpace,
                            count: c.Num32BitValues,
                            vis: p.ShaderVisibility.0,
                        }
                    }
                    D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE => {
                        let t = p.Anonymous.DescriptorTable;
                        let r = *t.pDescriptorRanges;
                        RootParamKey::Table1 {
                            range_type: r.RangeType.0,
                            reg: r.BaseShaderRegister,
                            space: r.RegisterSpace,
                            flags: r.Flags.0,
                            vis: p.ShaderVisibility.0,
                        }
                    }
                    kind => {
                        let d = p.Anonymous.Descriptor;
                        RootParamKey::Descriptor {
                            kind: kind.0,
                            reg: d.ShaderRegister,
                            space: d.RegisterSpace,
                            flags: d.Flags.0,
                            vis: p.ShaderVisibility.0,
                        }
                    }
                }
            }
        })
        .collect();
    let samplers = samplers
        .iter()
        .map(|s| StaticSamplerKey {
            filter: s.Filter.0,
            address: [s.AddressU.0, s.AddressV.0, s.AddressW.0],
            mip_lod_bias: s.MipLODBias.to_bits(),
            max_anisotropy: s.MaxAnisotropy,
            comparison: s.ComparisonFunc.0,
            border: s.BorderColor.0,
            min_lod: s.MinLOD.to_bits(),
            max_lod: s.MaxLOD.to_bits(),
            reg: s.ShaderRegister,
            space: s.RegisterSpace,
            vis: s.ShaderVisibility.0,
        })
        .collect();
    RootKey { device: device.as_raw() as usize, flags: flags.0, params, samplers }
}

fn root_signature(
    device: &ID3D12Device,
    params: &[D3D12_ROOT_PARAMETER1],
    samplers: &[D3D12_STATIC_SAMPLER_DESC],
    flags: D3D12_ROOT_SIGNATURE_FLAGS,
) -> windows::core::Result<(ID3D12RootSignature, Arc<[u8]>)> {
    let key = root_key(device, params, samplers, flags);
    if let Some(cached) = ROOT_CACHE
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .as_ref()
        .and_then(|map| map.get(&key))
    {
        return Ok((cached.0.clone(), cached.1.clone()));
    }
    let desc = D3D12_VERSIONED_ROOT_SIGNATURE_DESC {
        Version: windows::Win32::Graphics::Direct3D12::D3D_ROOT_SIGNATURE_VERSION_1_1,
        Anonymous: D3D12_VERSIONED_ROOT_SIGNATURE_DESC_0 {
            Desc_1_1: D3D12_ROOT_SIGNATURE_DESC1 {
                NumParameters: params.len() as u32,
                pParameters: params.as_ptr(),
                NumStaticSamplers: samplers.len() as u32,
                pStaticSamplers: samplers.as_ptr(),
                Flags: flags,
            },
        },
    };
    // SAFETY: the description points at live arrays; the blob is read in
    // full before it is released.
    let (root, bytes) = unsafe {
        let mut blob: Option<ID3DBlob> = None;
        let mut error: Option<ID3DBlob> = None;
        if let Err(e) = D3D12SerializeVersionedRootSignature(&desc, &mut blob, Some(&mut error)) {
            if let Some(error) = error {
                let text = std::slice::from_raw_parts(
                    error.GetBufferPointer().cast::<u8>(),
                    error.GetBufferSize(),
                );
                tracing::warn!("host root signature: not serialized: {}", String::from_utf8_lossy(text));
            }
            return Err(e);
        }
        let blob = blob.ok_or_else(windows::core::Error::empty)?;
        let bytes =
            std::slice::from_raw_parts(blob.GetBufferPointer().cast::<u8>(), blob.GetBufferSize());
        (device.CreateRootSignature(0, bytes)?, Arc::<[u8]>::from(bytes))
    };
    let mut cache = ROOT_CACHE.write().unwrap_or_else(|e| e.into_inner());
    let entry = cache.get_or_insert_with(HashMap::new).entry(key).or_insert_with(|| CachedRoot(root, bytes));
    Ok((entry.0.clone(), entry.1.clone()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn first_bind_lock_is_on_unless_turned_off() {
        for raw in [None, Some(""), Some("1"), Some("on"), Some(" yes ")] {
            assert!(first_bind_lock_of(raw), "{raw:?}");
        }
        for raw in [Some("0"), Some(" off\r"), Some("FALSE"), Some("No")] {
            assert!(!first_bind_lock_of(raw), "{raw:?}");
        }
    }

    #[test]
    fn first_bind_stripes_spread_aligned_addresses() {
        let used: std::collections::HashSet<usize> =
            (0..256usize).map(|i| first_bind_stripe(0x1_2340_0000 + i * 0x100)).collect();
        assert!(used.iter().all(|&s| s < FIRST_BIND_STRIPES));
        assert!(used.len() > FIRST_BIND_STRIPES / 2, "{} stripes used", used.len());
    }

    #[test]
    fn first_binds_of_one_pso_never_overlap_and_later_binds_skip_the_lock() {
        use std::sync::atomic::{AtomicUsize, Ordering::SeqCst};
        let first = FirstBind::default();
        let inside = AtomicUsize::new(0);
        let most = AtomicUsize::new(0);
        let key = 0x7ff0_1234_5670;
        let bind = || {
            let now = inside.fetch_add(1, SeqCst) + 1;
            most.fetch_max(now, SeqCst);
            std::thread::sleep(std::time::Duration::from_millis(2));
            inside.fetch_sub(1, SeqCst);
        };
        // Threads that find the state unbound, as those of one stripe do that wait for its turn.
        std::thread::scope(|scope| {
            for _ in 0..8 {
                scope.spawn(|| first.run_locked(key, bind));
            }
        });
        assert!(first.0.load(SeqCst));
        assert_eq!(most.load(SeqCst), 1, "first binds overlapped");
        // Once a bind has finished, others run side by side, even while the
        // stripe is held (here by this thread).
        let _held = FIRST_BIND_LOCKS[first_bind_stripe(key)].lock().unwrap();
        assert_eq!(first.run(key, || 7), 7);
    }

    #[test]
    fn dual_source_blending_disables_unused_independent_targets() {
        let mut g = GraphicsState::default();
        g.targets.NumRenderTargets = 1;
        g.targets.RTFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM;
        g.blend.IndependentBlendEnable = true.into();
        for target in &mut g.blend.RenderTarget {
            target.BlendEnable = true.into();
        }
        // Ordinary blending is unchanged, including unused slots.
        assert_eq!(host_blend(&g.blend, &g.targets), g.blend);
        for (field, factor) in [
            (0, D3D12_BLEND_SRC1_COLOR),
            (1, D3D12_BLEND_INV_SRC1_COLOR),
            (2, D3D12_BLEND_SRC1_ALPHA),
            (3, D3D12_BLEND_INV_SRC1_ALPHA),
        ] {
            let mut blend = g.blend;
            let t = &mut blend.RenderTarget[0];
            match field {
                0 => t.SrcBlend = factor,
                1 => t.DestBlend = factor,
                2 => t.SrcBlendAlpha = factor,
                _ => t.DestBlendAlpha = factor,
            }
            let mut expected = blend;
            for target in &mut expected.RenderTarget[1..] {
                target.BlendEnable = false.into();
            }
            assert_eq!(host_blend(&blend, &g.targets), expected);
        }
    }

    #[test]
    fn dual_source_normalization_preserves_other_blend_states() {
        let mut g = GraphicsState::default();
        g.targets.NumRenderTargets = 1;
        g.targets.RTFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM;
        g.blend.RenderTarget[0].DestBlend = D3D12_BLEND_INV_SRC1_COLOR;
        g.blend.RenderTarget[1].BlendEnable = true.into();
        g.blend.IndependentBlendEnable = true.into();
        // No blending on target zero.
        assert_eq!(host_blend(&g.blend, &g.targets), g.blend);
        g.blend.RenderTarget[0].BlendEnable = true.into();
        g.blend.IndependentBlendEnable = false.into();
        assert_eq!(host_blend(&g.blend, &g.targets), g.blend);
        g.blend.IndependentBlendEnable = true.into();
        g.targets.NumRenderTargets = 2;
        g.targets.RTFormats[1] = DXGI_FORMAT_R8G8B8A8_UNORM;
        assert_eq!(host_blend(&g.blend, &g.targets), g.blend);
        // The existing integer target rule still takes precedence.
        g.targets.NumRenderTargets = 1;
        g.targets.RTFormats[0] = DXGI_FORMAT_R8_UINT;
        let mut expected = g.blend;
        expected.RenderTarget[0].BlendEnable = false.into();
        assert_eq!(host_blend(&g.blend, &g.targets), expected);
    }

    #[test]
    fn root_flags_deny_unused_stages() {
        let cs = root_flags(true, false, false, false, true);
        assert_eq!(
            cs,
            D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED
                | D3D12_ROOT_SIGNATURE_FLAG_SAMPLER_HEAP_DIRECTLY_INDEXED
        );

        let ms_ps = root_flags(false, true, true, false, true);
        assert_eq!(ms_ps & D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_ne!(ms_ps & D3D12_ROOT_SIGNATURE_FLAG_DENY_VERTEX_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_ne!(ms_ps & D3D12_ROOT_SIGNATURE_FLAG_DENY_AMPLIFICATION_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_eq!(ms_ps & D3D12_ROOT_SIGNATURE_FLAG_DENY_MESH_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_eq!(ms_ps & D3D12_ROOT_SIGNATURE_FLAG_DENY_PIXEL_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);

        let vs_only = root_flags(false, false, false, false, true);
        assert_eq!(vs_only & D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_ne!(vs_only & D3D12_ROOT_SIGNATURE_FLAG_DENY_PIXEL_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_ne!(vs_only & D3D12_ROOT_SIGNATURE_FLAG_DENY_MESH_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);

        let vs_ia = root_flags(false, false, true, true, true);
        assert_ne!(vs_ia & D3D12_ROOT_SIGNATURE_FLAG_ALLOW_INPUT_ASSEMBLER_INPUT_LAYOUT, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_eq!(vs_ia & D3D12_ROOT_SIGNATURE_FLAG_DENY_VERTEX_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);
        assert_ne!(vs_ia & D3D12_ROOT_SIGNATURE_FLAG_DENY_GEOMETRY_SHADER_ROOT_ACCESS, D3D12_ROOT_SIGNATURE_FLAG_NONE);
    }

    #[test]
    fn serialize_mesh_and_shared_sys_srv_root_signature() {
        let range = D3D12_DESCRIPTOR_RANGE1 {
            RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_SRV,
            NumDescriptors: 1,
            BaseShaderRegister: u32::from(larp_shader::emit::SLOT_TABLES),
            RegisterSpace: ROOT_CBV_SPACE,
            Flags: D3D12_DESCRIPTOR_RANGE_FLAG_DATA_STATIC_WHILE_SET_AT_EXECUTE,
            OffsetInDescriptorsFromTableStart: 0,
        };
        let params = [
            D3D12_ROOT_PARAMETER1 {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
                Anonymous: D3D12_ROOT_PARAMETER1_0 {
                    Constants: D3D12_ROOT_CONSTANTS {
                        ShaderRegister: 0,
                        RegisterSpace: USER_DATA_SPACE,
                        Num32BitValues: 8,
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_MESH,
            },
            D3D12_ROOT_PARAMETER1 {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER1_0 {
                    DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE1 {
                        NumDescriptorRanges: 1,
                        pDescriptorRanges: &range,
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_MESH,
            },
            D3D12_ROOT_PARAMETER1 {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_SRV,
                Anonymous: D3D12_ROOT_PARAMETER1_0 {
                    Descriptor: D3D12_ROOT_DESCRIPTOR1 {
                        ShaderRegister: u32::from(larp_shader::emit::SLOT_SHIFTS),
                        RegisterSpace: ROOT_CBV_SPACE,
                        Flags: D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE,
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
        ];
        let flags = root_flags(false, true, true, false, true);
        let desc = D3D12_VERSIONED_ROOT_SIGNATURE_DESC {
            Version: D3D_ROOT_SIGNATURE_VERSION_1_1,
            Anonymous: D3D12_VERSIONED_ROOT_SIGNATURE_DESC_0 {
                Desc_1_1: D3D12_ROOT_SIGNATURE_DESC1 {
                    NumParameters: params.len() as u32,
                    pParameters: params.as_ptr(),
                    NumStaticSamplers: 0,
                    pStaticSamplers: std::ptr::null(),
                    Flags: flags,
                },
            },
        };
        let mut blob: Option<ID3DBlob> = None;
        let mut error: Option<ID3DBlob> = None;
        // SAFETY: live stack description with valid pointers.
        let res = unsafe { D3D12SerializeVersionedRootSignature(&desc, &mut blob, Some(&mut error)) };
        assert!(res.is_ok(), "root signature serialization failed: {res:?}");
        assert!(blob.is_some());
    }

    /// Builds a minimal DXBC container holding the given `(fourcc, data)` parts.
    fn dxbc_container(parts: &[([u8; 4], Vec<u8>)]) -> Vec<u8> {
        let header_len = 32 + 4 * parts.len();
        let mut offsets = Vec::with_capacity(parts.len());
        let mut body = Vec::new();
        for (fourcc, data) in parts {
            offsets.push((header_len + body.len()) as u32);
            body.extend_from_slice(fourcc);
            body.extend_from_slice(&(data.len() as u32).to_le_bytes());
            body.extend_from_slice(data);
        }
        let total = (header_len + body.len()) as u32;
        let mut out = Vec::with_capacity(total as usize);
        out.extend_from_slice(b"DXBC");
        out.extend_from_slice(&[0u8; 16]);
        out.extend_from_slice(&1u32.to_le_bytes());
        out.extend_from_slice(&total.to_le_bytes());
        out.extend_from_slice(&(parts.len() as u32).to_le_bytes());
        for off in offsets {
            out.extend_from_slice(&off.to_le_bytes());
        }
        out.extend_from_slice(&body);
        out
    }

    /// Builds an `ISG1`/`OSG1` part from `(name, index, sys_val, mask, rw_mask)`.
    fn sig_part(elems: &[(&[u8], u32, u32, u8, u8)]) -> Vec<u8> {
        let base = 8u32;
        let mut strings_off = base + 32 * elems.len() as u32;
        let mut out = Vec::new();
        out.extend_from_slice(&(elems.len() as u32).to_le_bytes());
        out.extend_from_slice(&base.to_le_bytes());
        let mut string_buf = Vec::new();
        for (i, &(name, index, sys_val, mask, rw_mask)) in elems.iter().enumerate() {
            let name_at = strings_off + string_buf.len() as u32;
            string_buf.extend_from_slice(name);
            string_buf.push(0);
            out.extend_from_slice(&0u32.to_le_bytes()); // stream
            out.extend_from_slice(&name_at.to_le_bytes());
            out.extend_from_slice(&index.to_le_bytes());
            out.extend_from_slice(&sys_val.to_le_bytes());
            out.extend_from_slice(&3u32.to_le_bytes()); // float32
            out.extend_from_slice(&(i as u32).to_le_bytes()); // register
            out.push(mask);
            out.push(rw_mask);
            out.extend_from_slice(&[0u8; 2]);
            out.extend_from_slice(&0u32.to_le_bytes()); // min precision
        }
        strings_off = strings_off.wrapping_add(0);
        let _ = strings_off;
        out.extend_from_slice(&string_buf);
        out
    }

    #[test]
    fn a_mesh_program_keeps_what_its_pixel_program_reads() {
        // (Outputs: the second mask is what is never written. Inputs: what is read.)
        let mesh = dxbc_container(&[(
            *b"OSG1",
            sig_part(&[
                (b"SV_Position", 0, 1, 0xf, 0),
                (b"TEXCOORD", 0, 0, 0xf, 0),
                (b"TEXCOORD", 1, 0, 0x7, 0x4),
                (b"TEXCOORD", 2, 0, 0xf, 0),
                (b"SV_ClipDistance", 0, 2, 0x1, 0),
            ]),
        )]);
        let read = |name: &str, index, mask| larp_shader::emit::ReadOutput { name: name.into(), index, mask };
        let pixel = |inputs: &[(&[u8], u32, u32, u8, u8)]| dxbc_container(&[(*b"ISG1", sig_part(inputs))]);
        // All of the first (named in small letters), one component of the second, nothing of the third.
        let some = pixel(&[
            (b"SV_Position", 0, 1, 0xf, 0x3),
            (b"texcoord", 0, 0, 0xf, 0xf),
            (b"TEXCOORD", 1, 0, 0x7, 0x6),
            (b"TEXCOORD", 2, 0, 0xf, 0),
        ]);
        let found = |read, unread, unstored| Some(OutputsRead { read, unread, unstored });
        assert_eq!(outputs_read(&mesh, Some(&some)), found(vec![read("TEXCOORD", 0, 0xf), read("TEXCOORD", 1, 0x2)], 5, 1));
        // No pixel program, and one without inputs, read nothing: system values are not counted.
        assert_eq!(outputs_read(&mesh, None), found(Vec::new(), 10, 0));
        assert_eq!(outputs_read(&mesh, Some(&pixel(&[]))), found(Vec::new(), 10, 0));
        // One that reads all leaves nothing to leave out.
        let all = pixel(&[
            (b"SV_Position", 0, 1, 0xf, 0xf),
            (b"TEXCOORD", 0, 0, 0xf, 0xf),
            (b"TEXCOORD", 1, 0, 0x7, 0x7),
            (b"TEXCOORD", 2, 0, 0xf, 0xf),
        ]);
        assert_eq!(outputs_read(&mesh, Some(&all)).map(|r| (r.unread, r.unstored)), Some((0, 1)));
        // An input at another register than its output, or wider than it, is not reasoned about.
        assert_eq!(outputs_read(&mesh, Some(&pixel(&[(b"TEXCOORD", 0, 0, 0xf, 0xf)]))), None);
        let wider = pixel(&[(b"SV_Position", 0, 1, 0xf, 0), (b"TEXCOORD", 0, 0, 0xf, 0), (b"TEXCOORD", 1, 0, 0xf, 0xf)]);
        assert_eq!(outputs_read(&mesh, Some(&wider)), None);
        // Nor is a container without a signature.
        assert_eq!(outputs_read(&mesh, Some(&dxbc_container(&[]))), None);
        assert_eq!(outputs_read(&dxbc_container(&[]), None), None);
    }

    #[test]
    fn words_are_wanted_where_one_more_group_runs() {
        let wanted = |floats| words_wanted(floats, 128);
        assert_eq!([31, 32, 33, 47, 48, 49, 56].map(wanted), [0, 1, 2, 16, 1, 2, 9]);
        assert_eq!([words_wanted(49, 64), words_wanted(49, 126)], [0, 2]);
    }

    #[test]
    fn the_pixel_program_is_asked_for_what_the_mesh_program_packed() {
        use larp_shader::emit::{PACKED_INDEX, ReadOutput};
        let read = |index, mask| ReadOutput { name: "TEXCOORD".into(), index, mask };
        let ask = [read(0, 0xf), read(1, 0x7), read(0, 0xf).as_halves(), read(1, 0x3).as_halves(), ReadOutput::words(5, 2)];
        // (Registers are the places in the list: the words are in the sixth.)
        let mesh = |first: u8, second: u8, words: u8| {
            let none = (&b"SV_Position"[..], 0, 1, 0xf, 0);
            dxbc_container(&[(
                *b"OSG1",
                sig_part(&[
                    none,
                    (b"TEXCOORD", 0, 0, 0xf, first),
                    (b"TEXCOORD", 1, 0, 0x7, second),
                    none,
                    none,
                    (b"TEXCOORD", PACKED_INDEX, 0, words, 0),
                ]),
            )])
        };
        let stored = |mesh: &[u8]| halves_stored(mesh, &ask);
        assert_eq!(stored(&mesh(0xe, 0x1, 3)), Some(vec![read(0, 0xe).as_halves(), read(1, 0x1).as_halves(), ReadOutput::words(5, 2)]));
        // Fewer or more gone than two for each word, one gone that was not to be packed, and no words at all.
        assert_eq!([stored(&mesh(0xe, 0, 3)), stored(&mesh(0xf, 0x1, 3)), stored(&mesh(0x7, 0x4, 3))], [None, None, None]);
        assert_eq!(stored(&dxbc_container(&[(*b"OSG1", sig_part(&[(b"TEXCOORD", 0, 0, 0xf, 0)]))])), None);
    }

    /// The title's programs and pipelines as a run listed them (`super::super::created`: the folder
    /// `LARP_KNOWN_PIPELINES` names).
    struct LocalList {
        /// Each program's container, by the program's hash.
        programs: std::collections::HashMap<u64, Vec<u8>>,
        /// Each pipeline's stages (0 vertex, 1 pixel, 5 compute, 7 mesh) with their programs.
        pipelines: Vec<Vec<(u8, u64)>>,
        /// `LARP_KNOWN_PART=<k>/<n>`: every n-th from the k-th on is asked for.
        part: (usize, usize),
    }

    impl LocalList {
        fn read() -> LocalList {
            use larp_shader::emit;
            let dir = std::path::PathBuf::from(std::env::var_os("LARP_KNOWN_PIPELINES").expect("LARP_KNOWN_PIPELINES names the folder"));
            let part = std::env::var("LARP_KNOWN_PART").unwrap_or_else(|_| "0/1".into());
            let part = part.split_once('/').map(|(k, n)| (k.parse().unwrap(), n.parse().unwrap())).unwrap();
            // (As on a GeForce with the title's heap: the translations read these.)
            emit::set_view_heap_limit(999_999);
            emit::set_view_title_limit(606_782);
            emit::set_host_nvidia(true);
            emit::set_host_max_wave(32);
            let entries = |name: &str| {
                let b = std::fs::read(dir.join(name)).unwrap();
                let u32_at = |at: usize| u32::from_le_bytes(b[at..at + 4].try_into().unwrap()) as usize;
                let (mut at, mut out) = (8, Vec::new());
                while at + 4 <= b.len() && at + 4 + u32_at(at) <= b.len() {
                    out.push(b[at + 4..at + 4 + u32_at(at)].to_vec());
                    at += 4 + u32_at(at);
                }
                out
            };
            let hash = |b: &[u8]| u64::from_be_bytes(blake3::hash(b).as_bytes()[..8].try_into().unwrap());
            let stage = |b: &[u8]| (b[0], u64::from_le_bytes(b[1..9].try_into().unwrap()));
            LocalList {
                programs: entries("created-shaders.bin").into_iter().map(|b| (hash(&b), b)).collect(),
                pipelines: entries("created-pipelines.bin")
                    .iter()
                    .map(|b| (0..usize::from(b[0])).map(|i| stage(&b[1 + 9 * i..])).collect())
                    .collect(),
                part,
            }
        }
    }

    /// Runs `each` on every one of `all`, on the machine's threads but two, each with a validator of its own:
    /// why dxil.dll refuses a container.
    fn on_all_threads<T: Sync>(all: &[T], each: impl Fn(&T, &mut dyn FnMut(&[u8]) -> Option<String>) + Sync) {
        use larp_shader::emit::validator::Validator;
        let next = std::sync::atomic::AtomicUsize::new(0);
        std::thread::scope(|s| {
            for _ in 0..std::thread::available_parallelism().map_or(4, |n| n.get().saturating_sub(2).max(1)) {
                s.spawn(|| {
                    let mut validator = Validator::load(Validator::default_path().as_deref()).unwrap();
                    let mut refused = |dxil: &[u8]| validator.validate(&mut dxil.to_vec()).err().map(|e| e.to_string());
                    while let Some(one) = all.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) {
                        each(one, &mut refused);
                    }
                });
            }
        });
    }

    /// Every vertex, pixel and mesh program of [`LocalList`] with its reads of the title's heap that are the
    /// same for a draw through the root view (`larp_shader::emit::root_records`): it is what it was without,
    /// or binds that view more and dxil.dll takes it wherever it takes the one without; and every pipeline
    /// has room for it in its root signature.
    #[test]
    #[ignore = "reads a local list of the title's pipelines (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn the_local_list_reads_the_heap_by_root() {
        use larp_shader::emit::{self, HostShader, SLOT_RECORDS};
        use std::collections::{BTreeMap, BTreeSet, HashMap};
        use std::sync::Mutex;
        let list = LocalList::read();
        let all: BTreeSet<(u8, u64)> =
            list.pipelines.iter().flatten().copied().filter(|s| matches!(s.0, 0 | 1 | 7)).collect();
        let known = all.len();
        let all: Vec<_> = all.into_iter().skip(list.part.0).step_by(list.part.1).collect();
        println!("{known} programs that draw, {} of them looked at", all.len());
        // Per stage: programs, those with the root view, those that do not translate, those dxil.dll refuses either way.
        let counts = Mutex::new(BTreeMap::<u8, [u64; 4]>::new());
        let made = Mutex::new(HashMap::<(u8, u64), HostShader>::new());
        on_all_threads(&all, |&(stage, hash), refused| {
            let add = |i: usize| counts.lock().unwrap().entry(stage).or_default()[i] += 1;
            add(0);
            let what = format!("stage {stage} program {hash:016x}");
            let Some(container) = list.programs.get(&hash) else { return add(2) };
            let with = emit::translate(container);
            let without = emit::without_root_records(|| emit::translate(container));
            let (with, without) = match (with, without) {
                (Ok(with), Ok(without)) => (with, without),
                (Err(_), Err(_)) => return add(2),
                (with, without) => panic!("{what}: translates one way alone: {:?}, {:?}", with.err(), without.err()),
            };
            assert!(!without.root_srvs.contains(&SLOT_RECORDS), "{what}");
            if with.root_srvs.contains(&SLOT_RECORDS) {
                add(1);
                assert!(bound_by(&HostShader { dxil: Vec::new(), ..without.clone() }, &HostShader { dxil: Vec::new(), ..with.clone() }), "{what}");
            } else {
                assert!(with == without, "{what}: other code without the root view");
            }
            if let Some(why) = refused(&with.dxil) {
                assert!(refused(&without.dxil).is_some(), "{what}: {why}");
                add(3);
            }
            made.lock().unwrap().insert((stage, hash), HostShader { dxil: Vec::new(), ..with });
        });
        for (stage, [programs, rooted, untranslated, refused]) in &*counts.lock().unwrap() {
            println!(
                "programs of stage {stage}: {programs}, {rooted} with the root view, {untranslated} do not translate, \
                 {refused} refused either way"
            );
        }
        // The dwords of the pipelines' root signatures (as [`HostPipeline::build`] makes them), of those whose programs
        // were looked at.
        let made = made.into_inner().unwrap();
        let mut most = (0, 0, Vec::new());
        let (mut seen, mut full) = (0, 0);
        for stages in &list.pipelines {
            let of: Option<Vec<&HostShader>> = stages.iter().map(|s| made.get(s)).collect();
            let Some(of) = of.filter(|of| !of.is_empty()) else { continue };
            seen += 1;
            let shared = [emit::SLOT_SHIFTS, emit::SLOT_STRIDES, emit::SLOT_MEMORY, SLOT_RECORDS];
            let mut dwords = 0;
            for t in &of {
                let tabled = t.root_srvs.iter().filter(|&&s| s == emit::SLOT_TABLES).count() + t.root_uavs.len();
                let views = t.root_cbvs.len() + t.root_srvs.iter().filter(|&&s| s != emit::SLOT_TABLES).count();
                dwords += t.user_data_dwords() as usize + tabled + 2 * views;
            }
            let twice = |slot: &u8| of.len() == 2 && of.iter().all(|t| t.root_srvs.contains(slot));
            dwords -= 2 * shared.iter().filter(|s| twice(s)).count();
            full += usize::from(dwords > 64);
            if dwords > most.0 {
                most = (dwords, of.iter().filter(|t| t.root_srvs.contains(&SLOT_RECORDS)).count(), stages.clone());
            }
        }
        println!("{seen} pipelines: {full} root signatures of more than 64 dwords, the most {} ({} stages with the root view): {:x?}", most.0, most.1, most.2);
    }

    /// Of a local list's pixel programs, the road's and one in thirty of the others, those of which it is known what textures
    /// they pick by number (`Plan::rows`, `crate::pictures`).
    #[test]
    #[ignore = "looks through a local list's programs (LARP_KNOWN_PIPELINES)"]
    fn the_local_list_s_rows_are_found() {
        let LocalList { programs: by, pipelines, .. } = LocalList::read();
        let mut uses = std::collections::BTreeMap::<u64, usize>::new();
        pipelines.iter().flatten().filter(|(stage, _)| *stage == 1).for_each(|(_, hash)| *uses.entry(*hash).or_default() += 1);
        let (mut known, mut of_all) = ([0; 2], [0; 2]);
        for (n, (hash, uses)) in uses.into_iter().enumerate() {
            let road = crate::coarse::ROAD_PROGRAMS.contains(&format!("{hash:016x}").as_str());
            let Some(container) = by.get(&hash).filter(|_| road || n % 30 == 0) else { continue };
            let Ok(host) = larp_shader::emit::translate(container) else { continue };
            let programs = larp_shader::Container::parse(container).ok().and_then(|c| {
                larp_shader::native_programs(c.part(larp_shader::FourCC::DXIL)?.data).ok()
            });
            let t = crate::pipeline::native_half(host, programs.unwrap_or_default());
            let (rows, name) = (Plan::of(&t).rows, format!("{hash:016x}"));
            of_all = [of_all[0] + 1, of_all[1] + uses];
            known = if rows.is_some() { [known[0] + 1, known[1] + uses] } else { known };
            if road {
                println!("the road's {name}, in {uses} pipelines: {rows:?}");
                assert!(rows.is_some(), "{name}");
            }
        }
        println!("known of {} programs of {}, in {} pipelines of {}", known[0], of_all[0], known[1], of_all[1]);
        assert_ne!(known[0], 0);
    }

    /// Writes the translations of the programs `LARP_DUMP_PROGRAMS` names (`<16 hex digits>` or
    /// `<16 hex digits>.<stage>`, by spaces or commas) under this process' switches into the folder
    /// `LARP_DUMP_TO`, as `<hash>.<stage>.dxil`: what `LARP_SHADER_AB` takes. The programs are
    /// [`LocalList`]'s. A mesh program named with pixel programs, `<mesh>:<pixel>+<pixel>`, stores only what one of
    /// those reads.
    #[test]
    #[ignore = "writes translations of a local list's programs (LARP_KNOWN_PIPELINES, LARP_DUMP_PROGRAMS, LARP_DUMP_TO)"]
    fn the_local_list_writes_its_translations() {
        use larp_shader::HwStage;
        let list = LocalList::read();
        let to = std::path::PathBuf::from(std::env::var_os("LARP_DUMP_TO").expect("LARP_DUMP_TO names a folder"));
        let names = std::env::var("LARP_DUMP_PROGRAMS").expect("LARP_DUMP_PROGRAMS names programs");
        std::fs::create_dir_all(&to).unwrap();
        for name in names.split([' ', ',']).filter(|n| !n.is_empty()) {
            let (name, pixels) = name.split_once(':').unwrap_or((name, ""));
            let hash = u64::from_str_radix(name.split('.').next().unwrap(), 16).unwrap();
            let Some(container) = list.programs.get(&hash) else {
                println!("{name}: not in the list");
                continue;
            };
            let mut made = larp_shader::emit::translate(container);
            let (mut read, mut unread) = (Vec::<larp_shader::emit::ReadOutput>::new(), u32::MAX);
            for pixel in pixels.split('+').filter(|p| !p.is_empty()) {
                let pixel = list.programs.get(&u64::from_str_radix(pixel, 16).unwrap()).map(|c| larp_shader::emit::translate(c));
                let (Ok(mesh), Some(Ok(pixel))) = (&made, pixel) else { panic!("{name}: a pixel program does not translate") };
                let of = outputs_read(&mesh.dxil, Some(&pixel.dxil)).expect("the two fit");
                unread = unread.min(of.unread);
                for one in of.read {
                    match read.iter_mut().find(|r| (&r.name, r.index) == (&one.name, one.index)) {
                        Some(known) => known.mask |= one.mask,
                        None => read.push(one),
                    }
                }
            }
            if !matches!(unread, 0 | u32::MAX) {
                made = larp_shader::emit::translate_read_by(container, &read);
                println!("{hash:016x}: {unread} components stored that none of its pixel programs reads, at most");
            }
            match made {
                Ok(t) => {
                    let stage = match t.stage {
                        HwStage::Ps => "pixel",
                        HwStage::Ms => "mesh",
                        HwStage::Cs => "compute",
                        _ => "vertex",
                    };
                    std::fs::write(to.join(format!("{hash:016x}.{stage}.dxil")), &t.dxil).unwrap();
                    println!("{hash:016x}.{stage}: {} bytes, root SRVs {:?}", t.dxil.len(), t.root_srvs);
                }
                Err(e) => println!("{name}: {e}"),
            }
        }
    }

    /// The pipelines of [`LocalList`]: each mesh program with each list of outputs its pixel programs read
    /// translates without the others, binds as before, declares the same outputs and stores just those read;
    /// dxil.dll takes it, and takes the pixel programs.
    #[test]
    #[ignore = "reads a local list of the title's pipelines (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn the_local_list_stores_what_is_read() {
        use larp_shader::emit::{self, HostShader, validator::Validator};
        use std::collections::{BTreeSet, HashSet};
        use std::sync::Mutex;
        let LocalList { programs: by, pipelines, part: (k, n) } = LocalList::read();
        let mut pairs = BTreeSet::new();
        for stages in &pipelines {
            let of = |stage| stages.iter().find(|s| s.0 == stage).map(|s| s.1);
            if let Some(mesh) = of(7) {
                pairs.insert((mesh, of(1)));
            }
        }
        let known = pairs.len();
        let pairs: Vec<_> = pairs.into_iter().skip(k).step_by(n).collect();
        println!("{} programs, {known} pairs, {} of them looked at", by.len(), pairs.len());
        let (next, seen) = (std::sync::atomic::AtomicUsize::new(0), Mutex::new(HashSet::new()));
        // (Pairs, variants, components left out, pairs that do not fit, programs that do not translate, variants
        // dxil.dll refuses for what it refuses the whole translation for.)
        let counts = Mutex::new([0u64; 6]);
        std::thread::scope(|s| {
            for _ in 0..std::thread::available_parallelism().map_or(4, |n| n.get().saturating_sub(2).max(1)) {
                s.spawn(|| {
                    let mut validator = Validator::load(Validator::default_path().as_deref()).unwrap();
                    let mut refused = |dxil: &[u8]| validator.validate(&mut dxil.to_vec()).err().map(|e| e.to_string());
                    let add = |i: usize, by: u64| counts.lock().unwrap()[i] += by;
                    while let Some(&(mesh, pixel)) = pairs.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) {
                        add(0, 1);
                        let translate = |hash: u64| by.get(&hash).and_then(|c| emit::translate(c).ok());
                        let Some(first) = translate(mesh) else {
                            add(4, 1);
                            continue;
                        };
                        let second = match pixel.map(translate) {
                            Some(None) => {
                                add(4, 1);
                                continue;
                            }
                            second => second.flatten(),
                        };
                        if let (Some(second), Some(pixel)) = (&second, pixel)
                            && seen.lock().unwrap().insert((pixel, Vec::new()))
                        {
                            assert_eq!(refused(&second.dxil), None, "pixel {pixel:016x}");
                        }
                        let Some(OutputsRead { read, unread, .. }) = outputs_read(&first.dxil, second.as_ref().map(|s| &s.dxil[..])) else {
                            add(3, 1);
                            continue;
                        };
                        if unread == 0 {
                            continue;
                        }
                        let key: Vec<(String, u32, u8)> = read.iter().map(|r| (r.name.clone(), r.index, r.mask)).collect();
                        if !seen.lock().unwrap().insert((mesh, key)) {
                            continue;
                        }
                        let what = format!("mesh {mesh:016x} for pixel {:016x}", pixel.unwrap_or(0));
                        let less = emit::translate_read_by(&by[&mesh], &read).unwrap_or_else(|e| panic!("{what}: {e}"));
                        assert!(bound_by(&HostShader { dxil: Vec::new(), ..less.clone() }, &first), "{what}");
                        // What it declares is the same; what it stores is what is read, no more and no less.
                        let written = |dxil: &[u8]| {
                            let c = larp_shader::Container::parse(dxil).unwrap();
                            let part = c.part(larp_shader::FourCC::OSG1).unwrap();
                            let elements = parse_dxbc_sig(part.data).unwrap();
                            elements.iter().map(|e| (e.name.to_vec(), e.index, e.register, e.mask, e.sys_val, e.mask & !e.rw_mask)).collect::<Vec<_>>()
                        };
                        for (was, now) in written(&first.dxil).into_iter().zip(written(&less.dxil)) {
                            let wanted = read
                                .iter()
                                .find(|r| r.index == was.1 && r.name.as_bytes().eq_ignore_ascii_case(&was.0))
                                .map_or(0, |r| r.mask);
                            let stored = if was.4 == 0 { was.5 & wanted } else { was.5 };
                            assert_eq!(now, (was.0, was.1, was.2, was.3, was.4, stored), "{what}");
                        }
                        let why = refused(&less.dxil);
                        if why.is_some() {
                            assert_eq!(why, refused(&first.dxil), "{what}");
                            add(5, 1);
                        }
                        add(1, 1);
                        add(2, u64::from(unread));
                    }
                });
            }
        });
        let [pairs, variants, unread, unfit, untranslated, refused] = *counts.lock().unwrap();
        println!(
            "{pairs} pairs: {variants} variants ({refused} refused as their whole translations are), {unread} components left out in them; \
             {unfit} pairs do not fit, {untranslated} do not translate"
        );
        assert_eq!(unfit, 0);
    }

    /// The pipelines of [`LocalList`] whose mesh programs would run one more group at a time with a few components
    /// fewer: how many can hand halves on two in a word, that both programs bind as before and fit each other, and that
    /// dxil.dll takes them. With `LARP_DUMP_TO=<folder>` each such pair is written there as `<mesh>-<pixel>.<stage>.dxil`.
    #[test]
    #[ignore = "reads a local list of the title's pipelines (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn the_local_list_packs_its_halves() {
        use larp_shader::emit::{self, HostShader};
        use std::sync::Mutex;
        let LocalList { programs: by, pipelines, part: (k, n) } = LocalList::read();
        let to = std::env::var_os("LARP_DUMP_TO").map(std::path::PathBuf::from);
        let of = |stages: &[(u8, u64)], stage| stages.iter().find(|s| s.0 == stage).map(|s| s.1);
        let pairs: std::collections::BTreeSet<(u64, u64)> =
            pipelines.iter().filter_map(|stages| Some((of(stages, 7)?, of(stages, 1)?))).collect();
        let pairs: Vec<_> = pairs.into_iter().filter(|p| by.get(&p.0).is_some_and(|c| emit::may_pack(c))).skip(k).step_by(n).collect();
        // (Pairs looked at, those with too many components, of them those asked for words, and those made.)
        let counts = Mutex::new(([0u64; 4], Vec::new()));
        on_all_threads(&pairs, |&(mesh, pixel), refused| {
            let translate = |hash: u64| by.get(&hash).and_then(|c| emit::translate(c).ok());
            let (Some(first), Some(second)) = (translate(mesh), translate(pixel)) else { return };
            let add = |i: usize| counts.lock().unwrap().0[i] += 1;
            add(0);
            let what = format!("mesh {mesh:016x} pixel {pixel:016x}");
            let Some(read) = outputs_read(&first.dxil, Some(&second.dxil)) else { return };
            let container = larp_shader::Container::parse(&first.dxil).unwrap();
            let outputs = parse_dxbc_sig(container.part(larp_shader::FourCC::OSG1).unwrap().data).unwrap();
            let system: u32 = outputs.iter().filter(|o| o.sys_val != 0).map(|o| o.mask.count_ones()).sum();
            let floats = system + read.read.iter().map(|r| r.mask.count_ones()).sum::<u32>();
            if words_wanted(floats, emit::most_vertices(&first.dxil).unwrap()) == 0 {
                return;
            }
            add(1);
            let none = |why: &str| counts.lock().unwrap().1.push(format!("{what}: {floats} components, {why}"));
            let Some(ask) = halves_to_ask(&first.dxil, &second.dxil) else { return none("too few that may be halves") };
            add(2);
            let less = emit::translate_read_by(&by[&mesh], &ask).unwrap_or_else(|e| panic!("{what}: {e}"));
            let Some(stored) = halves_stored(&less.dxil, &ask) else { return none("too few halves") };
            let reads = emit::translate_read_by(&by[&pixel], &stored).unwrap_or_else(|e| panic!("{what}: {e}"));
            for (made, was) in [(&less, &first), (&reads, &second)] {
                assert!(bound_by(&HostShader { dxil: Vec::new(), ..made.clone() }, was), "{what}");
                let why = refused(&made.dxil);
                assert!(why.is_none() || why == refused(&was.dxil), "{what}: {why:?}");
            }
            let left = outputs_read(&less.dxil, Some(&reads.dxil)).unwrap_or_else(|| panic!("{what}: they do not fit"));
            assert_eq!((left.unread, left.unstored), (0, 0), "{what}");
            let now = system + left.read.iter().map(|r| r.mask.count_ones()).sum::<u32>();
            assert!(now == 47 || now == 31, "{what}: {now} components");
            if let Some(to) = &to {
                std::fs::write(to.join(format!("{mesh:016x}-{pixel:016x}.mesh.dxil")), &less.dxil).unwrap();
                std::fs::write(to.join(format!("{mesh:016x}-{pixel:016x}.pixel.dxil")), &reads.dxil).unwrap();
            }
            add(3);
        });
        let ([seen, many, asked, made], mut left) = counts.into_inner().unwrap();
        left.sort();
        println!("{}", left.join("\n"));
        println!("{seen} pairs: {many} with too many components, {asked} asked for words, {made} have them");
        assert!(made > 0);
    }

    /// The pairs that have a plan for what they hand on (`larp_shader::emit::meaning`) and are in [`LocalList`]: each is
    /// made by it, both programs bind as before and fit each other, the first lets one more group run, and dxil.dll takes
    /// them. With `LARP_DUMP_TO=<folder>` each pair is written there as `<mesh>-<pixel>.<stage>.dxil`.
    #[test]
    #[ignore = "reads a local list of the title's pipelines (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn the_local_list_packs_by_meaning() {
        use larp_shader::emit::{self, HostShader};
        let LocalList { programs: by, pipelines, .. } = LocalList::read();
        let to = std::env::var_os("LARP_DUMP_TO").map(std::path::PathBuf::from);
        let of = |stages: &[(u8, u64)], stage| stages.iter().find(|s| s.0 == stage).map(|s| s.1);
        let pairs: std::collections::BTreeSet<(u64, u64)> =
            pipelines.iter().filter_map(|stages| Some((of(stages, 7)?, of(stages, 1)?))).collect();
        let plan = |p: &(u64, u64)| emit::meaning(by.get(&p.0)?, by.get(&p.1)?).map(|plan| (p.0, p.1, plan));
        let pairs: Vec<_> = pairs.iter().filter_map(plan).collect();
        let said = std::sync::Mutex::new(Vec::new());
        on_all_threads(&pairs, |&(mesh, pixel, plan), refused| {
            let what = format!("mesh {mesh:016x} pixel {pixel:016x}");
            let translate = |hash: u64| emit::translate(&by[&hash]).unwrap_or_else(|e| panic!("{what}: {e}"));
            let (first, second) = (translate(mesh), translate(pixel));
            let ask = meaning_to_ask(&first.dxil, &second.dxil, plan).unwrap_or_else(|| panic!("{what}: no list"));
            let less = emit::translate_read_by(&by[&mesh], &ask).unwrap_or_else(|e| panic!("{what}: {e}"));
            let reads = emit::translate_read_by(&by[&pixel], &ask[ask.len() - 1..]).unwrap_or_else(|e| panic!("{what}: {e}"));
            for (made, was) in [(&less, &first), (&reads, &second)] {
                assert!(bound_by(&HostShader { dxil: Vec::new(), ..made.clone() }, was), "{what}");
                let why = refused(&made.dxil);
                assert!(why.is_none() || why == refused(&was.dxil), "{what}: {why:?}");
            }
            let left = outputs_read(&less.dxil, Some(&reads.dxil)).unwrap_or_else(|| panic!("{what}: they do not fit"));
            assert_eq!((left.unread, left.unstored), (0, 0), "{what}");
            let container = larp_shader::Container::parse(&first.dxil).unwrap();
            let outputs = parse_dxbc_sig(container.part(larp_shader::FourCC::OSG1).unwrap().data).unwrap();
            let system: u32 = outputs.iter().filter(|o| o.sys_val != 0).map(|o| o.mask.count_ones()).sum();
            let count = |of: &[emit::ReadOutput]| system + of.iter().map(|r| r.mask.count_ones()).sum::<u32>();
            let (was, now) = (count(&ask[..ask.len() - 1]), count(&left.read));
            assert!([47, 31, 23].iter().any(|&most| now <= most && was > most), "{what}: {now} components for {was}");
            if let Some(to) = &to {
                std::fs::write(to.join(format!("{mesh:016x}-{pixel:016x}.mesh.dxil")), &less.dxil).unwrap();
                std::fs::write(to.join(format!("{mesh:016x}-{pixel:016x}.pixel.dxil")), &reads.dxil).unwrap();
            }
            said.lock().unwrap().push(format!("{what}: {now} components for {was}"));
        });
        let mut said = said.into_inner().unwrap();
        said.sort();
        println!("{}", said.join("\n"));
        assert!(!said.is_empty());
    }

    /// Writes the pairs `LARP_DUMP_PAIRS` names (`<mesh>:<pixel>`, by spaces) into the folder `LARP_DUMP_TO` both ways: by
    /// their plan (`larp_shader::emit::meaning`) into `<n>-new`, and as they are without one, in halves or just with less
    /// stored, into `<n>-old`. The files are named as `LARP_SHADER_AB` takes them, so a pair's two ways are timed in one place.
    #[test]
    #[ignore = "writes translations of a local list's pairs (LARP_KNOWN_PIPELINES, LARP_DUMP_PAIRS, LARP_DUMP_TO)"]
    fn the_local_list_writes_pairs_both_ways() {
        use larp_shader::emit::{self, ReadOutput};
        let LocalList { programs: by, .. } = LocalList::read();
        let to = std::path::PathBuf::from(std::env::var_os("LARP_DUMP_TO").expect("LARP_DUMP_TO names a folder"));
        let pairs = std::env::var("LARP_DUMP_PAIRS").expect("LARP_DUMP_PAIRS names pairs");
        for (n, pair) in pairs.split([' ', ',']).filter(|p| !p.is_empty()).enumerate() {
            let [mesh, pixel] = pair.split_once(':').map(|(m, p)| [m, p].map(|h| u64::from_str_radix(h, 16).unwrap())).unwrap();
            let [Some(vertices), Some(points)] = [mesh, pixel].map(|h| by.get(&h)) else {
                println!("{pair}: not in the list");
                continue;
            };
            let less = |ask: &[ReadOutput], of: &[u8]| emit::translate_read_by(of, ask).unwrap().dxil;
            let [first, second] = [vertices, points].map(|c| emit::translate(c).unwrap().dxil);
            let halves = || {
                let ask = halves_to_ask(&first, &second)?;
                let first = less(&ask, vertices);
                let stored = halves_stored(&first, &ask)?;
                Some([first, less(&stored, points)])
            };
            let stored = |read: &[ReadOutput]| [less(read, vertices), second.clone()];
            let old = halves().unwrap_or_else(|| stored(&outputs_read(&first, Some(&second)).unwrap().read));
            let plan = emit::meaning(vertices, points).and_then(|plan| meaning_to_ask(&first, &second, plan));
            let new = plan.map(|ask| [less(&ask, vertices), less(&ask[ask.len() - 1..], points)]);
            for (way, codes) in [("old", Some(old)), ("new", new)] {
                let Some(codes) = codes else {
                    println!("{pair}: no plan");
                    continue;
                };
                let read = outputs_read(&codes[0], Some(&codes[1])).unwrap_or_else(|| panic!("{pair} {way}: they do not fit"));
                let handed: u32 = read.read.iter().map(|r| r.mask.count_ones()).sum();
                let to = to.join(format!("{}-{way}", n + 1));
                std::fs::create_dir_all(&to).unwrap();
                std::fs::write(to.join(format!("{mesh:016x}.mesh.dxil")), &codes[0]).unwrap();
                std::fs::write(to.join(format!("{pixel:016x}.pixel.dxil")), &codes[1]).unwrap();
                println!("{pair} {way}: {handed} components handed on, {} not read, {} not stored", read.unread, read.unstored);
            }
        }
    }

    #[test]
    fn zero_gs_rect_vs_table_is_sorted() {
        assert!(ZERO_GS_RECT_VS.windows(2).all(|w| w[0] < w[1]));
    }

    #[test]
    fn zero_gs_rect_eligibility_and_ps_incompatibility_checks() {
        let vs_tile = dxbc_container(&[
            (*b"ISG1", sig_part(&[(b"SV_VertexID", 0, 6, 1, 1), (b"SV_InstanceID", 0, 8, 1, 1)])),
            (*b"OSG1", sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf), (b"TEXCOORD", 0, 0, 0x3, 0x3)])),
        ]);
        let vs_with_vb = dxbc_container(&[
            (*b"ISG1", sig_part(&[(b"POSITION", 0, 0, 0x7, 0x3), (b"SV_VertexID", 0, 6, 1, 1)])),
            (*b"OSG1", sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf), (b"TEXCOORD", 0, 0, 0x3, 0x3)])),
        ]);
        let ps_uv = dxbc_container(&[(
            *b"ISG1",
            sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf), (b"TEXCOORD", 0, 0, 0x3, 0x3)]),
        )]);
        let ps_pos_only = dxbc_container(&[(*b"ISG1", sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf)]))]);
        let ps_prim_id = dxbc_container(&[(
            *b"ISG1",
            sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf), (b"SV_PrimitiveID", 0, 7, 1, 1)]),
        )]);
        let ps_bary = dxbc_container(&[(
            *b"ISG1",
            sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf), (b"SV_Barycentrics", 0, 23, 0x7, 0x7)]),
        )]);
        let ps_attr_at_vert = dxbc_container(&[
            (*b"ISG1", sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf)])),
            (*b"SFI0", 0x2_0000u64.to_le_bytes().to_vec()),
        ]);
        let ps_missing_attr = dxbc_container(&[(
            *b"ISG1",
            sig_part(&[(b"SV_Position", 0, 1, 0xf, 0xf), (b"TEXCOORD", 1, 0, 0x3, 0x3)]),
        )]);

        assert!(zero_gs_rect_eligible("e732a8b4bea4c0dd", true, &vs_tile, Some(&ps_uv)));
        assert!(zero_gs_rect_eligible("25ebc92075b62822", true, &vs_tile, Some(&ps_pos_only)));
        assert!(zero_gs_rect_eligible("1d7b30217b395cd8", true, &vs_tile, None));
        assert!(!zero_gs_rect_eligible("e732a8b4bea4c0dd", false, &vs_tile, Some(&ps_uv)));
        assert!(!zero_gs_rect_eligible("0000000000000000", true, &vs_tile, Some(&ps_uv)));
        assert!(!zero_gs_rect_eligible("e732a8b4bea4c0dd", true, &vs_with_vb, Some(&ps_uv)));
        assert!(!zero_gs_rect_eligible("e732a8b4bea4c0dd", true, &vs_tile, Some(&ps_prim_id)));
        assert!(!zero_gs_rect_eligible("e732a8b4bea4c0dd", true, &vs_tile, Some(&ps_bary)));
        assert!(!zero_gs_rect_eligible("e732a8b4bea4c0dd", true, &vs_tile, Some(&ps_attr_at_vert)));
        assert!(!zero_gs_rect_eligible("e732a8b4bea4c0dd", true, &vs_tile, Some(&ps_missing_attr)));
    }

    #[test]
    fn depth_tested_geometry_classifies_world_and_shadow_passes() {
        // Default has DepthEnable=true but DXGI_FORMAT_UNKNOWN -> fullscreen/no-depth pass (sync).
        let mut g = GraphicsState::default();
        assert!(!g.is_depth_tested_geometry());

        // Depth-only / shadow pass (NumRenderTargets = 0, D32_FLOAT) -> sync so static shadow caches never drop casters.
        g.depth_format = DXGI_FORMAT_D32_FLOAT;
        assert!(!g.is_depth_tested_geometry());

        // Depth-tested world geometry (NumRenderTargets = 1, D32_FLOAT) -> async.
        g.targets.NumRenderTargets = 1;
        assert!(g.is_depth_tested_geometry());

        // The tiled lighting is depth-tested too, but made of rectangles.
        assert!(!g.paints_tiles());
        g.topology.0 = RECTANGLES;
        assert!(g.is_depth_tested_geometry() && g.paints_tiles());

        // Fullscreen lighting / post-process / UI with DepthEnable=false -> sync.
        g.depth.DepthEnable = false.into();
        assert!(!g.is_depth_tested_geometry() && !g.paints_tiles());
    }

    fn push_input(g: &mut GraphicsState, name: &str, index: u32, format: DXGI_FORMAT, slot: u32, offset: u32) {
        let cname = CString::new(name).unwrap();
        g.names.push(cname);
        let ptr = g.names.last().unwrap().as_ptr();
        g.inputs.push(D3D12_INPUT_ELEMENT_DESC {
            SemanticName: PCSTR(ptr.cast()),
            SemanticIndex: index,
            Format: format,
            InputSlot: slot,
            AlignedByteOffset: offset,
            InputSlotClass: D3D12_INPUT_CLASSIFICATION_PER_VERTEX_DATA,
            InstanceDataStepRate: 0,
        });
    }

    fn feed_subobject<T: Copy>(g: &mut GraphicsState, kind: u32, data: T) -> bool {
        let mut buf = vec![0u8; 4 + std::mem::size_of::<T>()];
        buf[..4].copy_from_slice(&kind.to_ne_bytes());
        unsafe {
            buf.as_mut_ptr().add(4).cast::<T>().write_unaligned(data);
            g.read(kind, buf.as_ptr())
        }
    }

    fn feed_input_layout(g: &mut GraphicsState, elements: Option<&[D3D12_INPUT_ELEMENT_DESC]>) -> bool {
        #[repr(C)]
        struct InputLayoutSubobject {
            kind: u32,
            _pad: u32,
            layout: D3D12_INPUT_LAYOUT_DESC,
        }
        let layout = match elements {
            Some(elements) => D3D12_INPUT_LAYOUT_DESC {
                pInputElementDescs: elements.as_ptr(),
                NumElements: elements.len() as u32,
            },
            None => D3D12_INPUT_LAYOUT_DESC {
                pInputElementDescs: std::ptr::null(),
                NumElements: 0,
            },
        };
        let subobject = InputLayoutSubobject { kind: 12, _pad: 0, layout };
        unsafe { g.read(12, std::ptr::from_ref(&subobject).cast()) }
    }

    #[test]
    fn graphics_state_describe_matches_legacy_format() {
        let default_state = GraphicsState::default();
        assert_eq!(default_state.describe(), default_state.describe_legacy());

        let mut custom = GraphicsState::default();
        custom.depth_bounds = true;
        custom.sample_mask = 0x0F0F_00FF;
        custom.rasterizer.CullMode = D3D12_CULL_MODE_NONE;
        custom.depth.DepthEnable = false.into();
        custom.targets.NumRenderTargets = 2;
        custom.targets.RTFormats[0] = DXGI_FORMAT_R16G16B16A16_FLOAT;
        custom.targets.RTFormats[1] = DXGI_FORMAT_R8G8B8A8_UNORM;
        custom.depth_format = DXGI_FORMAT_D32_FLOAT;
        custom.samples = DXGI_SAMPLE_DESC { Count: 4, Quality: 1 };
        custom.strip_cut = D3D12_INDEX_BUFFER_STRIP_CUT_VALUE_0xFFFF;
        custom.topology = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
        push_input(&mut custom, "POSITION", 0, DXGI_FORMAT_R32G32B32_FLOAT, 0, 0);
        assert_eq!(custom.describe(), custom.describe_legacy());

        push_input(&mut custom, "TEXCOORD", 1, DXGI_FORMAT_R16G16_FLOAT, 1, 12);
        push_input(&mut custom, "COLOR\"SPECIAL", 0, DXGI_FORMAT_R8G8B8A8_UNORM, 0, 24);
        custom.described.take();
        assert_eq!(custom.describe(), custom.describe_legacy());
        assert_eq!(custom.describe().as_ptr(), custom.describe().as_ptr());
    }

    #[test]
    fn graphics_state_read_invalidates_cached_describe() {
        let mut state = GraphicsState::default();
        let initial = state.describe().to_owned();
        assert_eq!(initial, state.describe_legacy());

        assert!(feed_subobject(&mut state, 9, 0x0F0F_00FFu32));
        let after_mask = state.describe().to_owned();
        assert_ne!(after_mask, initial);
        assert_eq!(after_mask, state.describe_legacy());

        assert!(feed_subobject(&mut state, 14, D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE.0));
        let after_topology = state.describe().to_owned();
        assert_ne!(after_topology, after_mask);
        assert_eq!(after_topology, state.describe_legacy());

        let mut depth1 = state.depth1();
        depth1.DepthBoundsTestEnable = true.into();
        depth1.DepthFunc = D3D12_COMPARISON_FUNC_ALWAYS;
        assert!(feed_subobject(&mut state, 21, depth1));
        let after_depth = state.describe().to_owned();
        assert_ne!(after_depth, after_topology);
        assert_eq!(after_depth, state.describe_legacy());

        let name = CString::new("POSITION").unwrap();
        let elements = [D3D12_INPUT_ELEMENT_DESC {
            SemanticName: PCSTR(name.as_ptr().cast()),
            SemanticIndex: 0,
            Format: DXGI_FORMAT_R32G32B32_FLOAT,
            InputSlot: 0,
            AlignedByteOffset: 0,
            InputSlotClass: D3D12_INPUT_CLASSIFICATION_PER_VERTEX_DATA,
            InstanceDataStepRate: 0,
        }];
        assert!(feed_input_layout(&mut state, Some(&elements)));
        let after_inputs = state.describe().to_owned();
        assert_ne!(after_inputs, after_depth);
        assert_eq!(after_inputs, state.describe_legacy());
        assert_eq!(state.describe().as_ptr(), state.describe().as_ptr());
    }

    #[test]
    fn graphics_state_read_unknown_kind_after_mutation_invalidates_describe() {
        let mut state = GraphicsState::default();
        let initial = state.describe().to_owned();
        assert_eq!(initial, state.describe_legacy());

        assert!(feed_subobject(&mut state, 17, DXGI_SAMPLE_DESC { Count: 4, Quality: 1 }));
        assert!(!feed_subobject(&mut state, 999, 0u32));
        let after_unknown = state.describe().to_owned();
        assert_ne!(after_unknown, initial);
        assert_eq!(after_unknown, state.describe_legacy());

        assert!(feed_subobject(&mut state, 13, D3D12_INDEX_BUFFER_STRIP_CUT_VALUE_0xFFFF.0));
        assert!(!feed_input_layout(&mut state, None));
        let after_null_layout = state.describe().to_owned();
        assert_ne!(after_null_layout, after_unknown);
        assert_eq!(after_null_layout, state.describe_legacy());
    }
}
