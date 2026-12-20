// D3D12 offscreen hardware probe. Picks a non-software adapter, queries feature
// level and shader model, draws a green triangle over a red clear into a 64x64
// render target, waits on a fence, reads the pixels back and checks them.
// Exit 0 only if every check passes. No WARP or software fallback.
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_6.h>
#include <d3dcompiler.h>
#include <cstdio>
#include <cstdint>

#define CHECK(expr, code) do { HRESULT hr_ = (expr); if (FAILED(hr_)) { \
    fprintf(stderr, "FAIL %s -> 0x%08lx\n", #expr, (unsigned long)hr_); return code; } } while (0)

template <class T> struct Ptr {
    T *p = nullptr;
    ~Ptr() { if (p) p->Release(); }
    T **operator&() { return &p; }
    T *operator->() const { return p; }
    operator T *() const { return p; }
};

static const char kHlsl[] =
    "float4 vs(uint id : SV_VertexID) : SV_Position {\n"
    "  float2 v[3] = { float2(-0.5,-0.5), float2(0.0,0.5), float2(0.5,-0.5) };\n"
    "  return float4(v[id], 0.0, 1.0);\n"
    "}\n"
    "float4 ps() : SV_Target { return float4(0.0, 1.0, 0.0, 1.0); }\n";

static const UINT W = 64, H = 64, PITCH = W * 4;  // 256, already row-pitch aligned

static int compile(const char *entry, const char *target, ID3DBlob **out) {
    Ptr<ID3DBlob> err;
    HRESULT hr = D3DCompile(kHlsl, sizeof(kHlsl) - 1, "probe.hlsl", nullptr, nullptr,
                            entry, target, 0, 0, out, &err);
    if (FAILED(hr)) {
        fprintf(stderr, "FAIL D3DCompile %s 0x%08lx %s\n", entry, (unsigned long)hr,
                err ? (const char *)err->GetBufferPointer() : "");
        return 1;
    }
    return 0;
}

int main() {
    Ptr<IDXGIFactory4> factory;
    CHECK(CreateDXGIFactory2(0, IID_PPV_ARGS(&factory)), 10);

    Ptr<ID3D12Device> device;
    DXGI_ADAPTER_DESC1 ad = {};
    for (UINT i = 0;; ++i) {
        Ptr<IDXGIAdapter1> a;
        HRESULT enumerated = factory->EnumAdapters1(i, &a);
        if (enumerated == DXGI_ERROR_NOT_FOUND) break;
        CHECK(enumerated, 10);
        DXGI_ADAPTER_DESC1 d;
        CHECK(a->GetDesc1(&d), 10);
        bool soft = (d.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) ||
                    (d.VendorId == 0x1414 && d.DeviceId == 0x8c);  // Microsoft Basic Render
        fprintf(stdout, "adapter %u: %ls vendor=0x%04x device=0x%04x vram=%lluMB%s\n", i,
                d.Description, d.VendorId, d.DeviceId,
                (unsigned long long)(d.DedicatedVideoMemory >> 20), soft ? " [software, skipped]" : "");
        if (soft || device) continue;
        if (SUCCEEDED(D3D12CreateDevice(a, D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&device)))) ad = d;
    }
    if (!device) { fprintf(stderr, "FAIL no hardware adapter created a D3D12 device\n"); return 11; }
    fprintf(stdout, "using: %ls\n", ad.Description);

    D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_0, D3D_FEATURE_LEVEL_11_1,
                                  D3D_FEATURE_LEVEL_12_0, D3D_FEATURE_LEVEL_12_1};
    D3D12_FEATURE_DATA_FEATURE_LEVELS fl = {4, levels, D3D_FEATURE_LEVEL_11_0};
    CHECK(device->CheckFeatureSupport(D3D12_FEATURE_FEATURE_LEVELS, &fl, sizeof(fl)), 12);
    fprintf(stdout, "max tested feature level: %u.%u\n", fl.MaxSupportedFeatureLevel >> 12,
            (fl.MaxSupportedFeatureLevel >> 8) & 0xf);

    // Ask for the highest model and step down; the runtime rejects models it doesn't know.
    D3D12_FEATURE_DATA_SHADER_MODEL sm = {};
    HRESULT smhr = E_FAIL;
    for (int m = 0x68; m >= 0x51 && FAILED(smhr); m = (m == 0x60) ? 0x51 : m - 1) {
        sm.HighestShaderModel = (D3D_SHADER_MODEL)m;
        smhr = device->CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL, &sm, sizeof(sm));
    }
    if (FAILED(smhr)) { fprintf(stderr, "FAIL shader model query 0x%08lx\n", (unsigned long)smhr); return 13; }
    fprintf(stdout, "highest shader model: %x.%x\n", sm.HighestShaderModel >> 4, sm.HighestShaderModel & 0xf);

    D3D12_COMMAND_QUEUE_DESC qd = {D3D12_COMMAND_LIST_TYPE_DIRECT, 0, D3D12_COMMAND_QUEUE_FLAG_NONE, 0};
    Ptr<ID3D12CommandQueue> queue;
    CHECK(device->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue)), 14);
    Ptr<ID3D12CommandAllocator> alloc;
    CHECK(device->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc)), 15);

    // Render target and readback buffer.
    D3D12_HEAP_PROPERTIES def = {D3D12_HEAP_TYPE_DEFAULT}, rb = {D3D12_HEAP_TYPE_READBACK};
    D3D12_RESOURCE_DESC td = {};
    td.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
    td.Width = W; td.Height = H; td.DepthOrArraySize = 1; td.MipLevels = 1;
    td.Format = DXGI_FORMAT_R8G8B8A8_UNORM; td.SampleDesc.Count = 1;
    td.Flags = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET;
    D3D12_CLEAR_VALUE cv = {DXGI_FORMAT_R8G8B8A8_UNORM, {{1.0f, 0.0f, 0.0f, 1.0f}}};
    Ptr<ID3D12Resource> rt;
    CHECK(device->CreateCommittedResource(&def, D3D12_HEAP_FLAG_NONE, &td,
          D3D12_RESOURCE_STATE_RENDER_TARGET, &cv, IID_PPV_ARGS(&rt)), 16);
    D3D12_RESOURCE_DESC bd = {};
    bd.Dimension = D3D12_RESOURCE_DIMENSION_BUFFER;
    bd.Width = PITCH * H; bd.Height = 1; bd.DepthOrArraySize = 1; bd.MipLevels = 1;
    bd.SampleDesc.Count = 1; bd.Layout = D3D12_TEXTURE_LAYOUT_ROW_MAJOR;
    Ptr<ID3D12Resource> readback;
    CHECK(device->CreateCommittedResource(&rb, D3D12_HEAP_FLAG_NONE, &bd,
          D3D12_RESOURCE_STATE_COPY_DEST, nullptr, IID_PPV_ARGS(&readback)), 17);

    D3D12_DESCRIPTOR_HEAP_DESC hd = {D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 1, D3D12_DESCRIPTOR_HEAP_FLAG_NONE, 0};
    Ptr<ID3D12DescriptorHeap> rtvHeap;
    CHECK(device->CreateDescriptorHeap(&hd, IID_PPV_ARGS(&rtvHeap)), 18);
    D3D12_CPU_DESCRIPTOR_HANDLE rtv = rtvHeap->GetCPUDescriptorHandleForHeapStart();
    device->CreateRenderTargetView(rt, nullptr, rtv);

    // Empty root signature and pipeline.
    D3D12_ROOT_SIGNATURE_DESC rsd = {};
    Ptr<ID3DBlob> rsBlob, rsErr;
    CHECK(D3D12SerializeRootSignature(&rsd, D3D_ROOT_SIGNATURE_VERSION_1, &rsBlob, &rsErr), 19);
    Ptr<ID3D12RootSignature> rootSig;
    CHECK(device->CreateRootSignature(0, rsBlob->GetBufferPointer(), rsBlob->GetBufferSize(),
          IID_PPV_ARGS(&rootSig)), 20);
    Ptr<ID3DBlob> vs, ps;
    if (compile("vs", "vs_5_0", &vs) || compile("ps", "ps_5_0", &ps)) return 21;

    D3D12_GRAPHICS_PIPELINE_STATE_DESC pd = {};
    pd.pRootSignature = rootSig;
    pd.VS = {vs->GetBufferPointer(), vs->GetBufferSize()};
    pd.PS = {ps->GetBufferPointer(), ps->GetBufferSize()};
    pd.BlendState.RenderTarget[0].RenderTargetWriteMask = D3D12_COLOR_WRITE_ENABLE_ALL;
    pd.SampleMask = UINT_MAX;
    pd.RasterizerState.FillMode = D3D12_FILL_MODE_SOLID;
    pd.RasterizerState.CullMode = D3D12_CULL_MODE_NONE;
    pd.RasterizerState.DepthClipEnable = TRUE;
    pd.PrimitiveTopologyType = D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE;
    pd.NumRenderTargets = 1;
    pd.RTVFormats[0] = DXGI_FORMAT_R8G8B8A8_UNORM;
    pd.SampleDesc.Count = 1;
    Ptr<ID3D12PipelineState> pso;
    CHECK(device->CreateGraphicsPipelineState(&pd, IID_PPV_ARGS(&pso)), 22);

    Ptr<ID3D12GraphicsCommandList> cl;
    CHECK(device->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc, pso, IID_PPV_ARGS(&cl)), 23);
    const float red[4] = {1, 0, 0, 1};
    D3D12_VIEWPORT vp = {0, 0, (float)W, (float)H, 0, 1};
    D3D12_RECT sc = {0, 0, (LONG)W, (LONG)H};
    cl->ClearRenderTargetView(rtv, red, 0, nullptr);
    cl->OMSetRenderTargets(1, &rtv, FALSE, nullptr);
    cl->SetGraphicsRootSignature(rootSig);
    cl->RSSetViewports(1, &vp);
    cl->RSSetScissorRects(1, &sc);
    cl->IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    cl->DrawInstanced(3, 1, 0, 0);

    D3D12_RESOURCE_BARRIER bar = {};
    bar.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
    bar.Transition.pResource = rt;
    bar.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
    bar.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
    bar.Transition.StateAfter = D3D12_RESOURCE_STATE_COPY_SOURCE;
    cl->ResourceBarrier(1, &bar);
    D3D12_TEXTURE_COPY_LOCATION src = {}, dst = {};
    src.pResource = rt; src.Type = D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX;
    dst.pResource = readback; dst.Type = D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT;
    dst.PlacedFootprint.Footprint = {DXGI_FORMAT_R8G8B8A8_UNORM, W, H, 1, PITCH};
    cl->CopyTextureRegion(&dst, 0, 0, 0, &src, nullptr);
    CHECK(cl->Close(), 24);

    ID3D12CommandList *lists[] = {cl};
    queue->ExecuteCommandLists(1, lists);
    Ptr<ID3D12Fence> fence;
    CHECK(device->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence)), 25);
    HANDLE ev = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    if (!ev) { fprintf(stderr, "FAIL creating event\n"); return 26; }
    CHECK(queue->Signal(fence, 1), 26);
    if (fence->GetCompletedValue() < 1) {
        CHECK(fence->SetEventOnCompletion(1, ev), 27);
        if (WaitForSingleObject(ev, 5000) != WAIT_OBJECT_0) { fprintf(stderr, "FAIL fence timeout\n"); return 28; }
    }
    CloseHandle(ev);
    CHECK(device->GetDeviceRemovedReason(), 29);

    void *mapped = nullptr;
    D3D12_RANGE range = {0, (SIZE_T)PITCH * H};
    CHECK(readback->Map(0, &range, &mapped), 30);
    const uint8_t *px = (const uint8_t *)mapped;
    auto at = [&](UINT x, UINT y) { const uint8_t *p = px + y * PITCH + x * 4;
        return (uint32_t)p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; };
    const uint32_t RED = 0xff0000ff, GREEN = 0xff00ff00;
    unsigned green = 0, redN = 0, other = 0, wrong = 0;
    for (UINT y = 0; y < H; ++y)
        for (UINT x = 0; x < W; ++x) {
            uint32_t c = at(x, y);
            // Pixel centers in screen space. Triangle vertices (16,48), (32,16), (48,48).
            const bool inside = y < 48 && 2 * abs(2 * int(x) + 1 - 64) < 2 * int(y) + 1 - 32;
            if (c != (inside ? GREEN : RED)) ++wrong;
            if (c == GREEN) ++green; else if (c == RED) ++redN; else ++other;
        }
    uint32_t center = at(W / 2, H / 2), corner = at(1, 1), apexAbove = at(W / 2, 4);
    D3D12_RANGE none = {0, 0};
    readback->Unmap(0, &none);

    // Triangle covers 1/8 of the target: 512 pixels.
    fprintf(stdout, "pixels: green=%u red=%u other=%u mismatched=%u center=%08x corner=%08x top=%08x\n",
            green, redN, other, wrong, center, corner, apexAbove);
    bool ok = center == GREEN && corner == RED && apexAbove == RED && other == 0 &&
              green == 512 && wrong == 0;
    fprintf(stdout, ok ? "PASS d3d12 hardware render\n" : "FAIL pixel validation\n");
    return ok ? 0 : 2;
}
