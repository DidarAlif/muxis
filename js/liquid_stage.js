// MUXIS Unified Liquid Aurora Stage (Raw WebGL, zero external dependencies)
// Faithful vanilla port of Kimi_Agent_3D Interactive UI Redesign StageBackground.tsx
// shared identically across the MUXIS Website and Installable PWA (dark + light modes).
(function () {
  'use strict';

  var VERT = [
    'attribute vec2 aPos;',
    'varying vec2 vUv;',
    'void main() {',
    '  vUv = aPos * 0.5 + 0.5;',
    '  gl_Position = vec4(aPos, 0.0, 1.0);',
    '}'
  ].join('\n');

  var FRAG = [
    'precision highp float;',
    'varying vec2 vUv;',
    'uniform float uTime;',
    'uniform vec2 uRes;',
    'uniform vec2 uMouse;',
    'uniform float uHue;',
    'uniform float uEnergy;',
    'uniform float uLightMode;',
    '',
    'float hash(vec2 p) {',
    '  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);',
    '}',
    'float noise(vec2 p) {',
    '  vec2 i = floor(p);',
    '  vec2 f = fract(p);',
    '  vec2 u = f * f * (3.0 - 2.0 * f);',
    '  return mix(',
    '    mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),',
    '    mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),',
    '    u.y',
    '  );',
    '}',
    'float fbm(vec2 p) {',
    '  float v = 0.0;',
    '  float a = 0.5;',
    '  mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);',
    '  for (int i = 0; i < 5; i++) {',
    '    v += a * noise(p);',
    '    p = rot * p * 2.0 + vec2(3.1, 1.7);',
    '    a *= 0.5;',
    '  }',
    '  return v;',
    '}',
    'vec3 hsl2rgb(vec3 c) {',
    '  vec3 rgb = clamp(abs(mod(c.x * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);',
    '  return c.z + c.y * (rgb - 0.5) * (1.0 - abs(2.0 * c.z - 1.0));',
    '}',
    'void main() {',
    '  vec2 uv = vUv - 0.5;',
    '  float aspect = uRes.x / max(uRes.y, 1.0);',
    '  uv.x *= aspect;',
    '',
    '  vec2 m = uMouse;',
    '  m.x *= aspect;',
    '  float md = length(uv - m);',
    '  float ripple = 0.10 * sin(22.0 * md - uTime * 3.2) * exp(-md * 3.2);',
    '',
    '  vec2 p = uv * 1.55 + ripple;',
    '  float t = uTime * 0.05;',
    '  vec2 q = vec2(fbm(p + t), fbm(p + vec2(5.2, 1.3) - t * 0.7));',
    '  vec2 r = vec2(',
    '    fbm(p + 3.2 * q + vec2(1.7, 9.2) + t * 0.5),',
    '    fbm(p + 3.2 * q + vec2(8.3, 2.8) - t * 0.35)',
    '  );',
    '  float f = fbm(p + 3.4 * r + uEnergy * 0.8 * q);',
    '',
    '  float hue = mod(uHue + (f - 0.5) * 85.0 + ripple * 240.0, 360.0);',
    '  float ligDark = 0.05 + f * 0.17 + uEnergy * 0.10 * f + ripple * 0.34;',
    '  vec3 darkCol = hsl2rgb(vec3(hue / 360.0, 0.64, clamp(ligDark, 0.0, 0.34)));',
    '  float band = smoothstep(0.42, 0.50, f) * smoothstep(0.62, 0.52, f);',
    '  darkCol += hsl2rgb(vec3(mod(hue + 40.0, 360.0) / 360.0, 0.72, 0.52)) * band * 0.14;',
    '  float vig = smoothstep(1.45, 0.30, length(uv));',
    '  darkCol *= mix(0.42, 1.0, vig);',
    '  darkCol += (hash(vUv * uRes + uTime) - 0.5) * 0.022;',
    '',
    '  // Luminous porcelain silk aurora for Light Mode (high contrast for dark ink)',
    '  float ligLight = 0.84 + (1.0 - f) * 0.11 - band * 0.05 + ripple * 0.04;',
    '  vec3 lightCol = hsl2rgb(vec3(hue / 360.0, 0.42, clamp(ligLight, 0.78, 0.96)));',
    '  lightCol += hsl2rgb(vec3(mod(hue + 48.0, 360.0) / 360.0, 0.58, 0.80)) * band * 0.12;',
    '  lightCol += (hash(vUv * uRes + uTime) - 0.5) * 0.012;',
    '',
    '  vec3 col = mix(darkCol, lightCol, uLightMode);',
    '  gl_FragColor = vec4(col, 1.0);',
    '}'
  ].join('\n');

  var HUE_MAP = {
    obsidian_aurora: 155,
    obsidian: 155,
    midnight_sapphire: 230,
    sapphire: 230,
    botanical_jade: 168,
    jade: 168,
    ultraviolet_synth: 288,
    ultraviolet: 288,
    crimson_velvet: 340,
    crimson: 340,
    luminous_aurora: 162
  };

  function readTargetHue() {
    var rootStyle = getComputedStyle(document.documentElement);
    var rawHue = parseFloat(rootStyle.getPropertyValue('--hue'));
    if (isFinite(rawHue)) return rawHue;
    var themeId = document.documentElement.getAttribute('data-theme') || 'obsidian_aurora';
    return HUE_MAP[themeId] != null ? HUE_MAP[themeId] : 155;
  }

  function readLightMode() {
    return document.documentElement.getAttribute('data-color-mode') === 'light' ? 1.0 : 0.0;
  }

  var state = {
    targetEnergy: 0,
    energy: 0,
    hue: 155,
    targetHue: 155,
    lightMode: 0,
    targetLight: 0
  };

  window.__muxisSetStageEnergy = function (val) {
    var n = Number(val);
    if (isFinite(n)) state.targetEnergy = Math.max(0, Math.min(1, n));
  };

  window.__muxisStageRefreshTheme = function () {
    state.targetHue = readTargetHue();
    state.targetLight = readLightMode();
    updatePosterFallback();
  };

  function isOgSkin() {
    return document.documentElement.getAttribute('data-skin') === 'og_skin';
  }

  function updatePosterFallback() {
    var poster = document.getElementById('stage-poster');
    if (!poster) return;
    var h = readTargetHue();
    var isLight = readLightMode() > 0.5;
    if (isOgSkin()) {
      poster.style.opacity = '1';
      if (isLight) {
        poster.style.background =
          'radial-gradient(circle at 16% 14%, rgba(0, 168, 89, 0.16), transparent 46%),' +
          'radial-gradient(circle at 86% 24%, rgba(2, 132, 199, 0.15), transparent 44%),' +
          'radial-gradient(circle at 72% 86%, rgba(124, 58, 237, 0.13), transparent 48%),' +
          'linear-gradient(160deg, #eef7f6 0%, #e6f3f2 100%)';
      } else {
        poster.style.background =
          'radial-gradient(circle at 16% 14%, rgba(0, 255, 136, 0.16), transparent 44%),' +
          'radial-gradient(circle at 86% 24%, rgba(0, 229, 255, 0.13), transparent 42%),' +
          'radial-gradient(circle at 72% 86%, rgba(157, 107, 255, 0.15), transparent 46%),' +
          'linear-gradient(165deg, #0a0f1a 0%, #0f1626 55%, #141d30 100%)';
      }
      return;
    }
    if (isLight) {
      poster.style.background =
        'radial-gradient(110% 85% at 82% -8%, hsla(' + h + ', 68%, 80%, 0.65), transparent 60%),' +
        'radial-gradient(95% 80% at 10% 108%, hsla(' + ((h + 44) % 360) + ', 65%, 82%, 0.55), transparent 58%),' +
        'linear-gradient(160deg, #ecf4f3 0%, #e7eef7 100%)';
    } else {
      poster.style.background =
        'radial-gradient(120% 90% at 80% -10%, hsla(' + h + ', 75%, 24%, 0.58), transparent 60%),' +
        'radial-gradient(95% 80% at 10% 110%, hsla(' + ((h + 42) % 360) + ', 70%, 20%, 0.45), transparent 56%),' +
        'linear-gradient(165deg, var(--bg-deep, #070b09) 0%, var(--bg-secondary, var(--bg-deep-space, #0c1411)) 100%)';
    }
  }

  function compileShader(gl, type, src) {
    var s = gl.createShader(type);
    if (!s) return null;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) {
      gl.deleteShader(s);
      return null;
    }
    return s;
  }

  function mountLiquidStage() {
    if (document.getElementById('muxis-stage-bg')) return;

    // 1. CSS poster layer (always present immediately before WebGL frame 1 & fallback)
    var poster = document.getElementById('stage-poster');
    if (!poster) {
      poster = document.createElement('div');
      poster.id = 'stage-poster';
      poster.setAttribute('aria-hidden', 'true');
      poster.style.cssText =
        'position:fixed;inset:0;z-index:-3;pointer-events:none;transition:opacity 0.9s ease;';
      document.body.insertBefore(poster, document.body.firstChild);
    }
    state.hue = state.targetHue = readTargetHue();
    state.lightMode = state.targetLight = readLightMode();
    updatePosterFallback();

    // 2. WebGL canvas
    var canvas = document.createElement('canvas');
    canvas.id = 'muxis-stage-bg';
    canvas.setAttribute('aria-hidden', 'true');
    canvas.style.cssText =
      'position:fixed;inset:0;width:100vw;height:100vh;z-index:-2;pointer-events:none;display:block;';
    poster.parentNode.insertBefore(canvas, poster.nextSibling);

    var gl = null;
    try {
      gl = canvas.getContext('webgl2', { antialias: false, alpha: false, depth: false, stencil: false, powerPreference: 'high-performance' })
        || canvas.getContext('webgl', { antialias: false, alpha: false, depth: false, stencil: false, powerPreference: 'high-performance' })
        || canvas.getContext('experimental-webgl');
    } catch (_) {
      gl = null;
    }
    if (!gl) {
      canvas.remove();
      return;
    }

    var vs = compileShader(gl, gl.VERTEX_SHADER, VERT);
    var fs = compileShader(gl, gl.FRAGMENT_SHADER, FRAG);
    if (!vs || !fs) {
      canvas.remove();
      return;
    }
    var program = gl.createProgram();
    gl.attachShader(program, vs);
    gl.attachShader(program, fs);
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      canvas.remove();
      return;
    }
    gl.useProgram(program);

    var quad = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, quad);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
    var posLoc = gl.getAttribLocation(program, 'aPos');
    gl.enableVertexAttribArray(posLoc);
    gl.vertexAttribPointer(posLoc, 2, gl.FLOAT, false, 0, 0);

    var uTime = gl.getUniformLocation(program, 'uTime');
    var uRes = gl.getUniformLocation(program, 'uRes');
    var uMouse = gl.getUniformLocation(program, 'uMouse');
    var uHue = gl.getUniformLocation(program, 'uHue');
    var uEnergy = gl.getUniformLocation(program, 'uEnergy');
    var uLightMode = gl.getUniformLocation(program, 'uLightMode');

    var targetMouseX = 0;
    var targetMouseY = 0;
    var mouseX = 0;
    var mouseY = 0;
    var dprCap = /Mobi|Android|iPhone|iPad/i.test(navigator.userAgent || '') ? 1.0 : 1.35;
    var reduceMotion = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    function resize() {
      var dpr = Math.min(window.devicePixelRatio || 1, dprCap);
      var w = Math.max(1, Math.round(window.innerWidth * dpr));
      var h = Math.max(1, Math.round(window.innerHeight * dpr));
      if (canvas.width !== w || canvas.height !== h) {
        canvas.width = w;
        canvas.height = h;
      }
      gl.viewport(0, 0, w, h);
      gl.uniform2f(uRes, window.innerWidth, window.innerHeight);
    }
    resize();
    window.addEventListener('resize', resize, { passive: true });

    window.addEventListener('pointermove', function (e) {
      if (e.pointerType === 'touch') return;
      targetMouseX = e.clientX / Math.max(window.innerWidth, 1) - 0.5;
      targetMouseY = 0.5 - e.clientY / Math.max(window.innerHeight, 1);
    }, { passive: true });

    var obs = new MutationObserver(function () {
      state.targetHue = readTargetHue();
      state.targetLight = readLightMode();
      var og = isOgSkin();
      canvas.style.display = og ? 'none' : 'block';
      updatePosterFallback();
      if (og) {
        running = false;
        cancelAnimationFrame(raf);
      } else {
        poster.style.opacity = '0';
        if (reduceMotion) {
          renderOnce(12);
        } else if (!running && !document.hidden) {
          running = true;
          raf = requestAnimationFrame(frame);
        }
      }
    });
    obs.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme', 'data-color-mode', 'data-skin', 'style']
    });

    var start = performance.now();
    var raf = 0;
    var running = !isOgSkin();
    var firstFrame = true;
    if (isOgSkin()) {
      canvas.style.display = 'none';
      poster.style.opacity = '1';
    }

    function lerpHue(cur, tgt, alpha) {
      var diff = ((tgt - cur + 540) % 360) - 180;
      return (cur + diff * alpha + 360) % 360;
    }

    function renderOnce(elapsedSec) {
      mouseX += (targetMouseX - mouseX) * 0.06;
      mouseY += (targetMouseY - mouseY) * 0.06;
      state.hue = lerpHue(state.hue, state.targetHue, 0.08);
      state.lightMode += (state.targetLight - state.lightMode) * 0.09;
      state.energy += (state.targetEnergy - state.energy) * 0.12;
      state.targetEnergy *= 0.96;

      gl.uniform1f(uTime, elapsedSec);
      gl.uniform2f(uMouse, mouseX, mouseY);
      gl.uniform1f(uHue, state.hue);
      gl.uniform1f(uEnergy, state.energy);
      gl.uniform1f(uLightMode, state.lightMode);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);

      if (firstFrame) {
        firstFrame = false;
        poster.style.opacity = '0';
      }
    }

    function frame() {
      if (!running) return;
      renderOnce((performance.now() - start) / 1000);
      raf = requestAnimationFrame(frame);
    }

    document.addEventListener('visibilitychange', function () {
      if (document.hidden) {
        running = false;
        cancelAnimationFrame(raf);
      } else if (!reduceMotion) {
        running = true;
        raf = requestAnimationFrame(frame);
      }
    });

    if (reduceMotion && !isOgSkin()) {
      renderOnce(12);
    } else if (!isOgSkin()) {
      raf = requestAnimationFrame(frame);
    }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', mountLiquidStage, { once: true });
  } else {
    mountLiquidStage();
  }
})();
