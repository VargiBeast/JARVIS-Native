import Foundation

/// The lit version of the space. Every surface is traced on the graphics chip, so light, shadows and reflections belong together.
/// The text is Metal. `scripts/preview-space.mjs` turns the same text into WebGL to look at it without a Mac.
public enum SpaceTracer {
    /// Rows before the first sphere, rows for each sphere and how many spheres fit.
    public static let head = 13, rows = 3, spheres = 12
    public static let glowLevels = 6

    public static let source = """
    #include <metal_stdlib>
    using namespace metal;
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    // Rows in S:
    // 0 time, sound level, work, error     1 width, height, unit in pixels, spheres
    // 2 center x, center y, distance, home  3-5 right, down, forward with the target in w
    // 6 three ring angles, brightness       7 ball size, offset x, offset y, floor height
    // 8 bounces, beam steps, detail, shadow quality
    // 9 floor, light, beams, nebula         10 glow, exposure, saturation, contrast
    // 11 lens, grain, focus blur, frame     12 surface relief, sun, pixels per point, smoothing
    // 13... for each sphere: place and radius, color and kind, lean and arc and activity and spin
    #define PI 3.14159265
    #define KEY float3(-0.470, -0.684, -0.558)
    #define RIM float3(0.654, -0.300, 0.694)

    static float hash1(uint x) { x ^= x >> 16u; x *= 0x7feb352du; x ^= x >> 15u; x *= 0x846ca68bu; x ^= x >> 16u; return float(x & 0x00ffffffu) / 16777215.0; }
    static uint cell(float3 i) { return uint(int(i.x) + 4096) * 73856093u ^ uint(int(i.y) + 4096) * 19349663u ^ uint(int(i.z) + 4096) * 83492791u; }
    static float noise(float3 p) {
        float3 i = floor(p), f = p - i;
        f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
        float a = mix(mix(hash1(cell(i)), hash1(cell(i + float3(1.0, 0.0, 0.0))), f.x), mix(hash1(cell(i + float3(0.0, 1.0, 0.0))), hash1(cell(i + float3(1.0, 1.0, 0.0))), f.x), f.y);
        i.z += 1.0;
        float b = mix(mix(hash1(cell(i)), hash1(cell(i + float3(1.0, 0.0, 0.0))), f.x), mix(hash1(cell(i + float3(0.0, 1.0, 0.0))), hash1(cell(i + float3(1.0, 1.0, 0.0))), f.x), f.y);
        return mix(a, b, f.z);
    }
    static float fbm(float3 p, float detail) {
        float sum = 0.0, size = 0.5, all = 0.0;
        for (int i = 0; i < 6; i++) {
            float share = clamp(detail - float(i), 0.0, 1.0);
            if (share <= 0.0) break;
            sum += noise(p) * size * share; all += size * share;
            p = float3(p.y * 0.8 + p.z * 0.6, p.z * 0.8 - p.y * 0.6, p.x) * 2.03 + 17.3; size *= 0.5;
        }
        return sum / max(all, 0.001);
    }
    // Distance to the nearest wall between crystals, and that crystal's number.
    static float2 crystal(float3 p) {
        float3 i = floor(p), f = p - i;
        float near = 9.0, next = 9.0, id = 0.0;
        for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            float3 g = float3(float(x), float(y), float(z));
            uint c = cell(i + g);
            float3 r = g + float3(hash1(c + 1u), hash1(c + 2u), hash1(c + 3u)) - f;
            float d = dot(r, r);
            if (d < near) { next = near; near = d; id = hash1(c + 4u); } else if (d < next) { next = d; }
        }
        return float2(sqrt(next) - sqrt(near), id);
    }
    static float3 spin(float3 p, float a, float tilt) {
        float c = cos(tilt), s = sin(tilt);
        p = float3(c * p.x + s * p.y, c * p.y - s * p.x, p.z);
        c = cos(a); s = sin(a);
        return float3(c * p.x + s * p.z, p.y, c * p.z - s * p.x);
    }

    // MARK: Things that can be hit

    struct Hit { float t; int kind; int which; float3 n; float a; float b; };

    static float ball(float3 ro, float3 rd, float3 c, float r) {
        float3 o = ro - c;
        float b = dot(o, rd), h = b * b - dot(o, o) + r * r;
        if (h < 0.0) return -1.0;
        return -b - sqrt(h);
    }
    static Hit nearest(constant float4 *S, float3 ro, float3 rd, int skip) {
        Hit h; h.t = 1e5; h.kind = 0; h.which = -1; h.n = float3(0.0); h.a = 0.0; h.b = 0.0;
        int count = int(S[1].w);
        float3 middle = float3(S[7].yz, 0.0);
        if (skip != 100) {
            float t = ball(ro, rd, middle, S[7].x);
            if (t > 0.001) { h.t = t; h.kind = 1; h.which = 100; h.n = (ro + rd * t - middle) / S[7].x; }
        }
        for (int i = 0; i < count; i++) {
            float4 place = S[13 + i * 3];
            if (skip != i) {
                float t = ball(ro, rd, place.xyz, place.w);
                if (t > 0.001 && t < h.t) { h.t = t; h.kind = 2; h.which = i; h.n = (ro + rd * t - place.xyz) / place.w; }
            }
            // Its ring
            float lean = S[15 + i * 3].x;
            float3 n = float3(0.0, -sin(lean), cos(lean));
            float down = dot(rd, n);
            if (abs(down) > 0.0005) {
                float t = dot(place.xyz - ro, n) / down;
                if (t > 0.002 && t < h.t) {
                    float3 q = ro + rd * t - place.xyz;
                    float r = length(q) / place.w;
                    if (r > 1.34 && r < 1.80) { h.t = t; h.kind = 4; h.which = i; h.n = down > 0.0 ? -n : n; h.a = r; h.b = atan2(dot(q, float3(0.0, cos(lean), sin(lean))), q.x); }
                }
            }
        }
        // The hoops around the core
        if (abs(rd.z) > 0.0005) {
            float t = -ro.z / rd.z;
            if (t > 0.002 && t < h.t) {
                float2 q = ro.xy + rd.xy * t;
                float r = length(q);
                if (r > 1.36 && r < 2.02) { h.t = t; h.kind = 3; h.which = 101; h.n = float3(0.0, 0.0, rd.z > 0.0 ? -1.0 : 1.0); h.a = r; h.b = atan2(q.y, q.x); }
            }
        }
        if (rd.y > 0.0005 && ro.y < S[7].w - 0.001 && S[9].x > 0.0) {
            float t = (S[7].w - ro.y) / rd.y;
            if (t > 0.001 && t < h.t) { h.t = t; h.kind = 5; h.which = 102; h.n = float3(0.0, -1.0, 0.0); }
        }
        return h;
    }

    // MARK: Light

    static float3 warm(constant float4 *S) { return mix(float3(1.0, 0.52, 0.17), float3(1.0, 0.16, 0.06), S[0].w) * (1.0 + 0.7 * S[0].y + 0.15 * S[0].z * sin(S[0].x * 3.0)); }
    static float softBall(float3 p, float3 l, float3 c, float r, float hard, float reach) {
        float3 o = p - c;
        float b = dot(o, l);
        if (b > 0.0 || -b > reach) return 1.0;
        float away = sqrt(max(0.0, dot(o, o) - b * b)) - r;
        return smoothstep(-0.35, 1.0, hard * away / max(-b, 0.05));
    }
    // How much of a light arrives. reach is the distance to it.
    static float shadow(constant float4 *S, float3 p, float3 l, float reach, float hard, int skip) {
        if (S[8].w < 0.5) return 1.0;
        float light = 1.0;
        int count = int(S[1].w);
        for (int i = 0; i < count; i++) {
            float4 place = S[13 + i * 3];
            if (i != skip) light *= softBall(p, l, place.xyz, place.w, hard, reach);
            if (S[8].w > 1.5) {
                float lean = S[15 + i * 3].x;
                float3 n = float3(0.0, -sin(lean), cos(lean));
                float down = dot(l, n);
                float t = dot(place.xyz - p, n) / (abs(down) < 0.001 ? 0.001 : down);
                if (t > 0.01 && t < reach) {
                    float r = length(p + l * t - place.xyz) / place.w, soft = 0.02 + 0.05 * t;
                    light *= 1.0 - 0.62 * smoothstep(1.38 - soft, 1.38 + soft, r) * (1.0 - smoothstep(1.74 - soft, 1.74 + soft, r));
                }
            }
        }
        if (reach > 50.0) {
            light *= softBall(p, l, float3(S[7].yz, 0.0), S[7].x, hard, reach);
            float t = -p.z / (abs(l.z) < 0.001 ? 0.001 : l.z);
            if (S[8].w > 1.5 && t > 0.01) {
                float r = length(p.xy + l.xy * t), soft = 0.03 + 0.03 * t, dark = 0.0;
                dark = max(dark, 1.0 - smoothstep(0.035, 0.035 + soft, abs(r - 1.415)));
                dark = max(dark, 1.0 - smoothstep(0.035, 0.035 + soft, abs(r - 1.585)));
                dark = max(dark, 1.0 - smoothstep(0.035, 0.035 + soft, abs(r - 1.75)));
                light *= 1.0 - 0.6 * dark;
            }
        }
        return light;
    }
    static float open(constant float4 *S, float3 p, float3 n, int skip) {
        float light = 1.0;
        int count = int(S[1].w);
        for (int i = 0; i <= count; i++) {
            if (i == skip) continue;
            float3 c = i == count ? float3(S[7].yz, 0.0) : S[13 + i * 3].xyz;
            float r = i == count ? S[7].x : S[13 + i * 3].w;
            float3 o = c - p; float d = length(o);
            light *= 1.0 - clamp(dot(n, o / d) * 0.5 + 0.5, 0.0, 1.0) * min(0.9, r * r / (d * d));
        }
        return light;
    }
    static float glint(float3 n, float3 v, float3 l, float rough) {
        float3 h = normalize(v + l);
        float a = rough * rough, a2 = a * a, nh = max(dot(n, h), 0.0), nl = max(dot(n, l), 0.0), nv = max(dot(n, v), 0.05);
        float d = nh * nh * (a2 - 1.0) + 1.0, k = a * 0.5 + 0.02;
        return a2 / (PI * d * d) * 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k)) * nl;
    }
    static float3 fresnel(float3 base, float rough, float cosine) {
        return base + (max(float3(1.0 - rough), base) - base) * pow(1.0 - clamp(cosine, 0.0, 1.0), 5.0);
    }
    // What a mirror sees where nothing else is: a dark studio with soft lamps.
    static float3 studio(constant float4 *S, float3 d, float rough) {
        float wide = 0.02 + rough * 0.5;
        float up = -d.y;
        float3 c = mix(float3(0.012, 0.016, 0.030), float3(0.045, 0.060, 0.10), smoothstep(-0.2, 1.0, up));
        float k = dot(d, KEY);
        float3 across = normalize(cross(KEY, float3(0.0, 1.0, 0.0))), along = cross(across, KEY);
        float lamp = max(abs(dot(d, across)), abs(dot(d, along)));
        c += float3(1.0, 0.93, 0.84) * 4.2 * smoothstep(0.17 + wide, 0.15 - wide * 0.3, lamp) * step(0.0, k) / (1.0 + rough * 7.0);
        float bar = smoothstep(0.10 + wide * 0.4, 0.05, abs(d.y + 0.33)) * smoothstep(0.35, 0.8, d.x * 0.7 + d.z * 0.7);
        c += float3(0.40, 0.62, 1.0) * 1.5 * bar / (1.0 + rough * 3.0);
        c += float3(1.0, 0.72, 0.45) * 0.5 * smoothstep(0.12 + wide * 0.3, 0.04, abs(d.x + 0.86)) / (1.0 + rough * 4.0);
        // A wide pane behind the viewer gives flat metal and glass something to show.
        float2 pane = abs(d.xy + float2(0.16, 0.30)) - float2(0.30, 0.13);
        c += float3(0.80, 0.86, 1.0) * 1.15 * smoothstep(0.05 + wide * 0.5, -0.02, max(pane.x, pane.y)) * step(d.z, 0.0) / (1.0 + rough * 2.0);
        return c * S[9].y;
    }
    static float3 sky(constant float4 *S, float3 d) {
        float3 c = float3(0.0030, 0.0040, 0.0075);
        if (S[9].w > 0.0) {
            float detail = min(5.0, S[8].z);
            float3 q = d * 2.1 + float3(3.1, 0.0, S[0].x * 0.004);
            float w = fbm(q + 3.0 * float3(noise(q * 1.3), noise(q * 1.3 + 9.0), 0.0) * 0.35, detail);
            float veil = smoothstep(0.42, 0.92, w), core = smoothstep(0.60, 0.95, w), tint = noise(d * 1.6 + 31.0);
            float3 glow = mix(float3(0.030, 0.060, 0.150), float3(0.125, 0.052, 0.024), smoothstep(0.35, 0.72, tint));
            c += (glow * veil * 0.75 + float3(0.17, 0.13, 0.16) * core * 0.35) * S[9].w * 2.2;
            // Dust lanes in front of the light
            c *= 1.0 - 0.55 * smoothstep(0.50, 0.70, fbm(d * 4.3 + 11.0, detail - 1.0));
        }
        return c * 0.42;
    }

    // MARK: Surfaces

    struct Skin { float3 color; float rough; float metal; float3 shine; };

    static float relief(constant float4 *S, float kind, float3 q, float detail) {
        if (kind < 0.5) return 0.10 * fbm(q * float3(2.0, 7.0, 2.0), detail);
        if (kind < 1.5) { float2 c = crystal(q * 3.4); return 0.34 * min(c.x, 0.24) + 0.10 * c.y * smoothstep(0.0, 0.1, c.x); }
        if (kind < 2.5) {
            float2 g = float2(atan2(q.z, q.x) * 14.0 / PI, q.y * 7.0), f = abs(fract(g) - 0.5);
            float pick = hash1(cell(float3(floor(g), 7.0)));
            float line = min(0.5 - f.x, 0.5 - f.y);
            return 0.045 * smoothstep(0.02, 0.07, line) + 0.035 * step(0.55, pick) * smoothstep(0.10, 0.14, line);
        }
        if (kind < 3.5) { float land = fbm(q * 2.3 + 4.0, detail + 1.0); return 0.30 * max(0.0, land - 0.53) ; }
        if (kind < 4.5) { float r = abs(fbm(q * 2.6, detail) - 0.5) * 2.0; return 0.30 * smoothstep(0.0, 0.28, r) + 0.10 * fbm(q * 9.0, detail - 1.0); }
        if (kind < 5.5) { float w = acos(clamp(q.y, -1.0, 1.0)); return (0.010 + 0.022 * S[0].y) * sin(w * 34.0 - S[0].x * 3.0); }
        return 0.16 * fbm(q * 4.0, detail);
    }
    static Skin skin(constant float4 *S, float kind, float3 q, float3 tint, float detail, float night) {
        Skin k; k.color = tint; k.rough = 0.5; k.metal = 0.0; k.shine = float3(0.0);
        if (kind < 0.5) {
            // Today: a golden giant with weather in bands
            float warp = fbm(q * float3(2.2, 4.0, 2.2) + 5.0, detail) - 0.5, swirl = fbm(q * float3(5.0, 16.0, 5.0) + warp * 4.0, detail) - 0.5;
            float band = 0.5 + 0.5 * sin(q.y * 15.0 + warp * 7.0 + swirl * 1.6);
            k.color = mix(float3(0.42, 0.17, 0.045), float3(0.95, 0.70, 0.36), smoothstep(0.1, 0.9, band));
            k.color = mix(k.color, float3(1.0, 0.90, 0.72), smoothstep(0.10, 0.45, swirl + 0.35 * band - 0.1) * 0.7);
            k.rough = 0.62;
        } else if (kind < 1.5) {
            // Memory: amethyst
            float2 c = crystal(q * 3.4);
            k.color = mix(float3(0.16, 0.06, 0.42), float3(0.56, 0.36, 0.95), c.y);
            k.rough = 0.10 + 0.16 * c.y; k.metal = 0.35;
            k.shine = float3(0.42, 0.20, 1.0) * (0.9 * (1.0 - smoothstep(0.0, 0.07, c.x)) + 0.16 * step(0.8, c.y) * (0.6 + 0.4 * sin(S[0].x * 1.3 + c.y * 60.0)));
        } else if (kind < 2.5) {
            // Devices: machined metal with lights
            float2 g = float2(atan2(q.z, q.x) * 14.0 / PI, q.y * 7.0), f = abs(fract(g) - 0.5);
            float pick = hash1(cell(float3(floor(g), 7.0))), line = min(0.5 - f.x, 0.5 - f.y);
            k.color = mix(float3(0.20, 0.25, 0.25), float3(0.52, 0.62, 0.58), pick); k.metal = 0.92;
            k.rough = 0.24 + 0.22 * pick + 0.08 * noise(q * float3(9.0, 120.0, 9.0));
            float lamp = step(0.80, pick) * smoothstep(0.16, 0.20, line);
            float blink = 0.55 + 0.45 * sin(S[0].x * (0.6 + 2.0 * pick) + pick * 90.0);
            k.shine = float3(0.12, 1.0, 0.55) * (1.0 * lamp * blink + 0.55 * (1.0 - smoothstep(0.010, 0.030, line)));
        } else if (kind < 3.5) {
            // Missions: a living blue planet
            float land = fbm(q * 2.3 + 4.0, detail + 1.0), shore = smoothstep(0.525, 0.545, land);
            float3 ground = mix(float3(0.07, 0.17, 0.09), float3(0.36, 0.30, 0.20), smoothstep(0.56, 0.68, land));
            k.color = mix(mix(float3(0.006, 0.030, 0.10), float3(0.010, 0.13, 0.24), smoothstep(0.42, 0.53, land)), ground, shore);
            k.rough = mix(0.16, 0.8, shore);
            float3 w = q * 3.1 + float3(S[0].x * 0.012, 0.0, 0.0);
            float cloud = smoothstep(0.50, 0.72, fbm(w + 1.6 * fbm(w * 1.4, detail - 1.0), detail + 1.0));
            k.color = mix(k.color, float3(0.88, 0.92, 0.97), cloud * 0.9); k.rough = mix(k.rough, 0.9, cloud);
            float town = smoothstep(0.62, 0.78, noise(q * 22.0)) * smoothstep(0.45, 0.62, noise(q * 7.0 + 3.0));
            k.shine = float3(1.0, 0.62, 0.25) * 1.3 * town * shore * (1.0 - cloud) * night;
        } else if (kind < 4.5) {
            // Mind: rock over fire
            float r = abs(fbm(q * 2.6, detail) - 0.5) * 2.0, crack = 1.0 - smoothstep(0.0, 0.13, r);
            float beat = 0.75 + 0.25 * sin(S[0].x * 1.1 + 7.0 * noise(q * 2.0)) + 0.8 * S[0].z;
            k.color = mix(float3(0.045, 0.034, 0.032), float3(0.17, 0.12, 0.10), noise(q * 8.0)); k.rough = 0.62;
            k.shine = (float3(1.0, 0.17, 0.025) * crack * 0.9 + float3(1.0, 0.60, 0.18) * pow(crack, 5.0) * 2.4) * beat;
        } else if (kind < 5.5) {
            // Voice: pearl
            k.color = float3(0.86, 0.80, 0.72); k.rough = 0.20;
            float w = acos(clamp(q.y, -1.0, 1.0)), wave = 0.5 + 0.5 * sin(w * 34.0 - S[0].x * 3.0);
            k.shine = float3(1.0, 0.78, 0.45) * pow(wave, 12.0) * (0.05 + 2.4 * S[0].y);
        } else {
            float r = fbm(q * 4.0, detail);
            k.color = tint * tint * (0.35 + 0.8 * r); k.rough = 0.45; k.metal = 0.5; k.shine = tint * tint * smoothstep(0.62, 0.75, r) * 0.9;
        }
        return k;
    }

    // One shell of energy: sharp branching threads with dark between them.
    static float3 shell(constant float4 *S, float3 q, float size, float turn, float detail, float3 color, float3 pale) {
        float3 m = spin(q, turn, 0.35 + size) * size;
        float bend = noise(m * 1.3 + S[0].x * 0.07);
        float a = abs(fbm(m + 1.3 * bend, detail) - 0.5), b = abs(fbm(m * 1.9 + 0.8 * bend + 30.0, detail) - 0.5);
        float where = smoothstep(0.34, 0.62, noise(m * 0.9 + 60.0 + S[0].x * 0.05));
        float line = 0.0045 / (a + 0.0045), fine = 0.0030 / (b + 0.0030);
        float beat = 0.75 + 0.25 * sin(S[0].x * 2.0 + bend * 20.0) + 1.6 * S[0].y;
        return (color * (line * 1.1 + 0.050 / (a + 0.10) * 0.10) + pale * line * line * line * 2.4 + color * fine * 0.55) * (0.12 + 0.88 * where) * beat;
    }
    // The light inside the glass core: three shells around a small sun.
    static float3 inside(constant float4 *S, float3 p, float3 rd) {
        float3 fire = mix(float3(1.0, 0.30, 0.045), float3(1.0, 0.07, 0.02), S[0].w), gold = mix(float3(1.0, 0.72, 0.38), float3(1.0, 0.40, 0.25), S[0].w);
        float3 ice = mix(float3(0.05, 0.24, 1.0), float3(0.9, 0.10, 0.05), S[0].w * 0.8), frost = float3(0.55, 0.80, 1.0);
        float detail = clamp(S[8].z, 1.5, 5.0), t = S[0].x, along = -dot(p, rd);
        float3 c = shell(S, p, 2.3, t * 0.09, detail, fire, gold) * 1.5;
        float away2 = max(0.0, dot(p, p) - along * along);
        for (int i = 0; i < 2; i++) {
            float r = i == 0 ? 0.80 : 0.56, h = r * r - away2;
            if (h <= 0.0) continue;
            h = sqrt(h);
            float edge = 1.0 + 0.5 * (1.0 - h / r);
            float3 front = (p + rd * (along - h)) / r, back = (p + rd * (along + h)) / r;
            if (i == 0) c += (shell(S, front, 2.0, -t * 0.13, detail, ice, frost) + 0.35 * shell(S, back, 2.0, -t * 0.13, detail - 1.0, ice, frost)) * edge;
            else c += shell(S, front, 1.7, t * 0.22, detail - 1.0, fire, gold) * 0.8 * edge;
        }
        // The far side of the outer shell
        c += shell(S, p + rd * 2.0 * along, 2.3, t * 0.09, detail - 1.0, fire, gold) * 0.45;
        float power = 1.0 + 1.6 * S[0].y + 0.4 * S[0].z * sin(t * 3.0);
        c += (gold * 6.5 * exp(-away2 * 95.0) + fire * 1.6 * exp(-away2 * 16.0) + fire * 0.16 * exp(-away2 * 3.2)) * power;
        return c;
    }

    static float3 lit(constant float4 *S, float3 p, float3 n, float3 v, float3 color, float rough, float metal, int skip) {
        float3 base = mix(float3(0.04), color, metal), matte = color * (1.0 - metal) / PI;
        float power = S[9].y;
        // Soft lamp up to the left, in front
        float sun = shadow(S, p, KEY, 100.0, 7.0, skip) * S[12].y * power;
        float3 c = (matte * max(dot(n, KEY), 0.0) + base * min(glint(n, v, KEY, max(rough, 0.09)), 12.0)) * float3(1.0, 0.94, 0.86) * 3.7 * sun;
        // The core itself
        float3 o = float3(S[7].yz, 0.0) - p; float d = length(o); float3 l = o / d;
        float near = 9.0 / (0.6 + d * d) * power * shadow(S, p + n * 0.004, l, d - 0.9, 4.0, skip);
        float wrap = max((dot(n, l) + 0.12) / 1.12, 0.0);
        c += (matte * wrap + base * min(glint(n, v, l, max(rough, 0.32)), 6.0)) * warm(S) * near;
        // Cold edge light from behind
        if (skip > -2) c += (matte * max(dot(n, RIM), 0.0) + base * min(glint(n, v, RIM, max(rough, 0.2)), 8.0)) * float3(0.38, 0.58, 1.0) * 3.4 * power * shadow(S, p, RIM, 100.0, 5.0, skip);
        // Light from everywhere
        c += color * (1.0 - metal) * mix(float3(0.010, 0.012, 0.020), float3(0.030, 0.038, 0.060), 0.5 - 0.5 * n.y) * open(S, p, n, skip) * power;
        return c;
    }

    // MARK: The picture. Returns light and the distance of what is in front.

    static float4 trace(constant float4 *S, float2 pixel) {
        float2 e = (pixel - S[2].xy) / (S[1].z * S[2].w);
        float3 forward = S[5].xyz, rd = normalize(S[3].xyz * e.x + S[4].xyz * e.y + forward);
        float3 ro = float3(S[3].w, S[4].w, S[5].w) - forward * S[2].z;
        float spread = 1.0 / (S[1].z * S[2].w), gone = 0.0;
        float3 light = float3(0.0), pass = float3(1.0);
        float depth = 60.0; bool first = true;
        int bounces = int(S[8].x), skip = -1; bool floored = false;
        for (int turnNo = 0; turnNo < 14; turnNo++) {
            Hit h = nearest(S, ro, rd, skip);
            if (h.kind == 0) { light += pass * (skip >= 0 && !floored ? sky(S, rd) + studio(S, rd, 0.0) : sky(S, rd)); break; }
            float3 p = ro + rd * h.t, v = -rd;
            float wide = (gone + h.t) * spread;
            if (h.kind == 3 || h.kind == 4) {
                // Thin metal: partly covered, so edges are smooth and what is behind shows through.
                float slant = max(abs(dot(rd, h.n)), 0.08), cover = 0.0;
                float3 c = float3(0.0);
                if (h.kind == 3) {
                    float fine = wide / slant, r = h.a;
                    float3 out3 = float3(cos(h.b), sin(h.b), 0.0);
                    float mid = r < 1.50 ? 1.415 : r < 1.665 ? 1.585 : r < 1.85 ? 1.75 : 1.955, half1 = r < 1.85 ? 0.036 : 0.030;
                    float across = (r - mid) / half1;
                    cover = 1.0 - smoothstep(half1 - fine, half1 + fine, abs(r - mid));
                    if (cover > 0.001) {
                        float u = clamp(across, -0.96, 0.96);
                        float3 n = normalize(h.n * sqrt(1.0 - u * u * 0.9) + out3 * u * 0.95);
                        float brushed = 0.24 + 0.10 * noise(float3(r * 260.0, h.b * 3.0, 1.0));
                        float3 metal = float3(0.62, 0.58, 0.53);
                        c = lit(S, p, n, v, metal, brushed, 1.0, -1) + studio(S, reflect(rd, n), brushed) * fresnel(metal, brushed, dot(n, v));
                        float glowing = 0.0; float3 tint = mix(float3(1.0, 0.42, 0.10), float3(1.0, 0.12, 0.04), S[0].w);
                        if (r < 1.85) {
                            float base = r < 1.50 ? S[6].x : r < 1.665 ? S[6].y : S[6].z, size = r < 1.50 ? 0.72 : r < 1.665 ? 0.735 : 0.72;
                            if (r > 1.50 && r < 1.665) tint = float3(0.10, 0.34, 1.0);
                            float turn = h.b - base; turn -= floor(turn / 1.0471976) * 1.0471976;
                            float ends = smoothstep(0.0, 0.012, turn) * (1.0 - smoothstep(size - 0.01, size, turn));
                            float groove = 1.0 - smoothstep(0.011 - fine * 0.5, 0.011 + fine, abs(r - mid));
                            glowing = groove * ends * (2.3 - 1.5 * turn / size);
                            float tip = length(float2((turn - 0.012) * r, r - mid));
                            glowing += 9.0 * (1.0 - smoothstep(0.016, 0.024 + fine, tip));
                            c = mix(c, float3(0.004), groove * (1.0 - ends) * 0.9);
                        } else {
                            float a = (h.b + S[0].x * 0.02) / (2.0 * PI);
                            float small = abs(fract(a * 120.0) - 0.5) / 120.0 * 2.0 * PI * r, big = abs(fract(a * 24.0) - 0.5) / 24.0 * 2.0 * PI * r;
                            glowing = 1.2 * max((1.0 - smoothstep(0.003, 0.004 + fine, small)) * step(abs(across), 0.45), 1.6 * (1.0 - smoothstep(0.006, 0.007 + fine, big)));
                        }
                        c += tint * glowing * 1.05 * (1.0 + S[0].y) * S[6].w;
                    }
                } else {
                    float4 place = S[13 + h.which * 3], look = S[14 + h.which * 3], shape = S[15 + h.which * 3];
                    float fine = wide / slant / place.w, r = h.a, kind = look.w;
                    cover = smoothstep(1.38 - fine, 1.38 + fine, r) * (1.0 - smoothstep(1.74 - fine, 1.74 + fine, r));
                    float gap = smoothstep(0.012, 0.012 + fine, abs(r - 1.585));
                    float grain = 0.65 * noise(float3(r * 46.0, 3.0 + kind * 7.0, 0.0)) + 0.35 * noise(float3(r * 130.0, kind, 9.0));
                    grain = mix(grain, 0.5, clamp(fine * 40.0, 0.0, 1.0));
                    cover *= gap * (0.42 + 0.56 * smoothstep(0.25, 0.65, grain));
                    if (cover > 0.001) {
                        float3 metal = mix(float3(0.55, 0.53, 0.50), look.xyz, 0.42) * (0.35 + 0.75 * grain);
                        c = lit(S, p, h.n, v, metal, 0.36, 0.85, -1) + studio(S, reflect(rd, h.n), 0.35) * metal * 0.5;
                        // Thin rings also let light through from behind.
                        c += metal * max(-dot(h.n, KEY), 0.0) * 0.35 * S[9].y;
                        float along = fract((h.b + 0.5 * PI) / (2.0 * PI) - shape.z * S[0].x * 0.22);
                        float line = 1.0 - smoothstep(0.014, 0.014 + fine, abs(r - 1.705));
                        float done = shape.y >= 0.999 ? 1.0 : (1.0 - smoothstep(shape.y - 0.004, shape.y, along));
                        c += look.xyz * look.xyz * line * (0.05 + 0.95 * done); cover = max(cover, line * gap * smoothstep(1.38 - fine, 1.38 + fine, r));
                    }
                }
                light += pass * c * cover;
                if (first && cover > 0.5) { depth = dot(p - (float3(S[3].w, S[4].w, S[5].w) - forward * S[2].z), forward); first = false; }
                pass *= 1.0 - cover;
                gone += h.t; ro = p + rd * 0.0015;
                if (max(pass.x, max(pass.y, pass.z)) < 0.01) break;
                continue;
            }
            float cosine = dot(h.n, v);
            if (first) { depth = dot(p - (float3(S[3].w, S[4].w, S[5].w) - forward * S[2].z), forward) + (h.kind == 1 ? S[7].x * cosine : 0.0); first = false; }
            float3 mirror; float rough = 0.0; float3 n = h.n;
            if (h.kind == 1) {
                float glass = 0.045 + 0.955 * pow(1.0 - clamp(cosine, 0.0, 1.0), 5.0);
                float3 bent = refract(rd, n, 0.84);
                light += pass * (1.0 - glass) * inside(S, n, bent);
                // A thin coat that shimmers toward the edge
                float film = pow(1.0 - clamp(cosine, 0.0, 1.0), 3.5);
                light += pass * film * (0.5 + 0.5 * cos(float3(0.0, 2.1, 4.2) + cosine * 9.0 + 0.4)) * 0.10 * S[9].y;
                light += pass * warm(S) * film * 0.35;
                mirror = float3(glass); rough = 0.0;
            } else if (h.kind == 2) {
                float4 place = S[13 + h.which * 3], look = S[14 + h.which * 3], shape = S[15 + h.which * 3];
                float kind = look.w, tilt = 0.25 + 0.1 * kind, turn = shape.w;
                float3 q = spin(h.n, turn, tilt);
                // Detail smaller than a pixel would only flicker.
                float detail = min(S[8].z, max(1.5, log2(place.w / wide) - 1.6));
                float seen = clamp(0.05 * place.w / wide, 0.0, 1.0) * S[12].x;
                if (seen > 0.02) {
                    float e1 = max(0.006, 0.8 * wide / place.w), at = relief(S, kind, q, detail);
                    float3 up = abs(q.y) < 0.9 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0), a1 = normalize(cross(up, q)), a2 = cross(q, a1);
                    float2 slope = float2(relief(S, kind, normalize(q + a1 * e1), detail) - at, relief(S, kind, normalize(q + a2 * e1), detail) - at) / e1;
                    float3 bumped = normalize(q - (a1 * slope.x + a2 * slope.y) * seen);
                    // Back from the turning surface to the space
                    float c = cos(turn), s = sin(turn);
                    bumped = float3(c * bumped.x - s * bumped.z, bumped.y, c * bumped.z + s * bumped.x);
                    c = cos(tilt); s = sin(tilt);
                    n = float3(c * bumped.x - s * bumped.y, c * bumped.y + s * bumped.x, bumped.z);
                    if (dot(n, v) < 0.02) n = normalize(n + v * (0.03 - dot(n, v)));
                }
                float3 toward = normalize(-place.xyz);
                float night = 1.0 - smoothstep(-0.1, 0.25, max(dot(h.n, KEY), dot(h.n, toward) * 0.8));
                Skin k = skin(S, kind, q, look.xyz, detail, night);
                rough = k.rough;
                light += pass * (lit(S, p + h.n * 0.002, n, v, k.color, k.rough, k.metal, h.which) + k.shine);
                float3 base = mix(float3(0.04), k.color, k.metal);
                mirror = fresnel(base, rough, dot(n, v)) * (1.0 - 0.75 * rough);
                if (kind > 4.5 && kind < 5.5) { float3 f = 0.5 + 0.5 * cos(float3(0.0, 2.1, 4.2) + dot(n, v) * 7.0); mirror += f * 0.16; }
                // Air around the edge
                float air = pow(1.0 - clamp(cosine, 0.0, 1.0), 3.0), day = max(dot(h.n, KEY), 0.0) * 1.3 + max(dot(h.n, toward), 0.0) * 0.7 + max(dot(h.n, RIM), 0.0) * 0.9 + 0.12;
                light += pass * look.xyz * look.xyz * air * day * (kind < 0.5 || (kind > 2.5 && kind < 3.5) ? 0.95 : 0.35) * S[9].y;
            } else {
                // Black polished floor
                float r = length(p.xz), fog = exp(-r * r / 95.0) * S[9].x;
                float fine = wide / max(rd.y, 0.02);
                float wear = noise(float3(p.x * 1.3, 2.0, p.z * 1.3)) * 0.6 + 0.4 * noise(float3(p.x * 6.0, 5.0, p.z * 6.0));
                float3 c = lit(S, p, n, v, float3(0.022, 0.023, 0.028), 0.34, 0.0, -2);
                float ring = abs(fract(r / 1.3 + 0.5) - 0.5) * 1.3, lines = (1.0 - smoothstep(0.008, 0.010 + fine, ring)) * exp(-r * r / 34.0) / (1.0 + fine * 24.0);
                c += warm(S) * lines * 0.30 * step(0.6, r);
                light += pass * (c * fog + sky(S, rd) * (1.0 - fog));
                mirror = float3(mix(0.10, 0.85, pow(1.0 - clamp(rd.y, 0.0, 1.0), 4.0)) * (0.62 + 0.38 * wear)) * fog;
                rough = 0.05;
                if (bounces < 1) { light += pass * mirror * studio(S, reflect(rd, n), 0.4) * 0.3; break; }
            }
            float3 back = reflect(rd, n);
            pass *= mirror;
            if (bounces < 1 || max(pass.x, max(pass.y, pass.z)) < 0.015 || rough > 0.5) { light += pass * (h.kind == 5 ? sky(S, back) : studio(S, back, rough)); break; }
            bounces--; gone += h.t; floored = h.kind == 5;
            ro = p + h.n * 0.002; rd = back; skip = h.kind == 5 ? -1 : h.which;
        }
        // One impossible value would spread through the glow over the whole window.
        light = float3(light.x >= 0.0 && light.x < 60.0 ? light.x : light.x >= 60.0 ? 60.0 : 0.0, light.y >= 0.0 && light.y < 60.0 ? light.y : light.y >= 60.0 ? 60.0 : 0.0, light.z >= 0.0 && light.z < 60.0 ? light.z : light.z >= 60.0 ? 60.0 : 0.0);
        return float4(light, depth);
    }

    // Dust in the air makes the light itself visible, with dark shafts behind every planet.
    static float4 beams(constant float4 *S, texture2d<float> scene, float2 uv) {
        float2 pixel = uv * S[1].xy, e = (pixel - S[2].xy) / (S[1].z * S[2].w);
        float3 forward = S[5].xyz, way = S[3].xyz * e.x + S[4].xyz * e.y + forward, ro = float3(S[3].w, S[4].w, S[5].w) - forward * S[2].z;
        float far = min(scene.sample(smp, uv).w, S[2].z + 6.0), near = max(0.4, S[2].z - 5.5);
        if (far <= near || S[8].y < 1.0) return float4(0.0);
        float2 spot = floor(uv * S[1].xy * 0.5);
        float jitter = fract(52.9829189 * fract(dot(spot, float2(0.06711056, 0.00583715))));
        int steps = int(S[8].y), count = int(S[1].w);
        float dt = (far - near) / float(steps), size = length(way);
        float3 sum = float3(0.0), middle = float3(S[7].yz, 0.0);
        for (int i = 0; i < steps; i++) {
            float3 p = ro + way * (near + dt * (float(i) + jitter));
            float3 o = middle - p; float d = length(o); float3 l = o / max(d, 0.01);
            float open1 = 1.0, open2 = softBall(p, KEY, middle, S[7].x, 6.0, 100.0);
            if (S[8].w > 0.5) for (int j = 0; j < count; j++) {
                float4 place = S[13 + j * 3];
                open1 *= softBall(p, l, place.xyz, place.w, 9.0, d);
                open2 *= softBall(p, KEY, place.xyz, place.w, 6.0, 100.0);
            }
            float dust = 0.55 + 0.9 * noise(p * 0.9 + float3(S[0].x * 0.05, 0.0, S[0].x * 0.03));
            sum += (warm(S) * 0.018 * open1 / (0.35 + d * d) * smoothstep(0.9, 1.25, d) + float3(0.70, 0.80, 1.0) * 0.0009 * S[12].y * open2) * dust;
        }
        return float4(sum * dt * size * S[9].z * S[9].y, 1.0);
    }

    static float4 join(constant float4 *S, texture2d<float> scene, texture2d<float> air, float2 uv) {
        float4 c = scene.sample(smp, uv);
        float2 o = 2.0 / S[1].xy;
        float3 a = air.sample(smp, uv).xyz * 0.25;
        a += (air.sample(smp, uv + float2(o.x, o.y)).xyz + air.sample(smp, uv + float2(-o.x, o.y)).xyz + air.sample(smp, uv + float2(o.x, -o.y)).xyz + air.sample(smp, uv - o).xyz) * 0.1875;
        return float4(c.xyz + a, 1.0);
    }

    // Glow: smaller and smaller pictures, then back up.
    static float4 shrink(texture2d<float> from, float2 uv, float2 texel, float first) {
        float3 c = from.sample(smp, uv).xyz * 0.125;
        for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
            if (x == 0 && y == 0) continue;
            float share = (x == 0 || y == 0) ? 0.0625 : 0.03125;
            c += from.sample(smp, uv + float2(float(x), float(y)) * 2.0 * texel).xyz * share;
        }
        c += (from.sample(smp, uv + texel).xyz + from.sample(smp, uv - texel).xyz + from.sample(smp, uv + float2(texel.x, -texel.y)).xyz + from.sample(smp, uv + float2(-texel.x, texel.y)).xyz) * 0.125;
        if (first > 0.5) { float high = max(c.x, max(c.y, c.z)); c *= smoothstep(0.25, 1.6, high) / (1.0 + high * 0.04); }
        return float4(c, 1.0);
    }
    static float4 grow(texture2d<float> from, float2 uv, float2 texel) {
        float3 c = from.sample(smp, uv).xyz * 0.25;
        c += (from.sample(smp, uv + float2(texel.x, 0.0)).xyz + from.sample(smp, uv - float2(texel.x, 0.0)).xyz + from.sample(smp, uv + float2(0.0, texel.y)).xyz + from.sample(smp, uv - float2(0.0, texel.y)).xyz) * 0.125;
        c += (from.sample(smp, uv + texel).xyz + from.sample(smp, uv - texel).xyz + from.sample(smp, uv + float2(texel.x, -texel.y)).xyz + from.sample(smp, uv + float2(-texel.x, texel.y)).xyz) * 0.0625;
        return float4(c, 1.0);
    }

    // Focus: what is much nearer or farther than the target gets soft.
    static float unsharp(constant float4 *S, float depth) { return min(1.0, abs(1.0 - S[2].z / max(depth, 0.3)) * 1.15) * S[11].z; }
    static float4 focus(constant float4 *S, texture2d<float> picture, texture2d<float> scene, float2 uv) {
        float depth = scene.sample(smp, uv).w, size = unsharp(S, depth), most = S[1].y * 0.014;
        float3 sum = picture.sample(smp, uv).xyz; float all = 1.0;
        for (int i = 1; i < 40; i++) {
            float r = sqrt(float(i) / 39.0), a = float(i) * 2.3999632;
            float2 at = uv + float2(cos(a), sin(a)) * r * most / S[1].xy;
            float other = scene.sample(smp, at).w, reach = unsharp(S, other);
            // Something sharp in front must not leak into the soft background.
            float blur = other > depth ? min(reach, size) : reach;
            float share = smoothstep(r - 0.08, r + 0.08, blur);
            sum += picture.sample(smp, at).xyz * share; all += share;
        }
        return float4(sum / all, 1.0);
    }

    static float3 film(constant float4 *S, float3 c) {
        c *= S[10].y;
        c = pow(max(c, float3(0.0)) / 0.18, float3(S[10].w)) * 0.18;
        float grey = dot(c, float3(0.2126, 0.7152, 0.0722));
        c = max(float3(0.0), mix(float3(grey), c, S[10].z));
        // Very bright colors turn white, as on film.
        float high = max(c.x, max(c.y, c.z)); c = mix(c, float3(high), smoothstep(2.0, 14.0, high) * 0.7);
        c = c * (2.51 * c + 0.03) / (c * (2.43 * c + 0.59) + 0.14);
        return pow(clamp(c, 0.0, 1.0), float3(1.0 / 2.2));
    }
    static float4 finish(constant float4 *S, texture2d<float> picture, texture2d<float> glow, float2 uv, float2 shown) {
        float2 texel = 1.0 / S[1].xy, off = uv - 0.5;
        float2 split = off * dot(off, off) * 0.010 * S[11].x;
        float3 c = float3(picture.sample(smp, uv + split).x, picture.sample(smp, uv).y, picture.sample(smp, uv - split).z);
        if (S[12].w > 0.5) {
            // Smooth the edges that are still jagged.
            float3 g = float3(0.3, 0.6, 0.1);
            float m = dot(film(S, c), g);
            float a = dot(film(S, picture.sample(smp, uv + float2(-texel.x, -texel.y) * 0.5).xyz), g), b = dot(film(S, picture.sample(smp, uv + float2(texel.x, -texel.y) * 0.5).xyz), g);
            float d = dot(film(S, picture.sample(smp, uv + float2(-texel.x, texel.y) * 0.5).xyz), g), e = dot(film(S, picture.sample(smp, uv + texel * 0.5).xyz), g);
            float low = min(m, min(min(a, b), min(d, e))), high = max(m, max(max(a, b), max(d, e)));
            if (high - low > max(0.05, high * 0.12)) {
                float2 way = float2(-((a + b) - (d + e)), (a + d) - (b + e));
                way = clamp(way / (min(abs(way.x), abs(way.y)) + 0.03), -6.0, 6.0) * texel;
                float3 near = 0.5 * (picture.sample(smp, uv - way / 6.0).xyz + picture.sample(smp, uv + way / 6.0).xyz);
                float3 wide = near * 0.5 + 0.25 * (picture.sample(smp, uv - way * 0.5).xyz + picture.sample(smp, uv + way * 0.5).xyz);
                float test = dot(film(S, wide), g);
                c = test < low || test > high ? near : wide;
            }
        }
        c += glow.sample(smp, uv).xyz * 0.060 * S[10].x;
        c *= 1.0 - S[11].x * 0.85 * smoothstep(0.12, 0.62, dot(off, off) * 1.35);
        c = film(S, c);
        uint seed = uint(shown.x) * 1973u + uint(shown.y) * 9277u + uint(S[11].w) * 26699u;
        c += (hash1(seed) - 0.5) * (0.055 * S[11].y * (1.0 - 0.6 * dot(c, float3(0.33))) + 0.004);
        return float4(c, 1.0);
    }

    // MARK: Entry points

    struct Page { float4 position [[position]]; float2 uv; };
    vertex Page page(uint id [[vertex_id]]) {
        float2 p = float2(id == 1u ? 3.0 : -1.0, id == 2u ? 3.0 : -1.0);
        Page o; o.position = float4(p, 0.0, 1.0); o.uv = float2(p.x * 0.5 + 0.5, 0.5 - p.y * 0.5); return o;
    }
    fragment float4 pageTrace(Page in [[stage_in]], constant float4 *S [[buffer(0)]]) { return trace(S, in.uv * S[1].xy); }
    fragment float4 pageBeams(Page in [[stage_in]], constant float4 *S [[buffer(0)]], texture2d<float> a [[texture(0)]]) { return beams(S, a, in.uv); }
    fragment float4 pageJoin(Page in [[stage_in]], constant float4 *S [[buffer(0)]], texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]]) { return join(S, a, b, in.uv); }
    fragment float4 pageShrink(Page in [[stage_in]], constant float4 &size [[buffer(1)]], texture2d<float> a [[texture(0)]]) { return shrink(a, in.uv, size.xy, size.z); }
    fragment float4 pageGrow(Page in [[stage_in]], constant float4 &size [[buffer(1)]], texture2d<float> a [[texture(0)]]) { return grow(a, in.uv, size.xy); }
    fragment float4 pageFocus(Page in [[stage_in]], constant float4 *S [[buffer(0)]], texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]]) { return focus(S, a, b, in.uv); }
    fragment float4 pageFinish(Page in [[stage_in]], constant float4 *S [[buffer(0)]], constant float4 &size [[buffer(1)]], texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]]) {
        // While the intro turns into the interface this picture comes up over the dots.
        return finish(S, a, b, in.uv, in.position.xy) * size.w;
    }
    """
}
