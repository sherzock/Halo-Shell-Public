// Horizon (2026-11-24): the HALO wallpaper motif in one fragment pass. Every number is transcribed from
// docs/mockups/Main.dc.html (lines 57–87, the CSS layers of the desktop) in mockup units (1440×900),
// so this file *is* the design token for the horizon. Layers, back to front:
//   lens gradient → particle beams ×2 → ripples ×3 → breathing core → horizon highlight → dome
//   (+ its 1.5 px rim and glow) → lofi warm light + dust → top darkening → vignette
// Light (paper, 2026-11-24): not mocked as a wallpaper, so it is derived from mockup 06 — paper #e9e9ee,
// ink hairlines (rgba(20,20,24,.55)), blue #5b5ef0 glows; same geometry and motion, no darkening.
// Bubbles, crescent and grain are QML on top (common/Horizon.qml). `t` comes from an Ambient clock at
// 30 fps; when it stops, nothing redraws. Compile: tools/build-shaders.sh (qsb → horizon.frag.qsb).
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;        // seconds
    float aspect;   // width / height of the item
    float px;       // mockup units per device pixel (for 1-px-ish antialiasing)
    float lofi;     // 0..1 warm light
    float light;    // 1 = paper theme (see the light branch at the end)
};

#define BEAM_GAIN 1.8

vec3 rgb(float r, float g, float b) { return vec3(r, g, b) / 255.0; }
void over(inout vec3 c, vec3 col, float a) { c = mix(c, col, clamp(a, 0.0, 1.0)); }
float fr(float x) { return x - floor(x); }
// CSS "ease-out" ≈ cubic-bezier(0,0,.58,1); "ease-in-out" ≈ smoothstep
float easeOut(float x) { return 1.0 - (1.0 - x) * (1.0 - x) * (1.0 - 0.35 * x); }

// piecewise-linear gradient helpers (CSS colour stops)
vec4 stops5(float d, vec4 c0, float p0, vec4 c1, float p1, vec4 c2, float p2, vec4 c3, float p3, vec4 c4, float p4) {
    if (d <= p0) return c0;
    if (d <= p1) return mix(c0, c1, (d - p0) / (p1 - p0));
    if (d <= p2) return mix(c1, c2, (d - p1) / (p2 - p1));
    if (d <= p3) return mix(c2, c3, (d - p2) / (p3 - p2));
    if (d <= p4) return mix(c3, c4, (d - p3) / (p4 - p3));
    return c4;
}

// approximate distance (in mockup px) to an axis-aligned ellipse outline
float ellipseDist(vec2 q, vec2 R) {
    float k0 = length(q / R);
    float k1 = length(q / (R * R));
    return (k0 - 1.0) * k0 / max(k1, 1e-4);
}

// one dotted particle beam (radial-gradient dots in a tile, scrolling down, masked by an ellipse)
float beam(vec2 p, float w, vec2 cell, float r0, float r1, float period, float travel, float mRx, float mid, float midA, float end) {
    vec2 b = vec2(p.x - (720.0 - w * 0.5), p.y);        // box: left 50% - w/2, top 0, height 480
    if (b.x < 0.0 || b.x > w || b.y > 480.0) return 0.0;
    vec2 g = vec2(b.x, b.y - fr(t / period) * travel);  // background-position moves the pattern down
    vec2 c = mod(g, cell) - cell * 0.5;
    float dot = 1.0 - smoothstep(r0, r1, length(c));
    // mask: radial-gradient(ellipse mRx% 100% at 50% 100%) — farthest-side radii (w*mRx, 480)
    float md = length(vec2((b.x - w * 0.5) / (w * mRx), (b.y - 480.0) / 480.0));
    float m = md < mid ? mix(1.0, midA, md / mid) : (md < end ? mix(midA, 0.0, (md - mid) / (end - mid)) : 0.0);
    return dot * m;
}

vec3 darkHorizon(vec2 uv, vec2 p, float W) {
    // mockup coordinates: height maps to 900, x is centred on 720 whatever the aspect
    // 1 · lens: radial-gradient(ellipse 70% 85% at 50% 58%, #262250 0, #141230 38%, #08070f 66%, #040406 100%)
    float d = length((p - vec2(720.0, 522.0)) / vec2(0.70 * W, 0.85 * 900.0));
    vec3 c = stops5(d, vec4(rgb(38,34,80),1), 0.0, vec4(rgb(38,34,80),1), 0.0001,
                       vec4(rgb(20,18,48),1), 0.38, vec4(rgb(8,7,15),1), 0.66, vec4(rgb(4,4,6),1), 1.0).rgb;

    // 2 · particle beams (opacity .55 / .35)
    // BEAM_GAIN: CSS draws a 1 px dot with a full-pixel AA fringe; our smoothstep dots are thinner, so
    // they are brightened to match the render of mockup 02 (calibrated by eye, 2026-11-24)
    over(c, rgb(240,238,255), BEAM_GAIN * 0.55 * 0.95 * beam(p, 280.0, vec2(7.0, 9.0), 1.0, 1.5, 2.6, 90.0, 0.40, 0.45, 0.35, 0.72));
    over(c, rgb(201,196,255), BEAM_GAIN * 0.35 * 0.90 * beam(p, 420.0, vec2(11.0, 13.0), 1.0, 1.6, 5.0, 130.0, 0.45, 0.70, 0.0, 0.70));

    // 3 · ripples: ellipses at (720,470), scale .82→1.18 (ease-out, 6 s), opacity 0 →.75 (25 %) → 0
    vec3 rc[3] = vec3[](rgb(143,140,255), rgb(107,110,245), rgb(80,76,210));
    float ra[3] = float[](0.55, 0.45, 0.40);
    vec2 rs[3] = vec2[](vec2(280.0, 125.0), vec2(380.0, 165.0), vec2(490.0, 210.0));
    float rw[3] = float[](2.0, 3.0, 4.0);    // border
    float rb[3] = float[](2.0, 4.0, 6.0);    // blur
    for (int i = 0; i < 3; i++) {
        float ph = fr((t + 2.0 * float(i)) / 6.0);
        float sc = mix(0.82, 1.18, easeOut(ph));
        float op = ph < 0.25 ? 0.75 * easeOut(ph / 0.25) : 0.75 * (1.0 - easeOut((ph - 0.25) / 0.75));
        float sd = abs(ellipseDist(p - vec2(720.0, 470.0), rs[i] * sc)) - rw[i] * 0.5;
        float sig = max(rb[i], 0.7);
        float a = exp(-max(sd, 0.0) * max(sd, 0.0) / (2.0 * sig * sig));
        over(c, rc[i], a * ra[i] * op);
    }

    // 4 · breathing core: 640×330 at (720,448), gradient centred at 50% 62% of the box, 6 s ease-in-out
    float br = 0.5 - 0.5 * cos(6.2831853 * fr(t / 6.0));
    float cs = mix(1.0, 1.06, br), co = mix(0.9, 1.0, br);
    vec2 cq = (p - vec2(720.0, 448.0)) / cs + vec2(0.0, 448.0 - 487.6);   // to the gradient centre
    float cd = length(cq / vec2(452.0, 289.0));
    vec4 core = stops5(cd, vec4(1.0,1.0,1.0,0.95), 0.0, vec4(rgb(214,208,255),0.85), 0.12,
                       vec4(rgb(130,124,255),0.55), 0.30, vec4(rgb(80,70,200),0.22), 0.52, vec4(rgb(40,30,120),0.0), 0.72);
    float inBox = 1.0 - smoothstep(0.96, 1.04, length((p - vec2(720.0, 448.0)) / (vec2(320.0, 165.0) * cs)));
    over(c, core.rgb, core.a * co * inBox);

    // 5 · horizon highlight: 240×50 centred at (720,471), white → .6 at 40 % → 0 at 75 %
    float hd = length((p - vec2(720.0, 471.0)) / vec2(170.0, 35.0));
    float ha = hd < 0.4 ? mix(1.0, 0.6, hd / 0.4) : (hd < 0.75 ? mix(0.6, 0.0, (hd - 0.4) / 0.35) : 0.0);
    over(c, vec3(1.0), ha);

    // 6 · dome: from x −60 to 1500, top 470, top corners 50%/50 px → curved top edge
    float dx = clamp((p.x - 720.0) / 780.0, -1.0, 1.0);
    float top = 470.0 + 50.0 * (1.0 - sqrt(1.0 - dx * dx));
    float sdTop = p.y - top;                                   // >0 inside the dome
    // glow above the rim: box-shadow 0 -6px 30px rgba(190,182,255,.5)
    // (shadow centred 6 px above the rim, gaussian σ = blur/2; only the part above the rim shows)
    float g = exp(-pow((sdTop + 6.0) / 15.0, 2.0)) * (1.0 - smoothstep(-px, px, sdTop));
    over(c, rgb(190,182,255), 0.5 * g);
    float inside = smoothstep(-px, px, sdTop);
    if (inside > 0.0) {
        float ly = clamp((p.y - 470.0) / 520.0, 0.0, 1.0);
        vec4 lin = ly < 0.4 ? mix(vec4(rgb(70,62,150),0.64), vec4(rgb(30,26,70),0.88), ly / 0.4)
                            : mix(vec4(rgb(30,26,70),0.88), vec4(rgb(8,7,16),0.97), (ly - 0.4) / 0.6);
        vec3 dome = mix(c, lin.rgb, lin.a);
        float rd = length((p - vec2(720.0, 470.0)) / vec2(468.0, 114.4));
        over(dome, rgb(200,195,255), 0.32 * clamp(1.0 - rd, 0.0, 1.0));
        c = mix(c, dome, inside);
    }
    // the 1.5 px rim
    float rim = 1.0 - smoothstep(0.75, 0.75 + px, abs(sdTop - 0.75));
    over(c, rgb(236,232,255), 0.9 * rim);

    // 7 · lofi: warm light, screen blend
    if (lofi > 0.0) {
        float wd = length((p - vec2(720.0, 540.0)) / vec2(0.70 * W, 0.70 * 900.0));
        vec4 w = mix(vec4(1.0, 170.0/255.0, 110.0/255.0, 0.12), vec4(1.0, 150.0/255.0, 80.0/255.0, 0.04), clamp(wd, 0.0, 1.0));
        c = 1.0 - (1.0 - c) * (1.0 - w.rgb * w.a * lofi);
        // light dust (mockup 02b, 2026-11-24): 46 dots falling 9–18 s, drifting 14 px right then 20 px left;
        // white 1–3 px cores with a 6 px lilac glow. Here and not in QML: 46 moving items cost ~3.5 % CPU.
        for (int i = 0; i < 46; i++) {
            float fi = float(i);
            float T = 9.0 + mod(fi * 7.0, 10.0);
            float ph = fr((t + mod(fi * 13.0, 90.0) / 5.0) / T);
            float dx = ph < 0.5 ? 28.0 * ph : 14.0 - 40.0 * (ph - 0.5);
            vec2 at = vec2(720.0 - 0.5 * W + fr(fi * 1.375) * W + dx, -20.0 + ph * 940.0);
            float d = length(p - at);
            if (d > 14.0) continue;
            float r = 0.5 * (1.0 + mod(fi, 3.0));
            float o = (0.35 + mod(fi * 3.0, 5.0) / 10.0) * lofi;
            over(c, rgb(201,196,255), 0.9 * o * exp(-d * d / 18.0) * 0.6);
            over(c, vec3(1.0), o * (1.0 - smoothstep(r - px, r + px, d)));
        }
    }

    // 8 · top darkening so the bar reads: black .55 → 0 at 36 %
    over(c, vec3(0.0), 0.55 * clamp(1.0 - uv.y / 0.36, 0.0, 1.0));

    // 9 · vignette: circle at 50% 52%, 0 at 48 %, .5 at 66 %, .9 at 86 % (farthest corner)
    float vr = length(p - vec2(720.0, 468.0)) / length(vec2(W * 0.5, 468.0));
    float va = vr < 0.48 ? 0.0 : (vr < 0.66 ? mix(0.0, 0.5, (vr - 0.48) / 0.18) : mix(0.5, 0.9, clamp((vr - 0.66) / 0.20, 0.0, 1.0)));
    over(c, vec3(0.0), va);
    return c;
}

vec3 lightHorizon(vec2 uv, vec2 p, float W) {
    vec3 paper = rgb(233,233,238), ink = rgb(20,20,24), blue = rgb(91,94,240), lil = rgb(169,166,255);
    // lens: paper, a touch brighter around the horizon, greyer at the edges
    float d = length((p - vec2(720.0, 522.0)) / vec2(0.70 * W, 0.85 * 900.0));
    vec3 c = mix(rgb(242,242,247), rgb(222,222,229), smoothstep(0.2, 1.0, d));
    // beams: ink-blue dots
    over(c, blue, BEAM_GAIN * 0.30 * beam(p, 280.0, vec2(7.0, 9.0), 1.0, 1.5, 2.6, 90.0, 0.40, 0.45, 0.35, 0.72));
    over(c, ink, BEAM_GAIN * 0.16 * beam(p, 420.0, vec2(11.0, 13.0), 1.0, 1.6, 5.0, 130.0, 0.45, 0.70, 0.0, 0.70));
    // ripples: blue hairline ellipses
    vec2 rs[3] = vec2[](vec2(280.0, 125.0), vec2(380.0, 165.0), vec2(490.0, 210.0));
    for (int i = 0; i < 3; i++) {
        float ph = fr((t + 2.0 * float(i)) / 6.0);
        float sc = mix(0.82, 1.18, easeOut(ph));
        float op = ph < 0.25 ? easeOut(ph / 0.25) : 1.0 - easeOut((ph - 0.25) / 0.75);
        float sd = abs(ellipseDist(p - vec2(720.0, 470.0), rs[i] * sc)) - 0.5 - float(i) * 0.5;
        float sig = 1.0 + float(i);
        over(c, blue, 0.35 * op * exp(-max(sd, 0.0) * max(sd, 0.0) / (2.0 * sig * sig)));
    }
    // breathing core: blue → lilac → white centre (the music cover's orb, spread out)
    float br = 0.5 - 0.5 * cos(6.2831853 * fr(t / 6.0));
    float cs = mix(1.0, 1.06, br);
    float cd = length(((p - vec2(720.0, 448.0)) / cs + vec2(0.0, -39.6)) / vec2(452.0, 289.0));
    vec4 core = stops5(cd, vec4(1.0,1.0,1.0,0.9), 0.0, vec4(rgb(241,240,255),0.8), 0.10,
                       vec4(lil,0.55), 0.26, vec4(blue,0.22), 0.50, vec4(blue,0.0), 0.72);
    over(c, core.rgb, core.a * mix(0.85, 1.0, br));
    // dome: slightly deeper paper, ink rim
    float dx = clamp((p.x - 720.0) / 780.0, -1.0, 1.0);
    float sdTop = p.y - (470.0 + 50.0 * (1.0 - sqrt(1.0 - dx * dx)));
    float ly = clamp((p.y - 470.0) / 520.0, 0.0, 1.0);
    vec3 dome = mix(rgb(214,213,236), rgb(226,226,232), smoothstep(0.0, 0.6, ly));
    float rd = length((p - vec2(720.0, 470.0)) / vec2(468.0, 114.4));
    over(dome, lil, 0.45 * clamp(1.0 - rd, 0.0, 1.0));
    c = mix(c, dome, smoothstep(-px, px, sdTop));
    float rim = 1.0 - smoothstep(0.5, 0.5 + px, abs(sdTop - 0.5));
    over(c, ink, 0.55 * rim);
    float hd = length((p - vec2(720.0, 471.0)) / vec2(170.0, 35.0));
    over(c, vec3(1.0), clamp(1.0 - hd / 0.75, 0.0, 1.0));
    // soft edge falloff instead of the black vignette
    float vr = length(p - vec2(720.0, 468.0)) / length(vec2(W * 0.5, 468.0));
    over(c, rgb(200,200,210), 0.35 * smoothstep(0.6, 1.0, vr));
    return c;
}

void main() {
    // mockup coordinates: height maps to 900, x is centred on 720 whatever the aspect
    vec2 uv = qt_TexCoord0;
    vec2 p = vec2((uv.x - 0.5) * aspect * 900.0 + 720.0, uv.y * 900.0);
    float W = 900.0 * aspect;
    vec3 c = light > 0.5 ? lightHorizon(uv, p, W) : darkHorizon(uv, p, W);
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
