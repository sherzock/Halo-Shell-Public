#version 300 es
// (.glsl, not .frag: it is a Hyprland screen shader, not a Qt one — tools/build-shaders.sh skips it)
// HALO 1-bit screen (2026-11-24) — the launcher's Konami code (↑↑↓↓←→←→BA), via Hyprland's screen_shader
// (tools/onebit.sh puts it on and ALWAYS takes it off). Not the old shader's look: two HALO tones and a
// halo — inside a soft circle around the centre the paper is glow (#f4f2ff), outside it is the accent
// peri2 (#8f8cff); the ink is #040406. Ordered 8×8 Bayer dither in 2 px cells.
precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;
out vec4 fragColor;

const vec3 INK = vec3(0.0157, 0.0157, 0.0235);
const vec3 GLOW = vec3(0.9569, 0.9490, 1.0);
const vec3 PERI = vec3(0.5608, 0.5490, 1.0);

float b2(vec2 a) { return 2.0 * a.x + 3.0 * a.y - 4.0 * a.x * a.y; }   // [[0,2],[3,1]]
float bayer8(vec2 p) {
    return (16.0 * b2(mod(p, 2.0)) + 4.0 * b2(mod(floor(p / 2.0), 2.0)) + b2(mod(floor(p / 4.0), 2.0)) + 0.5) / 64.0;
}

void main() {
    vec3 c = texture(tex, v_texcoord).rgb;
    float l = clamp((dot(c, vec3(0.299, 0.587, 0.114)) - 0.06) * 1.3, 0.0, 1.0);
    float t = bayer8(floor(gl_FragCoord.xy / 2.0));
    vec2 q = (v_texcoord - 0.5) * vec2(1.6, 1.0);
    float halo = smoothstep(0.42, 0.30, length(q));
    vec3 paper = mix(PERI, GLOW, step(t, halo));      // the halo edge is dithered too
    fragColor = vec4(l > t ? paper : INK, 1.0);
}
