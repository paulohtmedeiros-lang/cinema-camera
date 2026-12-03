#include <metal_stdlib>
using namespace metal;

// Monitor: imagem da câmera + look (LUT 3D) + zebra + focus peaking.
// Zebra e peaking medem o sinal ORIGINAL (antes do look), que é o que vai para o arquivo.

struct MonitorUniforms {
    float4 peakColor;
    float2 scale;
    float2 texel;
    float lutMix;
    float peakThreshold;
    float zebraThreshold;
    float time;
    uint flags;      // 1 = peaking, 2 = zebra, 4 = espelhar
    float lutSize;
    float2 pad;
};

struct VOut {
    float4 position [[position]];
    float2 uv;
};

vertex VOut monitorVertex(uint vid [[vertex_id]], constant MonitorUniforms &u [[buffer(0)]]) {
    const float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    float2 q = corners[vid];
    VOut o;
    o.position = float4(q * u.scale, 0, 1);
    float2 uv = float2(q.x * 0.5 + 0.5, 1.0 - (q.y * 0.5 + 0.5));
    if (u.flags & 4u) { uv.x = 1.0 - uv.x; }
    o.uv = uv;
    return o;
}

constant float3 kLuma = float3(0.2126, 0.7152, 0.0722);

static float lumaAt(texture2d<float> t, sampler s, float2 p) {
    return dot(t.sample(s, p).rgb, kLuma);
}

fragment float4 monitorFragment(VOut in [[stage_in]],
                                texture2d<float> tex [[texture(0)]],
                                texture3d<float> lut [[texture(1)]],
                                constant MonitorUniforms &u [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 c = tex.sample(s, in.uv).rgb;
    float3 col = c;

    if (u.lutMix > 0.0) {
        float n = u.lutSize;
        float3 lc = clamp(c, 0.0, 1.0) * ((n - 1.0) / n) + 0.5 / n;
        col = mix(c, lut.sample(s, lc).rgb, u.lutMix);
    }

    if (u.flags & 8u) {
        // falsa cor: cada faixa de exposição ganha uma cor; o resto fica em cinza
        float y = dot(c, kLuma);
        float3 fc = float3(y * 0.85);
        if (y < 0.025) fc = float3(0.45, 0.1, 0.6);
        else if (y < 0.10) fc = float3(0.1, 0.35, 0.95);
        else if (y >= 0.38 && y < 0.46) fc = float3(0.25, 0.8, 0.3);
        else if (y >= 0.58 && y < 0.68) fc = float3(0.95, 0.55, 0.65);
        else if (y >= 0.97) fc = float3(0.95, 0.15, 0.1);
        else if (y >= 0.90) fc = float3(0.98, 0.85, 0.15);
        col = fc;
    }

    if (u.flags & 2u) {
        float y = dot(c, kLuma);
        if (y >= u.zebraThreshold) {
            float st = step(0.5, fract((in.position.x + in.position.y) / 18.0 - u.time * 0.6));
            col = mix(col, float3(st), 0.75);
        }
    }

    if (u.flags & 1u) {
        float2 t = u.texel;
        float tl = lumaAt(tex, s, in.uv + float2(-t.x, -t.y));
        float tc = lumaAt(tex, s, in.uv + float2(0.0, -t.y));
        float tr = lumaAt(tex, s, in.uv + float2(t.x, -t.y));
        float ml = lumaAt(tex, s, in.uv + float2(-t.x, 0.0));
        float mr = lumaAt(tex, s, in.uv + float2(t.x, 0.0));
        float bl = lumaAt(tex, s, in.uv + float2(-t.x, t.y));
        float bc = lumaAt(tex, s, in.uv + float2(0.0, t.y));
        float br = lumaAt(tex, s, in.uv + float2(t.x, t.y));
        float gx = (tr + 2.0 * mr + br) - (tl + 2.0 * ml + bl);
        float gy = (bl + 2.0 * bc + br) - (tl + 2.0 * tc + tr);
        float m = length(float2(gx, gy));
        float e = smoothstep(u.peakThreshold, u.peakThreshold * 1.5, m);
        col = mix(col, u.peakColor.rgb, e);
    }
    return float4(col, 1.0);
}
