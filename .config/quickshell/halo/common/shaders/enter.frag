// enter.frag (2026-11-25): DESIGN.md's entrance for a whole panel's content in one pass — staggered from
// top to bottom by screen position (each band starts a little later: the "stagger 30–50 ms"), rising
// from below (+8–14 px) and coming out of a blur (6–10 px) as it fades in. Driven by common/Enter.qml,
// which only renders it while the entrance runs (≈ .6 s), so it costs nothing at rest.
// Compile: tools/build-shaders.sh (qsb → enter.frag.qsb).
#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;    // 0..1, linear in time
    float spread;      // share of the time over which the bands' starts are spread (top → bottom)
    float rise;        // how far the content comes from, in uv (px / height)
    float blur;        // the starting blur radius, in px
    vec2 texel;        // 1 / size
};
layout(binding = 1) uniform sampler2D source;

// a soft ease-out: smoothstep's gentle start into a long settle (2026-11-25: the first curve,
// 1 − (1 − t)^3.4, did most of the motion in the first ~150 ms and read as abrupt)
float ease(float t) { float s = t * t * (3.0 - 2.0 * t); return mix(s, 1.0 - pow(1.0 - t, 2.2), 0.6); }

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp((progress - uv.y * spread) / (1.0 - spread), 0.0, 1.0);
    float e = ease(p);
    float k = 1.0 - e;
    if (e <= 0.0) { fragColor = vec4(0.0); return; }
    vec2 s = vec2(uv.x, uv.y - k * rise);
    vec4 c = texture(source, s);
    float r = k * blur;
    if (r > 0.35) {
        // 12 taps on a golden-angle spiral + the centre: a soft disc blur
        vec4 acc = c;
        float w = 1.0;
        for (int i = 1; i <= 12; i++) {
            float fi = float(i);
            float a = fi * 2.39996;
            float d = sqrt(fi / 12.0) * r;
            float wi = 1.0 - 0.5 * fi / 12.0;
            acc += texture(source, s + vec2(cos(a), sin(a)) * d * texel) * wi;
            w += wi;
        }
        c = acc / w;
    }
    fragColor = c * e * qt_Opacity;
}
