// The layer's use of D3D12 Memory Allocator (D3D12MemAlloc.h, D3D12MemAlloc.cpp: AMD's, v3.3.0, as
// released; LICENSE.txt, NOTICES.txt), as C functions for `larp_gpu::texheap`.
//
// A texture is placed in a piece of a heap in one of the allocator's pools. Render and depth
// targets have a separate pool for the lowest resource heap tier. The non-target pools are
// separated by size and alignment.
// The pools have a fixed heap size. That is what keeps the allocator's own budget rule out: in its
// default pools, and in a pool that sizes its heaps itself, an allocation made while the process is
// over the system's budget gets a heap of its own before the heaps there are looked at
// (`CalcAllocationParams`, `AllocateMemory`), so their free space is never taken again and every
// texture is a heap. A pool with a fixed heap size has no such path. Whether a pool may make a heap
// is the caller's word (`grow`).
//
// A small texture is placed on 4 KiB where the host allows it (`on_4k`): at the default alignment
// every texture takes a multiple of 64 KiB, and most streamed textures are smaller than that. The
// allocator asks for it only on its own `CreateResource` path, which would own the texture; here
// the caller's `AllocateMemory` is given the sizes the device answers. These textures have heaps of
// their own: tens of thousands of pieces of a few KiB, taken and given back among pieces of
// megabytes, leave free space in which no large texture fits, and a heap is then made for one with
// hundreds of megabytes free (a drive as a Series S: 12 heaps made so with 600 to 870 MB free).
//
// The piece is the texture's private data, so it goes back to the allocator when the host destroys
// the texture, whoever held it last. It is held through a `Piece` of this file's, which counts what
// each heap of the pools holds: a heap goes back to the system only once it is empty, so the layer
// moves the textures out of the heaps that hold little (`larp_d3d12ma_sparse`,
// `larp_d3d12ma_relocate`, `crate::mips` `compact`), and those heaps empty. (LarpCity PR #5691.)
//
// No exception leaves this file: its functions are called from Rust, and an exception unwound
// across that boundary ends the process. The counts of the heaps grow a map and a vector, which may
// throw `std::bad_alloc` when the process is short of memory, as it is when the card is past its
// budget; each exported function catches what is thrown, gives back what it took (the allocator's
// allocation of a piece not yet held), and answers `E_OUTOFMEMORY` (`E_FAIL` for anything else),
// or for those that answer nothing, the empty answer. (LarpCity PR #5691.)
//
// TENSOR: past what the card has room for (`larp_d3d12ma_texture`'s `room`) a texture that is no target
// is placed in a heap of the PC's memory, which the card reads over the bus: pools of their own, one
// for each of the card's. Windows else takes that much of the process's heaps off the card by its own
// choice, the render targets and the geometry among them, and brings nothing back.
#include "D3D12MemAlloc.h"

#include <algorithm>
#include <atomic>
#include <mutex>
#include <shared_mutex>
#include <cstring>
#include <new>
#include <unordered_map>
#include <vector>

// For the tests (`texheap`): the next this many growths of the heaps' counts throw as an
// allocation that fails would. Zero otherwise. (LarpCity PR #5691.)
static std::atomic<int> fail_growths{0};

extern "C" void larp_d3d12ma_fail_growths(int count) { fail_growths = count; }

// Before each growth of the heaps' counts: throws where the tests asked it to.
static void growth() {
    int left = fail_growths.load();
    while (left > 0) {
        if (fail_growths.compare_exchange_weak(left, left - 1)) throw std::bad_alloc();
    }
}

// What `body` answers, or what it threw, as an HRESULT.
template <class Body>
static HRESULT guarded(Body&& body) noexcept {
    try {
        return body();
    } catch (const std::bad_alloc&) {
        return E_OUTOFMEMORY;
    } catch (...) {
        return E_FAIL;
    }
}

// {5C2E8E1B-93F4-4B0C-A6D1-3E7F0B2A9C44}
static const GUID PIECE = { 0x5c2e8e1b, 0x93f4, 0x4b0c, { 0xa6, 0xd1, 0x3e, 0x7f, 0x0b, 0x2a, 0x9c, 0x44 } };

namespace D3D12MA {
// D3D12MemAlloc.cpp: the TLSF worst-case search narrowed to the lists that can hold the allocation.
extern std::atomic<bool> g_LarpTlsfNarrowSearch;
// And a pool's heap made with the pool's lock let go.
extern std::atomic<bool> g_LarpGrowUnlocked;
}

// `larp_d3d12ma_create`'s flags.
static const UINT32 LARP_D3D12MA_INFO_CACHE = 1;
static const UINT32 LARP_D3D12MA_NARROW_SEARCH = 2;
static const UINT32 LARP_D3D12MA_RESIDENCY = 4;
static const UINT32 LARP_D3D12MA_LARGE_LAST = 8;
static const UINT32 LARP_D3D12MA_GROW_UNLOCKED = 16;

// The residency priority of the heaps of pool `pool`: the placed targets' are moved out of the card's
// memory last, those of streamed textures over 128 KiB first. (TENSOR: the small ones' after those: a
// small texture is read whole, most often by every pixel it is on, a noise or a table by every pixel
// there is; of a large one a frame reads a small part. The small ones first, though 17,000 of
// 18,600 showed their coarsest level only, 405 MB: 46.2 ms a frame for 45.4 on a GTX 1650.)
// With `large_last` the heaps of the class's textures leave in the order of their size, those of the largest last: the
// system takes a lower number first.
static D3D12_RESIDENCY_PRIORITY priority_of(bool large_last, int pool) {
    if (pool == 1) return D3D12_RESIDENCY_PRIORITY_HIGH;
    if (pool == 2) return D3D12_RESIDENCY_PRIORITY_NORMAL;
    const int after = !large_last ? 0 : pool == 4 ? 2 : pool == 3 ? 1 : 0;
    return static_cast<D3D12_RESIDENCY_PRIORITY>(D3D12_RESIDENCY_PRIORITY_LOW + after);
}

// A description as a key: every field, no padding.
struct InfoKey {
    UINT64 words[6];
    bool operator==(const InfoKey& other) const { return std::memcmp(words, other.words, sizeof words) == 0; }
};

struct InfoKeyHash {
    size_t operator()(const InfoKey& key) const {
        UINT64 h = 0xcbf29ce484222325ull;
        for (UINT64 w : key.words) {
            h ^= w;
            h *= 0x100000001b3ull;
            h ^= h >> 29;
        }
        return static_cast<size_t>(h);
    }
};

static InfoKey key_of(const D3D12_RESOURCE_DESC* d) {
    InfoKey k;
    k.words[0] = static_cast<UINT64>(d->Dimension) | static_cast<UINT64>(d->Layout) << 32;
    k.words[1] = d->Alignment;
    k.words[2] = d->Width;
    k.words[3] = static_cast<UINT64>(d->Height) | static_cast<UINT64>(d->DepthOrArraySize) << 32 |
                 static_cast<UINT64>(d->MipLevels) << 48;
    k.words[4] = static_cast<UINT64>(d->Format) | static_cast<UINT64>(d->Flags) << 32;
    k.words[5] = static_cast<UINT64>(d->SampleDesc.Count) | static_cast<UINT64>(d->SampleDesc.Quality) << 32;
    return k;
}

// The most descriptions kept; past it the cache starts again.
static const size_t INFO_KEPT = 16384;

// TENSOR: pool `i + PC` is pool `i`'s in the PC's memory. Targets have none there: in the place of
// theirs is the pool of the textures larger than a heap, each with a heap of its own.
static const int PC = 5;
static const int PC_OWN = PC + 1;
static const int POOLS = 2 * PC;
// TENSOR: in the place of a pool: the piece is a heap of its own on the card, given to a texture of the pools that is to
// stay there (`crate::pictures`; `relocate`'s `to` 3). Of the ordinary priority, as every heap is made.
static const int OWN = -2;

struct Heaps {
    bool cache = false;
    bool residency = false;
    // TENSOR: of the larger textures' heaps the largest leave the card last (`priority_of`).
    bool large_last = false;
    std::shared_mutex infoLock;
    std::unordered_map<InfoKey, D3D12_RESOURCE_ALLOCATION_INFO, InfoKeyHash> infos;
    D3D12MA::Allocator* allocator;
    // Size-segregated pools to bound external fragmentation:
    // [0] medium non-RT (<= 1 MiB, 64 KiB aligned)       -> block / 2 (16 MiB on 8 GB, 32 MiB on 12+ GB)
    // [1] RT / DS targets (<= block)                      -> block     (32 MiB on 8 GB, 64 MiB on 12+ GB)
    // [2] tiny 4 KiB-aligned non-RT (<= 128 KiB)          -> block / 4 (8 MiB on 8 GB, 16 MiB on 12+ GB)
    // [3] large non-RT (1 MiB < size <= 4 MiB)            -> block / 2 (16 MiB on 8 GB, 32 MiB on 12+ GB)
    // [4] xlarge non-RT (> 4 MiB)                       -> block     (32 MiB on 8 GB, 64 MiB on 12+ GB)
    // In compact mode the xlarge pool still covers a full 4K BC7 mip chain (~21 MiB).
    // With larger blocks, non-RT textures above 16 MiB use dedicated heaps.
    // TENSOR: [5] to [9]: in the PC's memory (`PC`); null where the host refused one.
    D3D12MA::Pool* pools[POOLS];
    UINT64 block;
    // Each pool's heap size, by pool.
    UINT64 sizes[POOLS];
    // TENSOR: the card's memory that textures over 1 MiB leave to the smaller ones (`fits`).
    UINT64 small_share = 0;
    // The bytes of pieces taken in each heap of the pools, by heap.
    // (LarpCity PR #5691.)
    std::mutex lock;
    struct Held {
        UINT64 taken;
        int pool;
        // TENSOR: the residency priority the heap has (`larp_d3d12ma_priority`), and whether it is closed
        // (`larp_d3d12ma_close`).
        INT32 priority;
        bool closed;
    };
    std::unordered_map<ID3D12Heap*, Held> taken;
    // TENSOR: the heaps of the pieces of `OWN` with their sizes (under `lock`); how many, and their bytes.
    std::unordered_map<ID3D12Heap*, UINT64> own;
    std::atomic<UINT64> own_count{0}, own_bytes{0};
};

static const UINT64 MEDIUM_MOST = 1ULL << 20;   // 1 MiB
static const UINT64 LARGE_MOST  = 4ULL << 20;   // 4 MiB
static const UINT64 XLARGE_MOST = 16ULL << 20;  // 16 MiB

static D3D12_HEAP_FLAGS holds(int target) {
    return target ? D3D12_HEAP_FLAG_ALLOW_ONLY_RT_DS_TEXTURES : D3D12_HEAP_FLAG_ALLOW_ONLY_NON_RT_DS_TEXTURES;
}

// The pool of a non-committed texture: targets apart, then by 4 KiB
// alignment and size.
static int pool_for(bool target, bool on_small, UINT64 size) {
    if (target) return 1;
    if (on_small) return 2;
    if (size <= MEDIUM_MOST) return 0;
    if (size <= LARGE_MOST) return 3;
    return 4;
}

// A pool's heap size for pools of `block` bytes.
static UINT64 block_for_pool(UINT64 block, int pool) {
    const UINT64 tiny_block = block >= (16ULL << 20) ? (block / 4) : block;
    const UINT64 med_block  = block >= (16ULL << 20) ? (block / 2) : block;
    const UINT64 sizes[5] = { med_block, block, tiny_block, med_block, block };
    return sizes[pool];
}

// TENSOR: the residency priority `heap` of pool `pool` has: the pool's, or the one it was given since,
// which it keeps while it is empty and the allocator's (its private data says so).
// {9E0B6C57-2B1D-4C0E-8C43-6A2F1D7E5B90}
static const GUID PRIORITY = { 0x9e0b6c57, 0x2b1d, 0x4c0e, { 0x8c, 0x43, 0x6a, 0x2f, 0x1d, 0x7e, 0x5b, 0x90 } };
static INT32 priority_now(bool large_last, ID3D12Heap* heap, int pool) {
    INT32 given = 0;
    UINT size = sizeof(given);
    if (SUCCEEDED(heap->GetPrivateData(PRIORITY, &size, &given)) && size == sizeof(given)) return given;
    return priority_of(large_last, pool % PC);
}

// TENSOR: `heap` has its pool's priority again, `priority`. One raised for a moment (`crate::heapuse`) whose last texture
// goes meanwhile is held by nobody any more who would lower it, and the allocator may keep it, empty.
static void lowered(ID3D12Heap* heap, INT32 priority) {
    ID3D12Device1* device = nullptr;
    if (FAILED(heap->GetDevice(__uuidof(ID3D12Device1), reinterpret_cast<void**>(&device)))) return;
    ID3D12Pageable* const pageable = heap;
    const D3D12_RESIDENCY_PRIORITY to = static_cast<D3D12_RESIDENCY_PRIORITY>(priority);
    if (SUCCEEDED(device->SetResidencyPriority(1, &pageable, &to))) heap->SetPrivateData(PRIORITY, 0, nullptr);
    device->Release();
}

// A texture's piece, as its private data: the allocator's allocation, and for a piece of a pool's
// heap its count in `Heaps::taken`, given back with the piece. (LarpCity PR #5691.)
struct Piece final : IUnknown {
    std::atomic<ULONG> refs{1};
    Heaps* heaps;
    D3D12MA::Allocation* allocation;
    ID3D12Heap* heap;
    UINT64 size;
    // The pool it is of; -1: a heap of its own, as is `OWN`.
    int pool;

    Piece(Heaps* h, D3D12MA::Allocation* a, int p) : heaps(h), allocation(a), heap(a->GetHeap()), size(a->GetSize()), pool(p) {
        if (pool >= 0) {
            std::lock_guard<std::mutex> g(heaps->lock);
            growth();
            Heaps::Held& held = heaps->taken[heap];
            if (held.taken == 0) {
                held.priority = priority_now(heaps->large_last, heap, pool);
                held.closed = D3D12MA::LarpInClosedHeap(allocation);
            }
            held.taken += size;
            held.pool = pool;
        } else if (pool == OWN) {
            std::lock_guard<std::mutex> g(heaps->lock);
            growth();
            heaps->own[heap] = size;
            heaps->own_count += 1;
            heaps->own_bytes += size;
        }
    }
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** out) override {
        if (IsEqualIID(riid, IID_IUnknown)) {
            *out = static_cast<IUnknown*>(this);
            AddRef();
            return S_OK;
        }
        *out = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override {
        const ULONG left = --refs;
        if (left == 0) {
            if (pool >= 0) {
                std::lock_guard<std::mutex> g(heaps->lock);
                auto it = heaps->taken.find(heap);
                if (it != heaps->taken.end()) {
                    it->second.taken -= (std::min)(it->second.taken, size);
                    if (it->second.taken == 0) {
                        const INT32 of_pool = priority_of(heaps->large_last, pool % PC);
                        if (it->second.priority != of_pool) lowered(heap, of_pool);
                        heaps->taken.erase(it);
                    }
                }
            } else if (pool == OWN) {
                std::lock_guard<std::mutex> g(heaps->lock);
                heaps->own.erase(heap);
                heaps->own_count -= 1;
                heaps->own_bytes -= size;
            }
            allocation->Release();
            delete this;
        }
        return left;
    }
};

// The piece holding `allocation`, of `pool`; none where it could not be made (its count in
// `Heaps::taken`, or the piece itself, wanted memory there was not), and the allocation is then
// given back, as nothing holds it. Throws nothing.
static Piece* piece_for(Heaps* heaps, D3D12MA::Allocation* allocation, int pool) noexcept {
    try {
        return new Piece(heaps, allocation, pool);
    } catch (...) {
        // A constructor that throws leaves no count behind: the map's growth is the last step.
        allocation->Release();
        return nullptr;
    }
}

// The piece `texture` holds, with a reference; none for a texture not placed here.
static Piece* piece_of(ID3D12Resource* texture) {
    IUnknown* held = nullptr;
    UINT size = sizeof(held);
    if (FAILED(texture->GetPrivateData(PIECE, &size, &held)) || size != sizeof(held) || !held) return nullptr;
    return static_cast<Piece*>(held);
}

// The allocator and its size-segregated pools of heaps.
static HRESULT create(ID3D12Device* device, IDXGIAdapter* adapter, UINT64 block, UINT32 flags, UINT64 small_share, Heaps** heaps) {
    D3D12MA::ALLOCATOR_DESC desc = {};
    desc.pDevice = device;
    desc.pAdapter = adapter;
    // A heap is not zeroed at its making: a piece holds what the texture before it held anyway.
    desc.Flags = D3D12MA::ALLOCATOR_FLAG_DEFAULT_POOLS_NOT_ZEROED;
    Heaps* made = new Heaps();
    made->allocator = nullptr;
    for (D3D12MA::Pool*& pool : made->pools) pool = nullptr;
    made->block = block;
    made->cache = (flags & LARP_D3D12MA_INFO_CACHE) != 0;
    made->residency = (flags & LARP_D3D12MA_RESIDENCY) != 0;
    made->large_last = (flags & LARP_D3D12MA_LARGE_LAST) != 0;
    D3D12MA::g_LarpTlsfNarrowSearch.store((flags & LARP_D3D12MA_NARROW_SEARCH) != 0, std::memory_order_relaxed);
    D3D12MA::g_LarpGrowUnlocked.store((flags & LARP_D3D12MA_GROW_UNLOCKED) != 0, std::memory_order_relaxed);
    made->small_share = small_share;
    for (int i = 0; i < POOLS; ++i) made->sizes[i] = block_for_pool(block, i % PC);
    HRESULT hr = D3D12MA::CreateAllocator(&desc, &made->allocator);
    for (int i = 0; SUCCEEDED(hr) && i < POOLS; ++i) {
        D3D12MA::POOL_DESC pool = {};
        pool.Flags = D3D12MA_RECOMMENDED_POOL_FLAGS;
        pool.HeapProperties.Type = D3D12_HEAP_TYPE_DEFAULT;
        pool.HeapFlags = holds(i == 1) | D3D12MA_RECOMMENDED_HEAP_FLAGS;
        pool.BlockSize = made->sizes[i];
        if (made->residency && i < PC) pool.ResidencyPriority = priority_of(made->large_last, i);
        if (i >= PC) {
            pool.HeapProperties.Type = D3D12_HEAP_TYPE_CUSTOM;
            pool.HeapProperties.CPUPageProperty = D3D12_CPU_PAGE_PROPERTY_NOT_AVAILABLE;
            pool.HeapProperties.MemoryPoolPreference = D3D12_MEMORY_POOL_L0;
        }
        if (i == PC_OWN) {
            pool.Flags = D3D12MA::POOL_FLAG_ALWAYS_COMMITTED;
            pool.BlockSize = 0;
        }
        hr = made->allocator->CreatePool(&pool, &made->pools[i]);
        if (FAILED(hr) && i >= PC) {
            made->pools[i] = nullptr;
            hr = S_OK;
        }
    }
    if (FAILED(hr)) {
        for (D3D12MA::Pool* pool : made->pools)
            if (pool) pool->Release();
        if (made->allocator) made->allocator->Release();
        delete made;
        return hr;
    }
    *heaps = made;
    return S_OK;
}

extern "C" HRESULT larp_d3d12ma_create(ID3D12Device* device, IDXGIAdapter* adapter, UINT64 block, UINT32 flags, UINT64 small_share,
                                       Heaps** heaps) {
    *heaps = nullptr;
    return guarded([&] { return create(device, adapter, block, flags, small_share, heaps); });
}

// TENSOR: the bytes of pool `i`'s heaps (a pass over them, made only where a heap is to be made).
static UINT64 pool_bytes(Heaps* heaps, int i) {
    if (!heaps->pools[i]) return 0;
    D3D12MA::Statistics s = {};
    heaps->pools[i]->GetStatistics(&s);
    return s.BlockBytes;
}

// TENSOR: whether a heap of `bytes` for pool `pool` of the card's may be made there, where the textures
// may take `room` more. One of textures over 1 MiB leaves what the smaller ones have not yet taken of
// their share: a small texture is all that is left of a far or thinned one and is read texel by texel,
// while of a large one a frame reads a small part.
static bool fits(Heaps* heaps, int pool, UINT64 bytes, UINT64 room) {
    if (pool >= 3) {
        const UINT64 taken = pool_bytes(heaps, 0) + pool_bytes(heaps, 2);
        bytes += heaps->small_share > taken ? heaps->small_share - taken : 0;
    }
    return bytes <= room;
}

// The most a texture takes at the default alignment for the small alignment to be asked for it.
// The host allows 4 KiB for a texture whose most detailed level is 64 KiB at most, and such a
// texture with all its levels takes under 128 KiB; the device says whether one asked is allowed.
static const UINT64 SMALL_MOST = 128 << 10;

// DirectX-Headers exposes the COM return buffer explicitly on Windows GNU.
static D3D12_RESOURCE_ALLOCATION_INFO ask_device(ID3D12Device* device, const D3D12_RESOURCE_DESC* desc) {
#if defined(_MSC_VER) || !defined(_WIN32)
    return device->GetResourceAllocationInfo(0, 1, desc);
#else
    D3D12_RESOURCE_ALLOCATION_INFO info;
    return *device->GetResourceAllocationInfo(&info, 0, 1, desc);
#endif
}

// What `desc` takes: kept by description with the cache (answers the device refused are not kept).
static D3D12_RESOURCE_ALLOCATION_INFO allocation_info(Heaps* heaps, ID3D12Device* device,
                                                      const D3D12_RESOURCE_DESC* desc) {
    if (!heaps->cache) return ask_device(device, desc);
    const InfoKey key = key_of(desc);
    {
        std::shared_lock<std::shared_mutex> read(heaps->infoLock);
        auto found = heaps->infos.find(key);
        if (found != heaps->infos.end()) return found->second;
    }
    const D3D12_RESOURCE_ALLOCATION_INFO info = ask_device(device, desc);
    if (info.SizeInBytes == UINT64_MAX) return info;
    try {
        std::unique_lock<std::shared_mutex> write(heaps->infoLock);
        if (heaps->infos.size() >= INFO_KEPT) heaps->infos.clear();
        heaps->infos.emplace(key, info);
    } catch (...) {
        // Not kept: asked again next time.
    }
    return info;
}

// The cache's answer for `desc` against the device's: for the layer's tests.
extern "C" int larp_d3d12ma_info_key_equal(const D3D12_RESOURCE_DESC* a, const D3D12_RESOURCE_DESC* b) {
    return key_of(a) == key_of(b) ? 1 : 0;
}

// What `desc` takes placed on 4 KiB, where that is allowed and is less than `whole` (what it takes
// at the default alignment): `desc` then names that alignment, as the placed texture's description
// must. Not for a target (the host allows those only the default) nor a texture of several samples.
// A host that cannot place on 4 KiB answers with the default alignment, with a size made larger so
// that it can align the texture itself (vkd3d-proton, where the driver wants more), or with no
// size: each leaves `desc` as it was.
static bool on_4k(Heaps* heaps, ID3D12Device* device, D3D12_RESOURCE_DESC* desc, D3D12_RESOURCE_ALLOCATION_INFO* whole) {
    if (whole->SizeInBytes > SMALL_MOST || desc->Alignment != 0 || desc->SampleDesc.Count != 1 ||
        desc->Layout != D3D12_TEXTURE_LAYOUT_UNKNOWN || desc->Dimension == D3D12_RESOURCE_DIMENSION_BUFFER ||
        (desc->Flags & (D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL)))
        return false;
    desc->Alignment = D3D12_SMALL_RESOURCE_PLACEMENT_ALIGNMENT;
    const D3D12_RESOURCE_ALLOCATION_INFO on = allocation_info(heaps, device, desc);
    if (on.SizeInBytes != UINT64_MAX && on.Alignment == D3D12_SMALL_RESOURCE_PLACEMENT_ALIGNMENT &&
        on.SizeInBytes < whole->SizeInBytes) {
        *whole = on;
        return true;
    }
    desc->Alignment = 0;
    return false;
}

// A texture of `desc` in `state` placed at `piece`, which it holds from then on; the piece is given
// back where it cannot be made. (LarpCity PR #5691.)
static HRESULT made_at(Heaps* heaps, ID3D12Device* device, Piece* piece, const D3D12_RESOURCE_DESC* desc,
                       D3D12_RESOURCE_STATES state, ID3D12Resource** texture) {
    (void)heaps;
    *texture = nullptr;
    HRESULT hr = device->CreatePlacedResource(piece->heap, piece->allocation->GetOffset(), desc, state, nullptr,
                                              IID_PPV_ARGS(texture));
    if (SUCCEEDED(hr)) hr = (*texture)->SetPrivateDataInterface(PIECE, piece);
    // The texture holds the piece now; where it does not, this gives the piece back.
    piece->Release();
    if (FAILED(hr) && *texture) {
        (*texture)->Release();
        *texture = nullptr;
    }
    return hr;
}

// A texture of `desc` in `state`, placed in a piece of `info`'s size and alignment (what the device
// answered for `desc`) of a heap, of the pool of the textures on 4 KiB with `on_small`; `how` as
// `larp_d3d12ma_texture`'s, without the 4.
static HRESULT place(Heaps* heaps, ID3D12Device* device, const D3D12_RESOURCE_DESC* desc,
                     const D3D12_RESOURCE_ALLOCATION_INFO* info, bool on_small, D3D12_RESOURCE_STATES state, BOOL grow,
                     UINT64 room, ID3D12Resource** texture, UINT32* how) {
    *texture = nullptr;
    *how = 0;
    const bool target = (desc->Flags & (D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL)) != 0;
    D3D12MA::Allocation* allocation = nullptr;
    HRESULT hr;
    const UINT64 compact_block = 32ULL << 20;
    const UINT64 committed_over = target || heaps->block <= compact_block ? heaps->block : XLARGE_MOST;
    int pool = -1;
    // TENSOR: whether it goes to the PC's memory where the card has no room for it.
    const bool bounded = !target && desc->SampleDesc.Count == 1 && room != UINT64_MAX;
    if (info->SizeInBytes > committed_over || desc->SampleDesc.Count > 1) {
        D3D12MA::ALLOCATION_DESC own = {};
        own.HeapType = D3D12_HEAP_TYPE_DEFAULT;
        own.ExtraHeapFlags = holds(target);
        own.Flags = D3D12MA::ALLOCATION_FLAG_COMMITTED;
        hr = E_FAIL;
        bool in_pc = false;
        if (bounded && heaps->pools[PC_OWN] && !fits(heaps, 4, info->SizeInBytes, room)) {
            D3D12MA::ALLOCATION_DESC there = {};
            there.CustomPool = heaps->pools[PC_OWN];
            hr = heaps->allocator->AllocateMemory(&there, info, &allocation);
            in_pc = SUCCEEDED(hr);
        }
        if (!in_pc) hr = heaps->allocator->AllocateMemory(&own, info, &allocation);
        ID3D12Device1* device1 = nullptr;
        if (SUCCEEDED(hr) && !in_pc && heaps->residency && SUCCEEDED(device->QueryInterface(IID_PPV_ARGS(&device1)))) {
            ID3D12Pageable* heap = allocation->GetHeap();
            const D3D12_RESIDENCY_PRIORITY priority = priority_of(heaps->large_last, target);
            if (heap) device1->SetResidencyPriority(1, &heap, &priority);
            device1->Release();
        }
        *how = in_pc ? 2 | 8 : 2;
    } else if (pool = pool_for(target, on_small, info->SizeInBytes); bounded && heaps->pools[pool + PC]) {
        // TENSOR: free space of the heaps on the card, a heap more there where that fits, else the
        // PC's memory; the card all the same where the PC has none to give.
        D3D12MA::ALLOCATION_DESC in = {};
        in.CustomPool = heaps->pools[pool];
        in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY | D3D12MA::ALLOCATION_FLAG_NEVER_ALLOCATE;
        hr = heaps->allocator->AllocateMemory(&in, info, &allocation);
        in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY;
        if (FAILED(hr) && fits(heaps, pool, heaps->sizes[pool], room)) hr = heaps->allocator->AllocateMemory(&in, info, &allocation);
        if (FAILED(hr)) {
            D3D12MA::ALLOCATION_DESC there = in;
            there.CustomPool = heaps->pools[pool + PC];
            hr = heaps->allocator->AllocateMemory(&there, info, &allocation);
            if (SUCCEEDED(hr)) {
                pool += PC;
                *how = 8;
            } else {
                hr = heaps->allocator->AllocateMemory(&in, info, &allocation);
                *how = 1;
            }
        }
    } else {
        D3D12MA::ALLOCATION_DESC in = {};
        in.CustomPool = heaps->pools[pool];
        in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY |
                   (grow ? D3D12MA::ALLOCATION_FLAG_NONE : D3D12MA::ALLOCATION_FLAG_NEVER_ALLOCATE);
        hr = heaps->allocator->AllocateMemory(&in, info, &allocation);
        if (FAILED(hr) && !grow) {
            in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY;
            hr = heaps->allocator->AllocateMemory(&in, info, &allocation);
            *how = 1;
        }
    }
    if (FAILED(hr)) return hr;
    Piece* piece = piece_for(heaps, allocation, pool);
    if (!piece) return E_OUTOFMEMORY;
    return made_at(heaps, device, piece, desc, state, texture);
}

// A texture of `asked` in `state`, placed in a piece of a heap; `bytes` is the piece's size. With
// `grow` its pool may make a heap for it; without, it is placed in the heaps there are, and only
// where none has room is a heap made all the same (`how` 1: the texture is needed). A texture
// larger than a heap gets a heap of its own (`how` 2). `how` has 4 added for a texture placed on
// 4 KiB, and `saved` is what that took less than the default alignment would have. A texture the
// device said it places on 4 KiB and then does not is placed at the default alignment.
//
// TENSOR: `room`: what the heaps on the card of textures that are no targets may grow by now
// (`UINT64_MAX`: as `grow` says). Past it such a texture is placed in the PC's memory: `how` has 8 added.
static HRESULT texture_placed(Heaps* heaps, ID3D12Device* device, const D3D12_RESOURCE_DESC* asked,
                              D3D12_RESOURCE_STATES state, BOOL grow, UINT64 room, ID3D12Resource** texture,
                              UINT64* bytes, UINT32* how, UINT64* saved) {
    D3D12_RESOURCE_DESC desc = *asked;
    const D3D12_RESOURCE_ALLOCATION_INFO whole = allocation_info(heaps, device, &desc);
    if (whole.SizeInBytes == UINT64_MAX) return E_INVALIDARG;
    D3D12_RESOURCE_ALLOCATION_INFO info = whole;
    if (on_4k(heaps, device, &desc, &info)) {
        *bytes = info.SizeInBytes;
        if (SUCCEEDED(place(heaps, device, &desc, &info, true, state, grow, room, texture, how))) {
            *how += 4;
            *saved = whole.SizeInBytes - info.SizeInBytes;
            return S_OK;
        }
        desc.Alignment = 0;
    }
    *bytes = whole.SizeInBytes;
    return place(heaps, device, &desc, &whole, false, state, grow, room, texture, how);
}

extern "C" HRESULT larp_d3d12ma_texture(Heaps* heaps, ID3D12Device* device, const D3D12_RESOURCE_DESC* asked,
                                           D3D12_RESOURCE_STATES state, BOOL grow, UINT64 room, ID3D12Resource** texture,
                                           UINT64* bytes, UINT32* how, UINT64* saved) {
    *texture = nullptr;
    *how = 0;
    *saved = 0;
    *bytes = 0;
    return guarded([&] { return texture_placed(heaps, device, asked, state, grow, room, texture, bytes, how, saved); });
}

// The bytes of the allocator's heaps of the card's own memory, and those of them in pieces taken (the
// allocator's own counts; no pass over its heaps).
extern "C" void larp_d3d12ma_bytes(Heaps* heaps, UINT64* all, UINT64* taken) {
    D3D12MA::Budget own = {};
    heaps->allocator->GetBudget(&own, nullptr);
    *all = own.Stats.BlockBytes;
    *taken = own.Stats.AllocationBytes;
}

// TENSOR: as `larp_d3d12ma_bytes`, for the heaps in the PC's memory.
extern "C" void larp_d3d12ma_pc_bytes(Heaps* heaps, UINT64* all, UINT64* taken) {
    D3D12MA::Budget shared = {};
    heaps->allocator->GetBudget(nullptr, &shared);
    *all = shared.Stats.BlockBytes;
    *taken = shared.Stats.AllocationBytes;
}

// TENSOR: the heaps that hold textures of the pools `pools` has the bits of, those that hold least
// first, at most `cap` of them into `list` (as numbers, as `larp_d3d12ma_where` gives them); `count` is
// how many.
extern "C" void larp_d3d12ma_heaps(Heaps* heaps, UINT32 pools, UINT64* list, UINT64 cap, UINT64* count) {
    *count = 0;
    guarded([&]() -> HRESULT {
        std::vector<std::pair<UINT64, ID3D12Heap*>> found;
        {
            std::lock_guard<std::mutex> g(heaps->lock);
            for (const auto& [heap, held] : heaps->taken) {
                if (!(pools >> held.pool & 1)) continue;
                growth();
                found.emplace_back(held.taken, heap);
            }
        }
        std::sort(found.begin(), found.end());
        for (const auto& [taken, heap] : found) {
            if (*count == cap) break;
            list[(*count)++] = reinterpret_cast<UINT64>(heap);
        }
        return S_OK;
    });
}

// TENSOR: the heaps on the card that hold textures of the pools for those that are no targets, at most
// `cap` of them into `list`; `count` is how many.
struct HeldHeap {
    UINT64 heap;
    UINT64 taken;
    UINT64 size;
    INT32 pool;
    // The priority it has, and its pool's.
    INT32 priority;
    INT32 own;
    // Whether it is closed (`larp_d3d12ma_close`).
    INT32 closed;
};
extern "C" void larp_d3d12ma_held(Heaps* heaps, HeldHeap* list, UINT64 cap, UINT64* count) {
    *count = 0;
    guarded([&]() -> HRESULT {
        std::lock_guard<std::mutex> g(heaps->lock);
        for (const auto& [heap, held] : heaps->taken) {
            if (held.pool == 1 || held.pool >= PC) continue;
            if (*count == cap) break;
            list[(*count)++] = { reinterpret_cast<UINT64>(heap), held.taken, heaps->sizes[held.pool], held.pool, held.priority,
                                 static_cast<INT32>(priority_of(heaps->large_last, held.pool)), held.closed };
        }
        return S_OK;
    });
}

// TENSOR: as `larp_d3d12ma_held`, those with a priority under `under` now, each with a reference that is the
// caller's to give back (`crate::room`).
extern "C" void larp_d3d12ma_holding(Heaps* heaps, UINT32 under, HeldHeap* list, UINT64 cap, UINT64* count) {
    *count = 0;
    guarded([&]() -> HRESULT {
        std::lock_guard<std::mutex> g(heaps->lock);
        for (const auto& [heap, held] : heaps->taken) {
            if (held.pool == 1 || held.pool >= PC || static_cast<UINT32>(held.priority) >= under) continue;
            if (*count == cap) break;
            heap->AddRef();
            list[(*count)++] = { reinterpret_cast<UINT64>(heap), held.taken, heaps->sizes[held.pool], held.pool, held.priority,
                                 static_cast<INT32>(priority_of(heaps->large_last, held.pool)), held.closed };
        }
        return S_OK;
    });
}

// TENSOR: of the heaps on the card that hold textures that are no targets those in `list` (as numbers) are closed, all
// others open: the ones that lie in the PC's memory (`crate::pictures`). A texture is placed in a closed one only where no
// other has room and none may be made, and nothing is moved into one to empty another, nor out of one for that: on the card
// it takes no room.
extern "C" void larp_d3d12ma_close(Heaps* heaps, const UINT64* list, UINT64 count) {
    guarded([&]() -> HRESULT {
        std::vector<ID3D12Heap*> closed;
        for (UINT64 i = 0; i < count; ++i) {
            growth();
            closed.push_back(reinterpret_cast<ID3D12Heap*>(list[i]));
        }
        for (int i = 0; i < PC; ++i)
            if (i != 1) D3D12MA::LarpCloseHeaps(heaps->pools[i], closed.data(), closed.size());
        std::lock_guard<std::mutex> g(heaps->lock);
        for (auto& [heap, held] : heaps->taken)
            held.closed = std::find(closed.begin(), closed.end(), heap) != closed.end();
        return S_OK;
    });
}

// TENSOR: gives heap `heap` (as a number) the residency priority `priority`. S_FALSE where it holds no
// texture any more.
extern "C" HRESULT larp_d3d12ma_priority(Heaps* heaps, ID3D12Device* device, UINT64 heap, INT32 priority) {
    return guarded([&]() -> HRESULT {
        ID3D12Device1* device1 = nullptr;
        HRESULT hr = device->QueryInterface(__uuidof(ID3D12Device1), reinterpret_cast<void**>(&device1));
        if (FAILED(hr)) return hr;
        ID3D12Heap* held = nullptr;
        INT32 of_pool = 0;
        {
            std::lock_guard<std::mutex> g(heaps->lock);
            auto it = heaps->taken.find(reinterpret_cast<ID3D12Heap*>(heap));
            if (it != heaps->taken.end()) {
                held = it->first;
                held->AddRef();
                of_pool = priority_of(heaps->large_last, it->second.pool % PC);
                it->second.priority = priority;
                held->SetPrivateData(PRIORITY, sizeof(priority), &priority);
            }
        }
        // (Told to the system without the lock, which every texture placed takes.)
        if (held) {
            ID3D12Pageable* page = held;
            const D3D12_RESIDENCY_PRIORITY given = static_cast<D3D12_RESIDENCY_PRIORITY>(priority);
            hr = device1->SetResidencyPriority(1, &page, &given);
            {
                // (Its last texture may have gone since: nobody lowers it any more, and the allocator may keep it.)
                std::lock_guard<std::mutex> g(heaps->lock);
                auto now = heaps->taken.find(held);
                if (priority != of_pool && (now == heaps->taken.end() || now->second.priority == of_pool)) lowered(held, of_pool);
            }
            held->Release();
        } else {
            hr = S_FALSE;
        }
        device1->Release();
        return hr;
    });
}

// TENSOR: the heaps of `OWN` (as numbers), at most `cap` of them into `list`, each with a reference that is the caller's to
// give back; `count` is how many.
extern "C" void larp_d3d12ma_own_heaps(Heaps* heaps, UINT64* list, UINT64 cap, UINT64* count) {
    *count = 0;
    guarded([&]() -> HRESULT {
        std::lock_guard<std::mutex> g(heaps->lock);
        for (const auto& [heap, size] : heaps->own) {
            if (*count == cap) break;
            heap->AddRef();
            list[(*count)++] = reinterpret_cast<UINT64>(heap);
        }
        return S_OK;
    });
}

// TENSOR: the heap of `texture` if it is one of `OWN`, with a reference that is the caller's to give back; null for others.
extern "C" ID3D12Heap* larp_d3d12ma_own_heap(ID3D12Resource* texture) {
    Piece* piece = piece_of(texture);
    if (!piece) return nullptr;
    ID3D12Heap* const heap = piece->pool == OWN ? piece->heap : nullptr;
    if (heap) heap->AddRef();
    piece->Release();
    return heap;
}

// Where `texture`'s piece lies: its heap (as a number; 0 for a texture with a heap of its own or not
// placed here), the bytes taken in that heap, and the heap's size. (LarpCity PR #5691.)
// (TENSOR: 1 for one that was given a heap of its own to stay on the card, `OWN`.)
extern "C" void larp_d3d12ma_where(Heaps* heaps, ID3D12Resource* texture, UINT64* heap, UINT64* taken, UINT64* size) {
    *heap = 0;
    *taken = 0;
    *size = 0;
    Piece* piece = piece_of(texture);
    if (!piece) return;
    // A lock that cannot be taken answers as for a texture not placed here.
    guarded([&]() -> HRESULT {
        if (piece->pool >= 0) {
            std::lock_guard<std::mutex> g(heaps->lock);
            auto it = heaps->taken.find(piece->heap);
            *heap = reinterpret_cast<UINT64>(piece->heap);
            *taken = it == heaps->taken.end() ? 0 : it->second.taken;
            *size = heaps->sizes[piece->pool];
        } else if (piece->pool == OWN) {
            *heap = 1;
            *taken = *size = piece->size;
        }
        return S_OK;
    });
    piece->Release();
}

// The heaps of the pools for textures that are no targets that hold no more than
// `most` thousandths of their size, those that hold least first, at most `cap` of them into
// `sparse` (as numbers, as `larp_d3d12ma_where` gives them); `count` is how many. `free` is the free
// bytes of the other heaps of those pools: what moving the textures out of the sparse ones can take.
// Where the list could not be grown (memory there was not), no heap is found and nothing is free:
// nothing is moved this time, and the next look tries again. (LarpCity PR #5691.)
extern "C" void larp_d3d12ma_sparse(Heaps* heaps, UINT64 most, UINT64* sparse, UINT64 cap, UINT64* count, UINT64* free) {
    *count = 0;
    *free = 0;
    guarded([&]() -> HRESULT {
        std::vector<std::pair<UINT64, ID3D12Heap*>> found;
        UINT64 elsewhere = 0;
        {
            std::lock_guard<std::mutex> g(heaps->lock);
            for (const auto& [heap, held] : heaps->taken) {
                // A target's heap is in the map too; its pieces are never moved.
                // (TENSOR: nor is anything gained on the card in the heaps of the PC's memory, nor in the closed ones.)
                if (held.pool == 1 || held.pool >= PC || held.closed) continue;
                const UINT64 taken = held.taken;
                const UINT64 size = heaps->sizes[held.pool];
                if (taken * 1000 <= size * most) {
                    growth();
                    found.emplace_back(taken, heap);
                } else {
                    elsewhere += size - (std::min)(taken, size);
                }
            }
        }
        std::sort(found.begin(), found.end());
        // Written only once the list is whole: a failure above leaves the empty answer.
        for (const auto& [taken, heap] : found) {
            if (*count == cap) break;
            sparse[(*count)++] = reinterpret_cast<UINT64>(heap);
        }
        *free = elsewhere;
        return S_OK;
    });
}

// TENSOR: the heaps to empty where the card is short: of each pool for textures that are no targets those
// that hold least, as many as the free space of the pool's other heaps takes with a fifth of it to spare,
// at most `cap` of them into `list`, those that hold least first; `count` is how many. (The heaps under
// half full alone, `larp_d3d12ma_sparse`, are soon gone and leave a fifth of the pools free: 196 of
// 992 MB on a card that was 220 MB short.)
extern "C" void larp_d3d12ma_emptied(Heaps* heaps, UINT64* list, UINT64 cap, UINT64* count) {
    *count = 0;
    guarded([&]() -> HRESULT {
        struct Of {
            UINT64 taken;
            UINT64 size;
            ID3D12Heap* heap;
        };
        std::vector<Of> held[PC], found;
        {
            std::lock_guard<std::mutex> g(heaps->lock);
            for (const auto& [heap, h] : heaps->taken) {
                if (h.pool == 1 || h.pool >= PC || h.closed) continue;
                growth();
                held[h.pool].push_back({ h.taken, heaps->sizes[h.pool], heap });
            }
        }
        for (std::vector<Of>& pool : held) {
            std::sort(pool.begin(), pool.end(), [](const Of& a, const Of& b) { return a.taken < b.taken; });
            UINT64 free = 0, moved = 0;
            for (const Of& h : pool) free += h.size - (std::min)(h.taken, h.size);
            for (const Of& h : pool) {
                free -= h.size - (std::min)(h.taken, h.size);
                moved += h.taken;
                if (moved * 5 > free * 4) break;
                growth();
                found.push_back(h);
            }
        }
        std::sort(found.begin(), found.end(), [](const Of& a, const Of& b) { return a.taken * b.size < b.taken * a.size; });
        for (const Of& h : found) {
            if (*count == cap) break;
            list[(*count)++] = reinterpret_cast<UINT64>(h.heap);
        }
        return S_OK;
    });
}

// A texture like `old` (its description and pool) in `state`, placed in the free space of a heap
// there is that holds more than `old`'s heap holds: no heap is made for it. `old` is left as it is;
// the caller copies it into the new texture and lets it go. Fails (E_FAIL) where there is no such
// place, or `old` was not placed in a pool's heap. (LarpCity PR #5691.)
//
// TENSOR: so with `to` 0. With 1 the new one is placed in the PC's memory (in a heap made for it where
// none has room), with 2 on the card, where the textures may take `room` more. With 3 it gets a heap of its own on the
// card (`OWN`; not one on 4 KiB, nor one larger than the pools' heaps; one that has such a heap gets another), and with 4 one
// that has such a heap goes back among those of its size (with 1 it goes to the PC's memory like any). One of a closed heap
// (`larp_d3d12ma_close`) goes to any other, and with 0 and 2 none goes into one.
static HRESULT relocate(Heaps* heaps, ID3D12Device* device, ID3D12Resource* old, D3D12_RESOURCE_STATES state, INT32 to,
                       UINT64 room, ID3D12Resource** texture, UINT64* bytes) {
    Piece* from = piece_of(old);
    if (!from) return E_FAIL;
    const int pool = from->pool;
    ID3D12Heap* const old_heap = from->heap;
    const bool leaves_closed = D3D12MA::LarpInClosedHeap(from->allocation);
    from->Release();
    if (pool == OWN ? to != 1 && to != 3 && to != 4 : pool < 0 || pool == 1 || to == 4) return E_FAIL;
    if (to == 3 && (pool % PC == 2 || pool == PC_OWN)) return E_FAIL;
#if defined(_MSC_VER) || !defined(_WIN32)
    const D3D12_RESOURCE_DESC desc = old->GetDesc();
#else
    D3D12_RESOURCE_DESC desc;
    old->GetDesc(&desc);
#endif
    const D3D12_RESOURCE_ALLOCATION_INFO info = allocation_info(heaps, device, &desc);
    if (info.SizeInBytes == UINT64_MAX || info.SizeInBytes == 0) return E_FAIL;
    if (to == 3) {
        D3D12MA::ALLOCATION_DESC own = {};
        own.HeapType = D3D12_HEAP_TYPE_DEFAULT;
        own.ExtraHeapFlags = holds(0) | D3D12MA_RECOMMENDED_HEAP_FLAGS;
        own.Flags = D3D12MA::ALLOCATION_FLAG_COMMITTED;
        D3D12MA::Allocation* alone = nullptr;
        const HRESULT hr = heaps->allocator->AllocateMemory(&own, &info, &alone);
        if (FAILED(hr)) return hr;
        const UINT64 size = alone->GetSize();
        Piece* piece = piece_for(heaps, alone, OWN);
        if (!piece) return E_OUTOFMEMORY;
        *bytes = size;
        return made_at(heaps, device, piece, &desc, state, texture);
    }
    // (The pool on the card for one of its size.)
    const int of_size = pool == OWN ? pool_for(false, false, info.SizeInBytes) : pool % PC;
    const int into = to == 0 ? pool : to == 1 ? of_size + PC : of_size;
    if ((to != 0 && into == pool) || !heaps->pools[into]) return E_FAIL;
    D3D12MA::ALLOCATION_DESC in = {};
    in.CustomPool = heaps->pools[into];
    in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY | D3D12MA::ALLOCATION_FLAG_NEVER_ALLOCATE;
    D3D12MA::Allocation* allocation = nullptr;
    // TENSOR: places in the heap it leaves, or in one that holds less, kept taken while another is looked
    // for: the allocator goes by the free space of its heaps and may offer those first.
    struct Refused {
        D3D12MA::Allocation* all[8] = {};
        int n = 0;
        ~Refused() {
            while (n) all[--n]->Release();
        }
    } refused;
    for (;;) {
        HRESULT hr = heaps->allocator->AllocateMemory(&in, &info, &allocation);
        if (FAILED(hr) && (to == 1 || to == 4 || (to == 2 && fits(heaps, into, heaps->sizes[into], room)))) {
            in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY;
            hr = heaps->allocator->AllocateMemory(&in, &info, &allocation);
        }
        if (FAILED(hr)) return hr;
        const bool closed = D3D12MA::LarpInClosedHeap(allocation);
        if (to != 0 && !(to == 2 && closed)) break;
        if (closed) {
            // (The closed ones come last: there is room in no other. On the card one more may be made.)
            allocation->Release();
            allocation = nullptr;
            if (to == 0 || !(in.Flags & D3D12MA::ALLOCATION_FLAG_NEVER_ALLOCATE) || !fits(heaps, into, heaps->sizes[into], room)) return E_FAIL;
            in.Flags = D3D12MA::ALLOCATION_FLAG_STRATEGY_MIN_MEMORY;
            continue;
        }
        // Only into a heap that holds more than the one it leaves, or the move frees nothing.
        bool denser = leaves_closed && !closed;
        try {
            if (to == 0 && !leaves_closed && !closed && allocation->GetHeap() != old_heap) {
                std::lock_guard<std::mutex> g(heaps->lock);
                auto at = heaps->taken.find(allocation->GetHeap());
                auto was = heaps->taken.find(old_heap);
                const UINT64 there = at == heaps->taken.end() ? 0 : at->second.taken;
                const UINT64 here = was == heaps->taken.end() ? 0 : was->second.taken;
                denser = there >= here;
            }
        } catch (...) {
            // Nothing holds the allocation yet.
            allocation->Release();
            throw;
        }
        if (denser) break;
        refused.all[refused.n++] = allocation;
        allocation = nullptr;
        if (refused.n == 8) return E_FAIL;
    }
    *bytes = allocation->GetSize();
    Piece* piece = piece_for(heaps, allocation, into);
    if (!piece) {
        *bytes = 0;
        return E_OUTOFMEMORY;
    }
    return made_at(heaps, device, piece, &desc, state, texture);
}

extern "C" HRESULT larp_d3d12ma_relocate(Heaps* heaps, ID3D12Device* device, ID3D12Resource* old,
                                         D3D12_RESOURCE_STATES state, INT32 to, UINT64 room, ID3D12Resource** texture,
                                         UINT64* bytes) {
    *texture = nullptr;
    *bytes = 0;
    HRESULT hr = guarded([&] { return relocate(heaps, device, old, state, to, room, texture, bytes); });
    if (FAILED(hr)) *bytes = 0;
    return hr;
}

// TENSOR: the textures with a heap of their own to stay on the card: how many, and their bytes.
extern "C" void larp_d3d12ma_own(Heaps* heaps, UINT64* count, UINT64* bytes) {
    *count = heaps->own_count.load();
    *bytes = heaps->own_bytes.load();
}

// The pools' heaps on the card: their count and bytes (a pass over them, for a line said now and then).
// What `larp_d3d12ma_bytes` counts beyond these bytes is in heaps of one texture.
extern "C" void larp_d3d12ma_blocks(Heaps* heaps, UINT64* count, UINT64* bytes) {
    *count = 0;
    *bytes = 0;
    for (int i = 0; i < PC; ++i) {
        D3D12MA::Statistics s = {};
        heaps->pools[i]->GetStatistics(&s);
        *count += s.BlockCount;
        *bytes += s.BlockBytes;
    }
}
