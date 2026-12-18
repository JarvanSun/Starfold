//
//  StreamShaders.metal
//  StreamKit
//
//  Created by Jiawen Sun on 2026/09/28.
//

#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex VertexOut streamVertex(uint vid [[vertex_id]]) {
    float2 positions[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    VertexOut out;
    out.position = float4(positions[vid], 0, 1);
    out.uv = float2((positions[vid].x + 1) * 0.5, 1 - (positions[vid].y + 1) * 0.5);
    return out;
}

struct ColorConversion {
    float3x3 matrix;
    float3 offset;
};

fragment float4 streamYUVFragment(VertexOut in [[stage_in]],
                                  texture2d<float> luma [[texture(0)]],
                                  texture2d<float> chroma [[texture(1)]],
                                  constant ColorConversion &conversion [[buffer(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float y = luma.sample(linearSampler, in.uv).r;
    float2 cbcr = chroma.sample(linearSampler, in.uv).rg;
    float3 rgb = conversion.matrix * (float3(y, cbcr) - conversion.offset);
    return float4(saturate(rgb), 1);
}

// Metal adaptations and credits: THIRD_PARTY_NOTICES.md.
// GPUImage LowPassFilter feedback with a per-pixel motion rejection gate.
fragment float4 streamTemporalFragment(VertexOut in [[stage_in]],
                                      texture2d<float> current [[texture(0)]],
                                      texture2d<float> history [[texture(1)]]) {
    constexpr sampler s(filter::nearest, address::clamp_to_edge);
    float y = current.sample(s,in.uv).r;
    float old = history.sample(s,in.uv).r;
    float weight = 0.42 * (1.0 - smoothstep(2.0, 9.0, abs(y-old)*255.0));
    return float4(mix(y,old,weight),0,0,1);
}

// libvpx vp8_simple_filter: symmetric float correction on decoded 4px boundaries.
// Extra side-slope test protects thin strokes. No bitstream quantizer is available.
inline float blockDelta(float outer, float center, float across, float farSide) {
    float jump = across-center;
    float cost = 2.0*abs(jump) + 0.5*abs(outer-farSide);
    float slope = max(abs(outer-center),abs(farSide-across));
    float mask = (1.0-smoothstep(22.0,36.0,cost*255.0))
               * (1.0-smoothstep(2.0,6.0,slope*255.0));
    float d = (outer-farSide+3.0*jump)*0.125;
    return mask * clamp(d,min(0.0,jump*0.35),max(0.0,jump*0.35));
}

fragment float4 streamTVFragment(VertexOut in [[stage_in]],
                                 texture2d<float> luma [[texture(0)]],
                                 texture2d<float> chroma [[texture(1)]],
                                 constant ColorConversion &conversion [[buffer(0)]],
                                 constant float4 &controls [[buffer(1)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 stepUV = 1.0 / float2(luma.get_width(), luma.get_height());
    float2 dx = float2(stepUV.x, 0), dy = float2(0, stepUV.y);
    float2 p = in.uv;
    float y = luma.sample(s,p).r;
    float2 uv = chroma.sample(s,p).rg;
    float4 n = float4(luma.sample(s,p-dx).r, luma.sample(s,p+dx).r,
                      luma.sample(s,p-dy).r, luma.sample(s,p+dy).r);
    float low = min(min(n.x,n.y), min(n.z,n.w));
    float high = max(max(n.x,n.y), max(n.z,n.w));
    float contrast = max(y,high) - min(y,low);
    float edge = smoothstep(0.025,0.105,contrast);
    float detail = y - dot(n,float4(0.25));
    uint2 pixel = uint2(p * float2(luma.get_width(),luma.get_height()));
    if (controls.x > 0) {
        uint2 phase = pixel & uint2(3u);
        float correction = 0.0;
        if (phase.x == 0u && pixel.x > 0u)
            correction += blockDelta(n.y,y,n.x,luma.sample(s,p-dx*2).r);
        if (phase.x == 3u && pixel.x+1u < luma.get_width())
            correction += blockDelta(n.x,y,n.y,luma.sample(s,p+dx*2).r);
        if (phase.y == 0u && pixel.y > 0u)
            correction += blockDelta(n.w,y,n.z,luma.sample(s,p-dy*2).r);
        if (phase.y == 3u && pixel.y+1u < luma.get_height())
            correction += blockDelta(n.z,y,n.w,luma.sample(s,p+dy*2).r);
        y += correction * (1.0-edge);
        float2 delta = 0.25 * (chroma.sample(s,p-dx*2).rg + chroma.sample(s,p+dx*2).rg
                            + chroma.sample(s,p-dy*2).rg + chroma.sample(s,p+dy*2).rg) - uv;
        float chromaEdge = smoothstep(0.007,0.028,max(abs(delta.x),abs(delta.y)));
        uv += delta * (0.68 * (1.0-edge) * (1.0-chromaEdge));
    }
    // Haas / JPulowski Deband.fx: quarter-turn taps with an RMS flatness test.
    // Source-locked hash avoids changing the noise pattern on stationary frames.
    if (controls.w > 0 && edge < 1.0) {
        uint h = pixel.x * 1597334677u + pixel.y * 3812015801u;
        h = (h ^ (h >> 16u)) * 2246822519u;
        h ^= h >> 13u;
        float2 v = float2(float(2u+(h & 3u)),float(int((h>>3u)&7u)-3));
        float2 a = v*stepUV, b = float2(-v.y,v.x)*stepUV;
        float4 taps = float4(luma.sample(s,p+a).r,luma.sample(s,p-a).r,
                             luma.sample(s,p+b).r,luma.sample(s,p-b).r);
        float4 diff = (taps-y)*255.0;
        float power = dot(diff,diff)*0.25;
        float flatness = (1.0-edge)*(1.0-smoothstep(2.25,16.0,power));
        float noise = float(h >> 16u)/65535.0-0.5;
        y += flatness*(0.75*dot(diff,float4(0.25))+noise)/255.0;
    }
    // Bounded unsharp reconstruction for bilinear upsampling and optional detail.
    float gain = edge * (controls.y + 0.36 * controls.z);
    y = clamp(y + clamp(detail*gain,-0.028,0.028),min(y,low),max(y,high));
    float3 rgb = conversion.matrix * (float3(y,uv) - conversion.offset);
    return float4(saturate(rgb),1);
}

fragment float4 streamRGBFragment(VertexOut in [[stage_in]],
                                  texture2d<float> source [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    return float4(source.sample(linearSampler, in.uv).rgb, 1);
}

fragment float4 streamToneMapPQFragment(VertexOut in [[stage_in]],
                                        texture2d<float> source [[texture(0)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float3 linear = pow(saturate(source.sample(linearSampler, in.uv).rgb), 2.4);
    float luminance = dot(linear, float3(0.2126, 0.7152, 0.0722));
    float highlight = smoothstep(0.6, 1.0, luminance);
    float3 nits = linear * 203.0 * (1.0 + (600.0 / 203.0 - 1.0) * highlight * highlight);
    const float3x3 toBT2020 = float3x3(float3(0.6274, 0.0691, 0.0164),
                                       float3(0.3293, 0.9195, 0.0880),
                                       float3(0.0433, 0.0114, 0.8956));
    float3 normalized = max(toBT2020 * nits / 10000.0, 0.0);
    const float m1 = 0.1593017578125, m2 = 78.84375, c1 = 0.8359375, c2 = 18.8515625, c3 = 18.6875;
    float3 p = pow(normalized, m1);
    return float4(pow((c1 + c2 * p) / (1.0 + c3 * p), m2), 1);
}

kernel void streamSharpen(texture2d<float, access::read> source [[texture(0)]],
                          texture2d<float, access::write> destination [[texture(1)]],
                          constant float &strength [[buffer(0)]],
                          uint2 gid [[thread_position_in_grid]]) {
    uint width = source.get_width();
    uint height = source.get_height();
    if (gid.x >= width || gid.y >= height) {
        return;
    }
    uint2 maxCoord = uint2(width - 1, height - 1);
    float3 center = source.read(gid).rgb;
    float3 north = source.read(uint2(gid.x, gid.y > 0 ? gid.y - 1 : 0)).rgb;
    float3 south = source.read(min(uint2(gid.x, gid.y + 1), maxCoord)).rgb;
    float3 west = source.read(uint2(gid.x > 0 ? gid.x - 1 : 0, gid.y)).rgb;
    float3 east = source.read(min(uint2(gid.x + 1, gid.y), maxCoord)).rgb;

    float3 minRGB = min(center, min(min(north, south), min(west, east)));
    float3 maxRGB = max(center, max(max(north, south), max(west, east)));
    float3 amplitude = saturate(min(minRGB, 1.0 - maxRGB) / max(maxRGB, 1e-4));
    amplitude = sqrt(amplitude);
    float3 weight = amplitude * -mix(0.125, 0.2, saturate(strength));
    float3 sharpened = (center + (north + south + west + east) * weight) / (1.0 + 4.0 * weight);
    destination.write(float4(saturate(sharpened), 1), gid);
}
