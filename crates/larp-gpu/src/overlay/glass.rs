//! The glass the panels lie on (`glass.hlsl`): the frame under a panel is copied, made eight times smaller, blurred, and
//! drawn back inside the panel's panes with what the panel shows over it. A sheer panel only covers the frame: one draw.
//!
//! Two presents may be on their way at once, on different queues, so each draw has a set of textures no list holds. Their
//! caller keeps them until the list has run, and a set held by nobody but the pool is free again. TENSOR: a free set no
//! draw took for [`UNUSED`] is given back ([`give_back`]), whether panels are drawn or not. The menu alone took 73 to 85 MB
//! of the card, as many sets as presents were on their way in each height it had, and the sets stayed when it was closed:
//! only a draw looked for old ones.
//!
//! TENSOR: a list leaves nothing in a set that a later one reads, and those of one queue run one after the other, each
//! behind barriers for all three textures. So the lists of one queue ([`Lane`]) share a set of a size, however many of them
//! are on their way: with five pictures shown for each of the title's the menu had 18 sets of a size, 85 MB, at each
//! opening, on a card that is full, and what they pushed out did not come back.

use std::sync::{Mutex, OnceLock};

use larp_overlay::Pane;
use windows::Win32::Foundation::RECT;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use super::Lane;
use crate::host::transition;

const SOURCE: &str = include_str!("glass.hlsl");
/// The most panes a panel has.
pub(super) const PANES: usize = 4;
/// The blur in a picture 1080 pixels high, in its pixels, and what is copied around the panel for it.
const SIGMA: f32 = 34.0;
const AROUND: u32 = 64;
/// The frame is made smaller by so much before it is blurred.
const SMALLER: u32 = 8;
const SMALL: DXGI_FORMAT = DXGI_FORMAT_R16G16B16A16_FLOAT;
/// Textures' sides are multiples of this, so that a panel that grows a little keeps its set.
const STEP: u32 = 64;
/// A free set goes after so many draws without it.
const IDLE: u64 = 600;
/// TENSOR: and after so long without a draw.
const UNUSED: std::time::Duration = std::time::Duration::from_secs(3);
/// `LARP_GLASS_GIVE_BACK=0` (a live switch): only the draws are counted, as before.
static GIVES_BACK: crate::live::Live = crate::live::Live::new("LARP_GLASS_GIVE_BACK", true);
/// `LARP_GLASS_SHARED=0` (a live switch): a set for every list on its way, as before.
static SHARED: crate::live::Live = crate::live::Live::new("LARP_GLASS_SHARED", true);

/// A panel's picture in the PC's memory, eight bits a channel, premultiplied, red first.
pub(super) struct Ink<'a> {
    pub buffer: &'a ID3D12Resource,
    pub pitch: u32,
    /// Left, top, width and height in the frame.
    pub at: [u32; 4],
    pub panes: &'a [Pane],
    /// The scale the panel was drawn at.
    pub unit: f32,
    /// The frame under it stays sharp.
    pub sheer: bool,
    /// The queue the list runs on.
    pub lane: Lane,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct Params {
    part: [f32; 4],
    picture: [f32; 4],
    panes: [[f32; 4]; PANES],
    radii: [f32; PANES],
    sigma: f32,
    count: u32,
    pitch: u32,
    unit: f32,
}

const CONSTANTS: u32 = (size_of::<Params>() / 4) as u32;

/// The part of the frame a panel at `at` is blurred from: left, top, width, height.
fn part(at: [u32; 4], frame: [u32; 2]) -> [u32; 4] {
    let [x, y, width, height] = at;
    let (left, top) = (x.saturating_sub(AROUND), y.saturating_sub(AROUND));
    let (right, bottom) = ((x + width + AROUND).min(frame[0]), (y + height + AROUND).min(frame[1]));
    [left, top, right - left, bottom - top]
}

/// The frame's copy and the two small ones, with their views.
struct Set {
    size: [u32; 2],
    format: DXGI_FORMAT,
    copy: ID3D12Resource,
    small: [ID3D12Resource; 2],
    /// Views of the copy and the small ones, in that order.
    views: ID3D12DescriptorHeap,
    targets: ID3D12DescriptorHeap,
    /// The queue of the lists that hold it, if any does.
    lane: Lane,
    used: u64,
    used_at: std::time::Instant,
}

/// The bytes of a set for a part of `size`, four a pixel in the copy.
fn bytes(size: [u32; 2]) -> u64 {
    let pixels = |size: [u32; 2]| u64::from(size[0]) * u64::from(size[1]);
    pixels(size) * 4 + pixels(size.map(|side| side.div_ceil(SMALLER))) * 2 * 8
}

fn texture(device: &ID3D12Device, size: [u32; 2], format: DXGI_FORMAT, target: bool) -> windows::core::Result<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(size[0]),
        Height: size[1],
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Flags: if target { D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET } else { D3D12_RESOURCE_FLAG_NONE },
        ..Default::default()
    };
    let rest = if target { D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE } else { D3D12_RESOURCE_STATE_COPY_DEST };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain creation of a texture.
    unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, rest, None, &mut made)? };
    let made = made.ok_or_else(windows::core::Error::empty)?;
    crate::hostmem::committed(crate::hostmem::Pool::Sharpen, &heap, &made);
    Ok(made)
}

impl Set {
    fn new(device: &ID3D12Device, size: [u32; 2], format: DXGI_FORMAT, lane: Lane) -> windows::core::Result<Set> {
        let smaller = size.map(|side| side.div_ceil(SMALLER));
        let copy = texture(device, size, format, false)?;
        let small = [texture(device, smaller, SMALL, true)?, texture(device, smaller, SMALL, true)?];
        let heap = |kind, count, flags| {
            let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: kind, NumDescriptors: count, Flags: flags, NodeMask: 0 };
            // SAFETY: plain creation of a heap.
            unsafe { device.CreateDescriptorHeap::<ID3D12DescriptorHeap>(&desc) }
        };
        let views = heap(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, 3, D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE)?;
        let targets = heap(D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 2, D3D12_DESCRIPTOR_HEAP_FLAG_NONE)?;
        // SAFETY: live resources and slots of the heaps just made for them.
        unsafe {
            let step = device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize;
            let first = views.GetCPUDescriptorHandleForHeapStart().ptr;
            for (i, texture) in [&copy, &small[0], &small[1]].into_iter().enumerate() {
                let slot = D3D12_CPU_DESCRIPTOR_HANDLE { ptr: first + i * step };
                device.CreateShaderResourceView(texture, None, slot);
                crate::shows::wrote(slot, Some(texture), "as a panel's glass");
            }
            let step = device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV) as usize;
            let first = targets.GetCPUDescriptorHandleForHeapStart().ptr;
            for (i, texture) in small.iter().enumerate() {
                device.CreateRenderTargetView(texture, None, D3D12_CPU_DESCRIPTOR_HANDLE { ptr: first + i * step });
            }
        }
        Ok(Set { size, format, copy, small, views, targets, lane, used: 0, used_at: std::time::Instant::now() })
    }

    /// Whether no list holds it.
    fn free(&self) -> bool {
        crate::host::references(&self.copy) == 1
    }
}

/// Whether a list of `lane` may take a set that lists of `held` hold (`free`: none does).
fn may_take(free: bool, held: Lane, lane: Lane, shared: bool) -> bool {
    free || shared && held == lane
}

/// The sets, and how many draws there were.
static SETS: Mutex<(Vec<Set>, u64)> = Mutex::new((Vec::new(), 0));

/// TENSOR: lets go of the free sets no draw took for [`UNUSED`]. Once a second.
pub(super) fn give_back() {
    if !GIVES_BACK.on() {
        return;
    }
    let mut gone = Vec::new();
    let left = {
        let mut sets = SETS.lock().unwrap_or_else(|e| e.into_inner());
        let sets = &mut sets.0;
        if sets.is_empty() {
            return;
        }
        let mut i = 0;
        while i < sets.len() {
            if sets[i].used_at.elapsed() >= UNUSED && sets[i].free() {
                gone.push(sets.swap_remove(i));
            } else {
                i += 1;
            }
        }
        sets.len()
    };
    if gone.is_empty() {
        return;
    }
    let freed: u64 = gone.iter().map(|set| bytes(set.size)).sum();
    tracing::info!(
        sets = gone.len(),
        mb = freed >> 20,
        left,
        "panels: textures of their glass no panel needed are given back (LARP_GLASS_GIVE_BACK)"
    );
}

struct Pass {
    root: ID3D12RootSignature,
    small: [ID3D12PipelineState; 3],
    made: Mutex<Vec<(i32, Option<[ID3D12PipelineState; 2]>)>>,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Pass {}
// SAFETY: as above.
unsafe impl Sync for Pass {}

fn pass(device: &ID3D12Device) -> Option<&'static Pass> {
    static PASS: OnceLock<Option<Pass>> = OnceLock::new();
    PASS.get_or_init(|| match Pass::new(device) {
        Ok(pass) => Some(pass),
        Err(e) => {
            tracing::warn!(error = %e, "panels: no glass, they are drawn on a dark ground");
            None
        }
    })
    .as_ref()
}

impl Pass {
    fn new(device: &ID3D12Device) -> windows::core::Result<Pass> {
        use windows::core::s;
        let range = D3D12_DESCRIPTOR_RANGE {
            RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_SRV,
            NumDescriptors: 1,
            OffsetInDescriptorsFromTableStart: D3D12_DESCRIPTOR_RANGE_OFFSET_APPEND,
            ..Default::default()
        };
        let params = [
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE { NumDescriptorRanges: 1, pDescriptorRanges: &range },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_PIXEL,
            },
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_SRV,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    Descriptor: D3D12_ROOT_DESCRIPTOR { ShaderRegister: 1, RegisterSpace: 0 },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_PIXEL,
            },
            crate::host::root_param_constants(0, CONSTANTS),
        ];
        let sampler = D3D12_STATIC_SAMPLER_DESC {
            Filter: D3D12_FILTER_MIN_MAG_MIP_LINEAR,
            AddressU: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressV: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressW: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            ComparisonFunc: D3D12_COMPARISON_FUNC_NEVER,
            MaxLOD: f32::MAX,
            ShaderVisibility: D3D12_SHADER_VISIBILITY_PIXEL,
            ..Default::default()
        };
        let desc = D3D12_ROOT_SIGNATURE_DESC {
            NumParameters: params.len() as u32,
            pParameters: params.as_ptr(),
            NumStaticSamplers: 1,
            pStaticSamplers: &sampler,
            Flags: D3D12_ROOT_SIGNATURE_FLAG_NONE,
        };
        // SAFETY: the description points at the live parameters, range and sampler; the blob's bytes are used before it
        // is dropped.
        let root: ID3D12RootSignature = unsafe {
            let mut blob: Option<windows::Win32::Graphics::Direct3D::ID3DBlob> = None;
            D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None)?;
            let blob = blob.ok_or_else(windows::core::Error::empty)?;
            let bytes = std::slice::from_raw_parts(blob.GetBufferPointer().cast::<u8>(), blob.GetBufferSize());
            device.CreateRootSignature(0, bytes)?
        };
        let small = [
            pipeline(device, &root, s!("smaller"), SMALL, false)?,
            pipeline(device, &root, s!("across"), SMALL, false)?,
            pipeline(device, &root, s!("along"), SMALL, false)?,
        ];
        Ok(Pass { root, small, made: Mutex::default() })
    }

    /// The pipelines that draw panes and sheer pictures into a frame of `format`.
    fn panes(&self, device: &ID3D12Device, format: DXGI_FORMAT) -> Option<[ID3D12PipelineState; 2]> {
        let mut made = self.made.lock().unwrap_or_else(|e| e.into_inner());
        if let Some((_, pipeline)) = made.iter().find(|m| m.0 == format.0) {
            return pipeline.clone();
        }
        let make = |entry| pipeline(device, &self.root, entry, format, true);
        let pipeline = make(windows::core::s!("glass"))
            .and_then(|glass| Ok([glass, make(windows::core::s!("sheer"))?]))
            .inspect_err(|e| tracing::warn!(error = %e, format = format.0, "panels: no glass for this format"))
            .ok();
        made.push((format.0, pipeline.clone()));
        pipeline
    }
}

fn pipeline(
    device: &ID3D12Device,
    root: &ID3D12RootSignature,
    entry: windows::core::PCSTR,
    format: DXGI_FORMAT,
    blend: bool,
) -> windows::core::Result<ID3D12PipelineState> {
    use windows::core::s;
    let vs = crate::host::compile(SOURCE, s!("corner"), s!("vs_5_1"))?;
    let ps = crate::host::compile(SOURCE, entry, s!("ps_5_1"))?;
    let code = |bytes: &[u8]| D3D12_SHADER_BYTECODE { pShaderBytecode: bytes.as_ptr().cast(), BytecodeLength: bytes.len() };
    let mut blending = D3D12_BLEND_DESC::default();
    blending.RenderTarget[0] = D3D12_RENDER_TARGET_BLEND_DESC {
        BlendEnable: blend.into(),
        SrcBlend: D3D12_BLEND_ONE,
        DestBlend: D3D12_BLEND_INV_SRC_ALPHA,
        BlendOp: D3D12_BLEND_OP_ADD,
        SrcBlendAlpha: D3D12_BLEND_ONE,
        DestBlendAlpha: D3D12_BLEND_INV_SRC_ALPHA,
        BlendOpAlpha: D3D12_BLEND_OP_ADD,
        LogicOp: D3D12_LOGIC_OP_NOOP,
        RenderTargetWriteMask: D3D12_COLOR_WRITE_ENABLE_ALL.0 as u8,
        ..Default::default()
    };
    let mut targets = [DXGI_FORMAT_UNKNOWN; 8];
    targets[0] = format;
    // SAFETY: the description points at live data through the call.
    unsafe {
        let desc = D3D12_GRAPHICS_PIPELINE_STATE_DESC {
            pRootSignature: std::mem::transmute_copy(root),
            VS: code(&vs[..]),
            PS: code(&ps[..]),
            BlendState: blending,
            SampleMask: u32::MAX,
            RasterizerState: D3D12_RASTERIZER_DESC {
                FillMode: D3D12_FILL_MODE_SOLID,
                CullMode: D3D12_CULL_MODE_NONE,
                DepthClipEnable: true.into(),
                ..Default::default()
            },
            PrimitiveTopologyType: D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
            NumRenderTargets: 1,
            RTVFormats: targets,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            ..Default::default()
        };
        device.CreateGraphicsPipelineState(&desc)
    }
}

/// Whether panels can lie on glass in a frame of `format`: one whose colours are display values that this pass can blur
/// and tint as they are.
pub(super) fn can(host: &crate::host::Host, format: DXGI_FORMAT) -> bool {
    let shown = match format {
        DXGI_FORMAT_R8G8B8A8_UNORM | DXGI_FORMAT_B8G8R8A8_UNORM => true,
        DXGI_FORMAT_R10G10B10A2_UNORM => !crate::hdr::hdr_active(),
        _ => false,
    };
    shown && pass(&host.device).is_some_and(|pass| pass.panes(&host.device, format).is_some())
}

/// Records into `list` the panel `ink` over `back`, `frame` large, of `format` and in the copy-destination state, in which
/// it is left. The list's heaps, root signature, pipeline, targets, viewport, scissor and topology are not put back.
/// Returns what the caller keeps until the list has run, or none if nothing was recorded.
pub(super) fn record(
    host: &crate::host::Host,
    list: &ID3D12GraphicsCommandList,
    back: &ID3D12Resource,
    format: DXGI_FORMAT,
    frame: [u32; 2],
    ink: &Ink,
) -> Option<Vec<ID3D12Resource>> {
    let pass = pass(&host.device)?;
    let [panes, sheer] = pass.panes(&host.device, format)?;
    if ink.sheer {
        return cover(host, list, back, pass, &sheer, ink);
    }
    let from = part(ink.at, frame);
    let size = [from[2], from[3]].map(|side| side.next_multiple_of(STEP));
    let mut sets = SETS.lock().unwrap_or_else(|e| e.into_inner());
    let (sets, draws) = &mut *sets;
    *draws += 1;
    let now = *draws;
    sets.retain(|set| now - set.used < IDLE || !set.free());
    let shared = SHARED.on();
    let fits = |set: &Set| set.size == size && set.format == format && may_take(set.free(), set.lane, ink.lane, shared);
    let i = match sets.iter().position(fits) {
        Some(i) => i,
        None => {
            let made = Set::new(&host.device, size, format, ink.lane)
                .inspect_err(|e| tracing::warn!(error = %e, "panels: no textures for their glass"))
                .ok()?;
            sets.push(made);
            sets.len() - 1
        }
    };
    let set = &mut sets[i];
    set.lane = ink.lane;
    set.used = now;
    set.used_at = std::time::Instant::now();

    let mut params = Params {
        part: from.map(|v| v as f32),
        picture: ink.at.map(|v| v as f32),
        panes: [[0.0; 4]; PANES],
        radii: [0.0; PANES],
        sigma: SIGMA * frame[1] as f32 / 1080.0 / SMALLER as f32,
        count: ink.panes.len().min(PANES) as u32,
        pitch: ink.pitch,
        unit: ink.unit.max(1.0).round(),
    };
    for (i, pane) in ink.panes.iter().take(PANES).enumerate() {
        params.panes[i] = [pane.x, pane.y, pane.width, pane.height].map(|v| v as f32);
        params.radii[i] = pane.radius as f32;
    }
    let small = [from[2], from[3]].map(|side| side.div_ceil(SMALLER));
    let place = |resource: &ID3D12Resource| D3D12_TEXTURE_COPY_LOCATION {
        // SAFETY: a borrowed pointer the location never releases.
        pResource: unsafe { std::mem::transmute_copy(resource) },
        Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
        Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
    };
    const READ: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE;
    const DRAWN: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_RENDER_TARGET;
    const FROM: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_COPY_SOURCE;
    const TO: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_COPY_DEST;
    let target = host.rtv(0, Some(back), None);
    // SAFETY: an open list; the frame in the state the caller says and the set in its state of rest, where this leaves
    // them; the lists that hold the set run on this one's queue, before it or after, and the caller keeps it and the
    // picture until this one has run.
    unsafe {
        let step = host.device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        let views = set.views.GetGPUDescriptorHandleForHeapStart().ptr;
        let step_target = host.device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV) as usize;
        let targets = set.targets.GetCPUDescriptorHandleForHeapStart().ptr;
        let draw = |pipeline: &ID3D12PipelineState, view: u64, target, [x, y, width, height]: [u32; 4]| {
            list.SetPipelineState(pipeline);
            list.SetGraphicsRootDescriptorTable(0, D3D12_GPU_DESCRIPTOR_HANDLE { ptr: views + view * u64::from(step) });
            list.OMSetRenderTargets(1, Some(&target), false, None);
            list.RSSetViewports(&[D3D12_VIEWPORT {
                TopLeftX: x as f32,
                TopLeftY: y as f32,
                Width: width as f32,
                Height: height as f32,
                MinDepth: 0.0,
                MaxDepth: 1.0,
            }]);
            list.RSSetScissorRects(&[RECT { left: x as i32, top: y as i32, right: (x + width) as i32, bottom: (y + height) as i32 }]);
            list.DrawInstanced(3, 1, 0, 0);
        };
        let small_target = |i: usize| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: targets + i * step_target };

        list.ResourceBarrier(&[transition(back, TO, FROM)]);
        let taken = D3D12_BOX { left: from[0], top: from[1], front: 0, right: from[0] + from[2], bottom: from[1] + from[3], back: 1 };
        list.CopyTextureRegion(&place(&set.copy), 0, 0, 0, &place(back), Some(&taken));
        list.ResourceBarrier(&[
            transition(back, FROM, DRAWN),
            transition(&set.copy, TO, READ),
            transition(&set.small[0], READ, DRAWN),
        ]);
        list.SetDescriptorHeaps(&[Some(set.views.clone())]);
        list.SetGraphicsRootSignature(&pass.root);
        list.SetGraphicsRootShaderResourceView(1, ink.buffer.GetGPUVirtualAddress());
        list.SetGraphicsRoot32BitConstants(2, CONSTANTS, (&raw const params).cast(), 0);
        list.IASetPrimitiveTopology(windows::Win32::Graphics::Direct3D::D3D_PRIMITIVE_TOPOLOGY(4));
        let all = [0, 0, small[0], small[1]];
        draw(&pass.small[0], 0, small_target(0), all);
        list.ResourceBarrier(&[transition(&set.small[0], DRAWN, READ), transition(&set.small[1], READ, DRAWN)]);
        draw(&pass.small[1], 1, small_target(1), all);
        list.ResourceBarrier(&[transition(&set.small[1], DRAWN, READ), transition(&set.small[0], READ, DRAWN)]);
        draw(&pass.small[2], 2, small_target(0), all);
        list.ResourceBarrier(&[transition(&set.small[0], DRAWN, READ), transition(&set.copy, READ, TO)]);
        draw(&panes, 1, target, ink.at);
        list.ResourceBarrier(&[transition(back, DRAWN, TO)]);
    }
    Some(vec![ink.buffer.clone(), set.copy.clone(), set.small[0].clone(), set.small[1].clone()])
}

/// [`record`] for a sheer panel.
fn cover(
    host: &crate::host::Host,
    list: &ID3D12GraphicsCommandList,
    back: &ID3D12Resource,
    pass: &Pass,
    pipeline: &ID3D12PipelineState,
    ink: &Ink,
) -> Option<Vec<ID3D12Resource>> {
    let [x, y, width, height] = ink.at;
    let params = Params {
        part: [0.0; 4],
        picture: ink.at.map(|v| v as f32),
        panes: [[0.0; 4]; PANES],
        radii: [0.0; PANES],
        sigma: 1.0,
        count: 0,
        pitch: ink.pitch,
        unit: 1.0,
    };
    let target = host.rtv(0, Some(back), None);
    // SAFETY: an open list, the frame in the state the caller says, where this leaves it; the caller keeps the picture
    // until the list has run. The program reads no texture, so the table is left unset.
    unsafe {
        list.ResourceBarrier(&[transition(back, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_RENDER_TARGET)]);
        list.SetGraphicsRootSignature(&pass.root);
        list.SetPipelineState(pipeline);
        list.SetGraphicsRootShaderResourceView(1, ink.buffer.GetGPUVirtualAddress());
        list.SetGraphicsRoot32BitConstants(2, CONSTANTS, (&raw const params).cast(), 0);
        list.IASetPrimitiveTopology(windows::Win32::Graphics::Direct3D::D3D_PRIMITIVE_TOPOLOGY(4));
        list.OMSetRenderTargets(1, Some(&target), false, None);
        list.RSSetViewports(&[D3D12_VIEWPORT {
            TopLeftX: x as f32,
            TopLeftY: y as f32,
            Width: width as f32,
            Height: height as f32,
            MinDepth: 0.0,
            MaxDepth: 1.0,
        }]);
        list.RSSetScissorRects(&[RECT { left: x as i32, top: y as i32, right: (x + width) as i32, bottom: (y + height) as i32 }]);
        list.DrawInstanced(3, 1, 0, 0);
        list.ResourceBarrier(&[transition(back, D3D12_RESOURCE_STATE_RENDER_TARGET, D3D12_RESOURCE_STATE_COPY_DEST)]);
    }
    Some(vec![ink.buffer.clone()])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_blurred_stays_in_the_frame() {
        assert_eq!(part([400, 300, 1050, 700], [1920, 1080]), [336, 236, 1178, 828]);
        assert_eq!(part([14, 14, 268, 140], [1920, 1080]), [0, 0, 346, 218]);
        assert_eq!(part([0, 0, 640, 480], [640, 480]), [0, 0, 640, 480]);
    }

    #[test]
    fn lists_of_one_queue_share_a_set() {
        use Lane::{Graphics, Pictures};
        assert!(may_take(false, Pictures, Pictures, true) && may_take(false, Graphics, Graphics, true));
        assert!(!may_take(false, Graphics, Pictures, true) && !may_take(false, Pictures, Graphics, true), "two queues at once");
        assert!(may_take(true, Graphics, Pictures, true));
        // The switch off: only one no list holds.
        assert!(!may_take(false, Pictures, Pictures, false) && may_take(true, Graphics, Pictures, false));
    }

    #[test]
    fn a_set_for_the_menu_takes_five_megabytes() {
        assert_eq!(bytes([1216, 1024]), 1216 * 1024 * 4 + 152 * 128 * 16);
        assert_eq!(bytes([1216, 1024]) >> 20, 5);
    }

    #[test]
    fn the_programs_compile_and_the_constants_fit() {
        use windows::core::s;
        for (entry, target) in [
            (s!("corner"), s!("vs_5_1")), (s!("smaller"), s!("ps_5_1")), (s!("across"), s!("ps_5_1")),
            (s!("along"), s!("ps_5_1")), (s!("glass"), s!("ps_5_1")), (s!("sheer"), s!("ps_5_1")),
        ] {
            crate::host::compile(SOURCE, entry, target).unwrap();
        }
        // (A root signature holds 64 words: a table takes one, a view two.)
        assert!(CONSTANTS + 3 <= 64);
    }

    /// The counter over a frame, on the card, then a warning: what is beside them stays as it was, and under them the
    /// frame is blurred. Then the progress, on glass at the foot. Then the menu.
    /// `LARP_TEST_FRAME`: a frame, four bytes a pixel, in place of the stripes; `LARP_TEST_SIZE`: its size if it is not
    /// 1920x1080, for the counter alone; `LARP_TEST_OUT`: where the result goes, laid out the same.
    #[test]
    #[ignore = "requires a D3D12 device"]
    fn panels_change_what_is_under_them_alone() {
        use larp_overlay::Vram;
        use larp_overlay::perf::{Cpu, FrameGeneration, Full, Lows};
        use crate::overlay::settings::{Control, Row, Setting};
        use crate::overlay::{Lane, Notice, PerfView, SettingsView, record, show, show_at_top, show_in_corner};
        let size = std::env::var("LARP_TEST_SIZE").unwrap_or("1920x1080".into());
        let [width, height] = size.split('x').map(|side| side.parse().unwrap()).collect::<Vec<usize>>()[..] else { panic!("{size}") };
        let host = crate::host::host().unwrap();
        let stripes = || (0..width * height).flat_map(|i| if i % width / 4 % 2 == 0 { [0, 0, 0, 255] } else { [240, 120, 60, 255] }).collect();
        let frame: Vec<u8> = std::env::var("LARP_TEST_FRAME").map_or_else(|_| stripes(), |path| std::fs::read(path).unwrap());
        assert_eq!(frame.len(), width * height * 4);
        let pitch = width * 4;
        let (from, data) = host.upload_buffer(crate::hostmem::Pool::Upload, frame.len() as u64).unwrap();
        // SAFETY: the mapped buffer is that large.
        unsafe { std::ptr::copy_nonoverlapping(frame.as_ptr(), data, frame.len()) };
        let format = DXGI_FORMAT_R8G8B8A8_UNORM;
        let back = texture(&host.device, [width as u32, height as u32], format, true).unwrap();
        // SAFETY: objects of this test's, which waits for the card before it lets go of them.
        let shot = |name: &str| -> Vec<u8> { let (read, spent) = unsafe {
            let queue: ID3D12CommandQueue = host.device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC::default()).unwrap();
            let fence: ID3D12Fence = host.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
            let allocator: ID3D12CommandAllocator = host.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
            let mut sent = 0;
            let mut run = |draws: usize, last: bool| {
                let list: ID3D12GraphicsCommandList =
                    host.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None).unwrap();
                let rest = D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE;
                list.ResourceBarrier(&[transition(&back, rest, D3D12_RESOURCE_STATE_COPY_DEST)]);
                let footprint = D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                    Offset: 0,
                    Footprint: D3D12_SUBRESOURCE_FOOTPRINT { Format: format, Width: width as u32, Height: height as u32, Depth: 1, RowPitch: pitch as u32 },
                };
                let source = D3D12_TEXTURE_COPY_LOCATION {
                    pResource: std::mem::transmute_copy(&from),
                    Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
                    Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: footprint },
                };
                let to = D3D12_TEXTURE_COPY_LOCATION {
                    pResource: std::mem::transmute_copy(&back),
                    Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
                    Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
                };
                list.CopyTextureRegion(&to, 0, 0, 0, &source, None);
                let mut kept = Vec::new();
                for _ in 0..draws {
                    kept.extend(record(host, &list, &back, format, width as u32, height as u32, Lane::Graphics));
                }
                assert_eq!(kept.len(), draws);
                list.ResourceBarrier(&[transition(&back, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
                let read = last.then(|| crate::capture::read_back(&host.device, &list, &back).unwrap());
                list.ResourceBarrier(&[transition(&back, D3D12_RESOURCE_STATE_COPY_SOURCE, rest)]);
                list.Close().unwrap();
                let began = std::time::Instant::now();
                queue.ExecuteCommandLists(&[Some(windows::core::Interface::cast(&list).unwrap())]);
                sent += 1;
                queue.Signal(&fence, sent).unwrap();
                while fence.GetCompletedValue() < sent {
                    std::thread::yield_now();
                }
                host.device.GetDeviceRemovedReason().unwrap();
                (read, began.elapsed().as_secs_f64() * 1000.0)
            };
            // One in a list, as in a present: the card then reads the panel's picture anew.
            let mut each: Vec<f64> = (0..31).map(|_| run(1, false).1 - run(0, false).1).collect();
            each.sort_by(f64::total_cmp);
            (run(1, true).0.unwrap(), each[15])
        };
        eprintln!("{name}: {spent:.3} ms of the card");
        let (buffer, footprint) = read;
        let row = footprint.Footprint.RowPitch as usize;
        let mut data = std::ptr::null_mut();
        // SAFETY: a read-back buffer the card is through with, that large.
        let bytes = unsafe {
            buffer.Map(0, None, Some(&mut data)).unwrap();
            std::slice::from_raw_parts(data.cast::<u8>().add(footprint.Offset as usize), row * (height - 1) + pitch)
        };
        let shown: Vec<u8> = bytes.chunks(row).flat_map(|row| &row[..pitch]).copied().collect();
        if let Ok(path) = std::env::var("LARP_TEST_OUT") {
            std::fs::write(format!("{path}/{name}-{width}x{height}.rgba"), &shown).unwrap();
        }
        shown };
        let line = |of: &[u8], y: usize| of[y * pitch..(y + 1) * pitch].to_vec();
        let small = PerfView {
            russian: true,
            fps: Some(24.0),
            frame_ms: Some(41.6),
            frames_ms: (0..240).map(|i| if i % 90 == 50 { 88.0 } else { 40.0 + (i % 7) as f32 }).collect(),
            frame_generation: Some(FrameGeneration { backend: "TENSOR".into(), ratio: 6.0, fps: 144.0 }),
            memory: Some((0, 4 << 30)),
            ..PerfView::default()
        };
        let large = PerfView {
            render: Some(([1120, 624], [1920, 1080])),
            lows: Some(Lows { one_percent_ms: 52.6, tenth_percent_ms: 71.4, longest_ms: 88.0 }),
            full: Some(Box::new(Full {
                gpu_percent: Some(97.0),
                cpu: Some(Cpu { own: 46.0, pc: 62.0, busiest_thread: Some(71.0) }),
                ram: 9 << 30,
                ram_total: 16 << 30,
                vram: Some(Vram { used: 3_650_000_000, budget: 4 << 30, ..Vram::default() }),
                ..Full::default()
            })),
            ..small.clone()
        };
        let mut short = large.clone();
        short.full.as_mut().unwrap().vram.as_mut().unwrap().budget = 3_500_000_000;
        let unit = height as f32 / 1080.0;
        let at = |v: f32| (v * unit) as usize;
        for (name, view, foot) in [
            ("f9-small", small.clone(), 166.0),
            ("f9-large", large, 574.0),
            ("f9-english", PerfView { russian: false, ..short.clone() }, 610.0),
            ("f9-warning", short, 610.0),
        ] {
            show_in_corner(view);
            let shown = shot(name);
            for y in [at(28.0), at(foot + 4.0), height - 1] {
                assert!(line(&shown, y) == line(&frame, y), "{name}: {y}");
            }
            let (now, was) = (line(&shown, at(60.0)), line(&frame, at(60.0)));
            assert!(now[..at(28.0) * 4] == was[..at(28.0) * 4] && now[at(372.0) * 4..] == was[at(372.0) * 4..], "{name}");
            assert_ne!(now, was);
        }
        crate::overlay::hide_corner();
        if size != "1920x1080" {
            return;
        }
        show_at_top(Notice::Warning { headline: "Low memory".into(), detail: "Lower the textures".into(), keys: Vec::new() });
        let shown = shot("warning");
        assert!(line(&shown, 300) == line(&frame, 300) && line(&shown, height - 10) == line(&frame, height - 10));
        assert_eq!(line(&shown, 40)[..400 * 4], line(&frame, 40)[..400 * 4]);
        assert_ne!(line(&shown, 40), line(&frame, 40));

        show_at_top(Notice::Progress { part: 0.72, headline: "Собираем недостающие шейдеры".into(), detail: Some("76 926 из 111 668".into()), held: false });
        show_in_corner(small);
        let shown = shot("progress");
        assert!(line(&shown, 500) == line(&frame, 500) && line(&shown, 100)[700 * 4..] == line(&frame, 100)[700 * 4..]);
        // Its window of 408 x 104 stands 45 over the edge, and nothing beside it changes.
        assert!([height - 155, height - 40].iter().all(|&y| line(&shown, y) == line(&frame, y)));
        let (now, was, side) = (line(&shown, height - 60), line(&frame, height - 60), (width - 408) / 2);
        assert!(now[..side * 4] == was[..side * 4] && now[(width - side) * 4..] == was[(width - side) * 4..]);
        assert_ne!(now[side * 4..(width - side) * 4], was[side * 4..(width - side) * 4]);

        let row = |(label, value, icon): (&str, &str, _)| {
            let control = Control::Choice { text: value.into(), less: true, more: true };
            Row::Setting(Setting { label: label.into(), control, note: None, quiet: false, icon })
        };
        show(SettingsView {
            sections: ["Главное", "Картинка", "Управление", "Клавиши", "Опыты"].map(String::from).into(),
            icons: vec!["sliders-horizontal", "image", "gamepad-2", "keyboard", "flask-conical"],
            section: 0,
            rows: [
                ("Апскейлер", "TENSOR", "maximize-2"), ("Режим апскейлера", "Баланс", "gauge"), ("Резкость", "0,3", "sparkles"),
                ("Предел кадров", "120", "timer"), ("Генерация кадров", "6×", "layers"), ("Чем дорисовывать", "TENSOR", "cpu"),
                ("NVIDIA Reflex", "С разгоном", "zap"), ("Текстуры", "На уровень ниже", "image"), ("Машины", "85 %", "car"),
            ].map(row).into(),
            selected: 4,
            lead: None,
            about: "Дорисовывает кадры между настоящими. Нужен апскейлер.".into(),
            row_keys: Vec::new(),
            sheet_keys: Vec::new(),
        });
        let shown = shot("menu");
        crate::overlay::hide_top();
        let alone = shot("menu");
        crate::overlay::hide();
        crate::overlay::hide_corner();
        // What is beside it stays as it was, and there is no progress while it is open.
        assert!(line(&shown, height - 10) == line(&frame, height - 10));
        assert!(shown == alone);
        // (Between two rows, where no letter is.)
        let (now, was, side) = (line(&shown, 620), line(&frame, 620), (width - 1050) / 2);
        assert!(now[..side * 4] == was[..side * 4] && now[(width - side) * 4..] == was[(width - side) * 4..]);
        // Under it is no stripe left, and it is dark enough for white letters whatever the frame is.
        let pane: Vec<u8> = now[(side + 2) * 4..(width - side - 20) * 4].iter().step_by(4).copied().collect();
        assert!(pane.windows(2).all(|two| two[0].abs_diff(two[1]) < 4), "{pane:?}");
        assert!(pane.iter().all(|&red| red < 128), "{pane:?}");
    }
}
