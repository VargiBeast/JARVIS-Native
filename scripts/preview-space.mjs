// Draws the space with the app's own shader text, for looking at it without a Mac.
// node scripts/preview-space.mjs OUT.png '{"width":1600,"height":900,...}'
import fs from 'node:fs'; import { createRequire } from 'node:module'; import path from 'node:path';
const root = path.resolve(import.meta.dirname, '..'), require = createRequire('/opt/node22/lib/node_modules/');
const { chromium } = require('playwright');
const text = (file, from) => { const s = fs.readFileSync(path.join(root, file), 'utf8'), a = s.indexOf('"""', s.indexOf(from)) + 3; return s.slice(a, s.indexOf('"""', a)); };
const common = s => s.replace(/#include.*|using namespace.*|constexpr sampler.*/g, '').replace(/\bfloat([234])\b/g, 'vec$1').replace(/\bstatic /g, '').replace(/\batan2\b/g, 'atan');
let t = common(text('Sources/JARVISCore/SpaceTracer.swift', 'static let source')).split('struct Page')[0];
t = t.replace(/constant vec4 \*S, /g, '').replace(/constant vec4 \*S\)/g, ')').replace(/\(S, /g, '(').replace(/\(S\)/g, '()').replace(/texture2d<float>/g, 'sampler2D').replace(/(\w+)\.sample\(smp, /g, 'TEX($1, ');
const frag = body => `#version 300 es\nprecision highp float; precision highp int; precision highp sampler2D;\nuniform vec4 S[64]; uniform sampler2D A; uniform sampler2D B; uniform vec4 size; uniform vec2 out_; out vec4 result;\n#define TEX(t, p) texture(t, vec2((p).x, 1.0 - (p).y))\n${t}\nvoid main() { vec2 at = vec2(gl_FragCoord.x, out_.y - gl_FragCoord.y), uv = at / out_; ${body} }`;
const programs = { trace: 'result = trace(uv * S[1].xy);', beams: 'result = beams(A, uv);', join: 'result = join(A, B, uv);', shrink: 'result = shrink(A, uv, size.xy, size.z);', grow: 'result = grow(A, uv, size.xy);', focus: 'result = focus(A, B, uv);', finish: 'result = finish(A, B, uv, at);' };
let d = common(text('Sources/JARVISCore/SpaceScene.swift', 'static let source')).split('fragment vec4')[0];
d = d.replace(/ \[\[.*?\]\]/g, '').replace(/, constant Space &s/g, '').replace(/constant Space &s/g, '').replace(/, constant vec4 \*areas/g, '').replace(/, s\)/g, ')').replace(/vertex Dot/g, 'Dot');
const point = name => `#version 300 es\nprecision highp float; precision highp int;\n${d.replace('struct Dot', 'uniform Space s; uniform vec4 areas[36];\nstruct Dot')}\nout vec4 tint; out float soft; out float far; uniform float gain;\nvoid main() { Dot o = ${name}(uint(gl_VertexID)); gl_Position = o.position; gl_PointSize = o.size; tint = o.tint; soft = o.soft; far = o.far; }`;
const pointFrag = `#version 300 es\nprecision highp float; in vec4 tint; in float soft; in float far; uniform sampler2D A; uniform vec2 out_; uniform float gain; out vec4 result;
void main() { vec2 p = gl_PointCoord * 2.0 - 1.0; float d = dot(p, p); if (d > 1.0) discard; if (texture(A, gl_FragCoord.xy / out_).w < far - 0.02) discard; float shape = soft > 0.5 ? pow(1.0 - d, 3.0) : 1.0 - smoothstep(0.35, 1.0, d); result = vec4(pow(tint.rgb, vec3(2.2)) * tint.a * shape * gain, 0.0); }`;
const o = Object.assign({ width: 1600, height: 900, time: 20, level: 0, work: 0, error: 0, yaw: 0, pitch: 0, distance: 6, target: [0, 0, 0], unit: 0, across: 1.1, down: 1.05, center: null, moons: 3,
  quality: [2, 28, 5, 2], look: [1, 1, 1, 1], post: [1, 1, 1.08, 1.06], lens: [0.5, 0.35, 0.6, 1], surface: [1, 1, 1, 1], stars: 2400, dots: 15000 }, JSON.parse(process.argv[3] || '{}'));
o.unit ||= o.height * 0.118; o.center ||= [o.width / 2, o.height * 0.46];
const places = [[-3.3, -1.35, .4], [-4.4, .25, -.3], [-3.2, 1.85, .5], [3.3, -1.35, .4], [4.4, .25, -.3], [3.2, 1.85, .5]], lights = [[1, .8, .4], [.68, .56, 1], [.46, .92, .72], [.36, .72, 1], [1, .55, .4], [1, .92, .78]], leans = [1.15, .5, 1.35, .9, 1.25, .25];
const { yaw: y, pitch: p } = o, c = Math.cos, n = Math.sin;
if (o.fly !== undefined) { const q = places[o.fly]; o.target = [q[0] * o.across, q[1] * o.down, q[2]]; }
const spheres = []; places.forEach((q, i) => spheres.push([q[0] * o.across, q[1] * o.down, q[2], .42], [...lights[i], i], [leans[i], 1, 0, o.time * .10 + i]));
for (let i = 0; i < o.moons; i++) { const a = i / o.moons * 2 * Math.PI + o.time * .22, m = [[1, .56, .2], [.46, .92, .66], [.36, .76, 1]][i % 3]; spheres.push([places[3][0] * o.across + .86 * c(a), places[3][1] * o.down + .86 * n(a) * .42, places[3][2] + .86 * n(a) * .7, .10], [...m, 6], [.3, [.6, 1, .35][i % 3], i == 2 ? 1 : 0, o.time * .2]); }
const right = [c(y), 0, -n(y)], down = [-n(y) * n(p), c(p), -c(y) * n(p)], forward = [n(y) * c(p), n(p), c(y) * c(p)], rings = [o.time * .122, 1 - o.time * .157, .4 + o.time * .087];
const S = [[o.time, o.level, o.work, o.error], [o.width, o.height, o.unit, spheres.length / 3], [...o.center, o.distance, 6], [...right, o.target[0]], [...down, o.target[1]], [...forward, o.target[2]], [...rings, 1], [1, 0, 0, 2.75], o.quality, o.look, o.post, o.lens, o.surface, ...spheres];
while (S.length < 64) S.push([0, 0, 0, 0]);
const space = { clock: [o.time, o.level, o.surface[2], o.work], screen: [o.width / 2, o.height / 2, ...o.center], lens: [o.unit, 6, o.distance, o.error], right: S[3], down: S[4], forward: S[5], rings: S[6], ball: [1, 0, 0, 0] };
const browser = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
const view = await browser.newPage(); view.on('console', m => console.log(m.text()));
const url = await view.evaluate(({ o, S, space, frags, points, pointFrag }) => {
  const canvas = document.createElement('canvas'); canvas.width = o.width; canvas.height = o.height;
  const g = canvas.getContext('webgl2', { preserveDrawingBuffer: true }); g.getExtension('EXT_color_buffer_float'); g.getExtension('EXT_color_buffer_half_float'); g.getExtension('OES_texture_float_linear'); g.getExtension('EXT_float_blend');
  const make = (v, f) => { const r = g.createProgram(); for (const [k, s] of [[g.VERTEX_SHADER, v], [g.FRAGMENT_SHADER, f]]) { const h = g.createShader(k); g.shaderSource(h, s); g.compileShader(h); if (!g.getShaderParameter(h, g.COMPILE_STATUS)) { const e = g.getShaderInfoLog(h); const l = s.split('\n'); throw new Error(e + '\n' + [...e.matchAll(/0:(\d+)/g)].slice(0, 6).map(m => l[m[1] - 1]).join('\n')); } g.attachShader(r, h); } g.linkProgram(r); if (!g.getProgramParameter(r, g.LINK_STATUS)) throw new Error(g.getProgramInfoLog(r)); return r; };
  const quad = '#version 300 es\nvoid main() { gl_Position = vec4(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0, 0, 1); }';
  const target = (w, h) => { const t = g.createTexture(); g.bindTexture(g.TEXTURE_2D, t); g.texStorage2D(g.TEXTURE_2D, 1, g.RGBA16F, w, h); for (const k of [g.TEXTURE_MIN_FILTER, g.TEXTURE_MAG_FILTER]) g.texParameteri(g.TEXTURE_2D, k, g.LINEAR); for (const k of [g.TEXTURE_WRAP_S, g.TEXTURE_WRAP_T]) g.texParameteri(g.TEXTURE_2D, k, g.CLAMP_TO_EDGE); const f = g.createFramebuffer(); g.bindFramebuffer(g.FRAMEBUFFER, f); g.framebufferTexture2D(g.FRAMEBUFFER, g.COLOR_ATTACHMENT0, g.TEXTURE_2D, t, 0); return { t, f, w, h }; };
  const flat = new Float32Array(S.flat()), list = {}; for (const k in frags) list[k] = make(quad, frags[k]);
  const run = (name, to, a, b, size) => { const r = list[name]; g.useProgram(r); g.bindFramebuffer(g.FRAMEBUFFER, to ? to.f : null); const w = to ? to.w : o.width, h = to ? to.h : o.height; g.viewport(0, 0, w, h); const u = k => g.getUniformLocation(r, k); g.uniform4fv(u('S'), flat); g.uniform2f(u('out_'), w, h); if (size) g.uniform4f(u('size'), ...size); [a, b].forEach((t, i) => { if (t) { g.activeTexture(g.TEXTURE0 + i); g.bindTexture(g.TEXTURE_2D, t.t); g.uniform1i(u('AB'[i]), i); } }); g.drawArrays(g.TRIANGLES, 0, 3); };
  const { width: w, height: h } = o, scene = target(w, h), air = target(w >> 1, h >> 1); let picture = target(w, h); const extra = target(w, h);
  run('trace', scene); run('beams', air, scene); run('join', picture, scene, air);
  g.enable(g.BLEND); g.blendFunc(g.ONE, g.ONE);
  const dots = (name, count, gain) => { if (!count) return; g.enable(g.BLEND); const r = make(points[name], pointFrag); g.useProgram(r); g.bindFramebuffer(g.FRAMEBUFFER, picture.f); g.viewport(0, 0, w, h); for (const k in space) g.uniform4f(g.getUniformLocation(r, 's.' + k), ...space[k]); g.uniform2f(g.getUniformLocation(r, 'out_'), w, h); g.uniform1f(g.getUniformLocation(r, 'gain'), gain); g.activeTexture(g.TEXTURE0); g.bindTexture(g.TEXTURE_2D, scene.t); g.uniform1i(g.getUniformLocation(r, 'A'), 0); g.drawArrays(g.POINTS, name == 'spaceCore' ? 1 : 0, count); g.disable(g.BLEND); };
  dots('spaceCore', o.dots, 0.20);
  g.disable(g.BLEND);
  if (o.lens[2] > 0) { run('focus', extra, picture, scene); picture = extra; }
  dots('spaceStar', o.stars, 1.6);
  const levels = []; let a = picture; for (let i = 0; i < 6; i++) { const b = target(Math.max(1, w >> (i + 1)), Math.max(1, h >> (i + 1))); run('shrink', b, a, null, [1 / a.w, 1 / a.h, i == 0 ? 1 : 0, 0]); levels.push(b); a = b; }
  g.enable(g.BLEND); for (let i = 5; i > 0; i--) run('grow', levels[i - 1], levels[i], null, [1 / levels[i].w, 1 / levels[i].h, 0, 0]); g.disable(g.BLEND);
  run('finish', null, picture, levels[0]); g.finish(); const e = g.getError(); if (e) console.log('gl error', e);
  return canvas.toDataURL('image/png');
}, { o, S, space, frags: Object.fromEntries(Object.entries(programs).map(([k, v]) => [k, frag(v)])), points: { spaceStar: point('spaceStar'), spaceCore: point('spaceCore') }, pointFrag });
fs.writeFileSync(process.argv[2], Buffer.from(url.split(',')[1], 'base64')); await browser.close();
