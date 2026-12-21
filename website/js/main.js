// MUXIS by A Leaf ORG: Liquid Audio Web Showcase, Cross-Platform Metrics & Download Tracker

(function () {
  'use strict';

  const GITHUB_REPO = 'DidarAlif/muxis';
  const GITHUB_RELEASE_API = `https://api.github.com/repos/${GITHUB_REPO}/releases/latest`;
  const WORKER_BASE = 'https://muxis-api-worker.a-leaf-org.workers.dev';
  const WORKER_VERSION_API = `${WORKER_BASE}/api/version`;
  const WORKER_LATEST_RELEASE_API = `${WORKER_BASE}/api/public/latest-release`;
  const PUBLIC_STATS_API = `${WORKER_BASE}/api/public/stats`;
  const TRACK_DOWNLOAD_API = `${WORKER_BASE}/api/public/track-download`;
  const TRACK_VISIT_API = `${WORKER_BASE}/api/public/visit`;
  const LOCAL_FALLBACK_JSON = './latest-release.json';
  const RELEASES_PAGE = `https://github.com/${GITHUB_REPO}/releases`;

  // ThemeCatalog Presets mirrored from lib/shared/utils/theme_catalog.dart
  const THEMES = {
    obsidian_aurora: {
      name: 'Prismatic Obsidian',
      hue: 155,
      accent: '#00FF88', accentRgb: '0, 255, 136',
      secondary: '#38BDF8', secondaryRgb: '56, 189, 248',
      tertiary: '#9D6BFF', tertiaryRgb: '157, 107, 255',
      highlight: '#FF4D8D', highlightRgb: '255, 77, 141',
      bgDeep: '#060910', bgSecondary: '#0B111C'
    },
    midnight_sapphire: {
      name: 'Midnight Sapphire',
      hue: 230,
      accent: '#38BDF8', accentRgb: '56, 189, 248',
      secondary: '#22D3EE', secondaryRgb: '34, 211, 238',
      tertiary: '#818CF8', tertiaryRgb: '129, 140, 248',
      highlight: '#60A5FA', highlightRgb: '96, 165, 250',
      bgDeep: '#050B16', bgSecondary: '#091426'
    },
    botanical_jade: {
      name: 'Botanical Leaf',
      hue: 168,
      accent: '#10B981', accentRgb: '16, 185, 129',
      secondary: '#2DD4BF', secondaryRgb: '45, 212, 191',
      tertiary: '#6EE7B7', tertiaryRgb: '110, 231, 183',
      highlight: '#A3E635', highlightRgb: '163, 230, 53',
      bgDeep: '#040F0B', bgSecondary: '#081A14'
    },
    ultraviolet_synth: {
      name: 'Ultraviolet Synth',
      hue: 288,
      accent: '#C084FC', accentRgb: '192, 132, 252',
      secondary: '#22D3EE', secondaryRgb: '34, 211, 238',
      tertiary: '#F472B6', tertiaryRgb: '244, 114, 182',
      highlight: '#E879F9', highlightRgb: '232, 121, 249',
      bgDeep: '#080514', bgSecondary: '#100A24'
    },
    crimson_velvet: {
      name: 'Crimson Velvet',
      hue: 340,
      accent: '#FF4D8D', accentRgb: '255, 77, 141',
      secondary: '#FB7185', secondaryRgb: '251, 113, 133',
      tertiary: '#C084FC', tertiaryRgb: '192, 132, 252',
      highlight: '#F43F5E', highlightRgb: '244, 63, 94',
      bgDeep: '#0F060A', bgSecondary: '#180A11'
    }
  };

  let activeTheme = THEMES.obsidian_aurora;
  let activeEqProfile = [4.5, 4.0, 2.0, -0.5, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0];
  let visualizerPlaying = true;

  const EQ_PROFILES = {
    prismatic: [4.5, 4.0, 2.0, -0.5, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0],
    bass: [7.5, 6.5, 4.5, 1.5, 0.0, 0.0, 1.0, 1.5, 2.0, 2.0],
    vocal: [-1.5, -1.0, 0.5, 2.5, 4.5, 5.5, 4.0, 2.0, 1.0, 0.5],
    edm: [6.0, 5.0, 2.5, -1.0, 0.5, 2.0, 3.5, 4.5, 6.0, 6.5],
    flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  };

  const FALLBACK_ASSETS = {
    'windows-exe': { name: 'Muxis-Windows-x64-Setup.exe', url: `${RELEASES_PAGE}/latest/download/Muxis-Windows-x64-Setup.exe`, size: 13249753 },
    'windows-zip': { name: 'Muxis-Windows-x64.zip', url: `${RELEASES_PAGE}/latest/download/Muxis-Windows-x64.zip`, size: 15693399 },
    'macos-dmg': { name: 'Muxis-macOS-Universal.dmg', url: `${RELEASES_PAGE}/latest/download/Muxis-macOS-Universal.dmg`, size: 25229728 },
    'linux-tar': { name: 'Muxis-Linux-x64.tar.gz', url: `${RELEASES_PAGE}/latest/download/Muxis-Linux-x64.tar.gz`, size: 12972799 },
    'android-apk': { name: 'Muxis-Android.apk', url: `${RELEASES_PAGE}/latest/download/Muxis-Android.apk`, size: 30237000 },
    'android-aab': { name: 'Muxis-Android.aab', url: `${RELEASES_PAGE}/latest/download/Muxis-Android.aab`, size: 31028251 },
    'ios-ipa': { name: 'Muxis-iOS.ipa', url: `${RELEASES_PAGE}/latest/download/Muxis-iOS.ipa`, size: 13174899 },
    'ios-zip': { name: 'Muxis-iOS-Unsigned.zip', url: `${RELEASES_PAGE}/latest/download/Muxis-iOS-Unsigned.zip`, size: 13171251 },
    'checksums': { name: 'checksums-sha256.txt', url: `${RELEASES_PAGE}/latest/download/checksums-sha256.txt`, size: 1464 }
  };

  let currentRelease = {
    version: '1.2.31',
    tag: 'v1.2.31',
    title: 'MUXIS v1.2.31: Prismatic Aura',
    publishedAt: '2026-12-06T15:00:00Z',
    htmlUrl: `${RELEASES_PAGE}/tag/v1.2.31`,
    body: '',
    sourceLabel: 'Synced release manifest',
    assets: Object.assign({}, FALLBACK_ASSETS)
  };

  let latestStatsPayload = null;

  document.addEventListener('DOMContentLoaded', () => {
    initThemeEngine();
    initGlobalPointerCaustic();
    initLiquidSurfaces();
    initSidebarAndMobileDrawer();
    initScrollReveal();
    initShowcaseStage();
    initEqPresetButtons();
    initAudioVisualizers();
    initPlatformDetection();
    initPlatformGuides();
    initLiveReleaseSync();
    initVisitorTelemetry();
    initDownloadClickTracking();
    initEcosystemTelemetry();
    initCommunityReviews();
    initPublicAdSense();
  });

  // =========================================================================
  // 1. Studio Theme Catalog Switcher
  // =========================================================================
  function initThemeEngine() {
    const savedId = safeStorageGet('muxis_web_theme') || 'obsidian_aurora';
    const savedMode = safeStorageGet('muxis_web_color_mode') || 'dark';
    applyColorMode(savedMode, false);
    applyTheme(savedId);

    document.addEventListener('click', (e) => {
      const themeBtn = e.target && e.target.closest ? e.target.closest('[data-theme-pick]') : null;
      if (themeBtn) {
        const id = themeBtn.dataset.themePick;
        applyTheme(id);
        safeStorageSet('muxis_web_theme', id);
        return;
      }
      const modeBtn = e.target && e.target.closest ? e.target.closest('[data-color-mode-toggle]') : null;
      if (modeBtn) {
        const nextMode = document.documentElement.getAttribute('data-color-mode') === 'light' ? 'dark' : 'light';
        applyColorMode(nextMode, true);
        safeStorageSet('muxis_web_color_mode', nextMode);
      }
    });
  }

  function applyColorMode(mode, animateSquash) {
    const cleanMode = mode === 'light' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-color-mode', cleanMode);
    const metaTheme = document.querySelector('meta[name="theme-color"]');
    if (metaTheme) metaTheme.setAttribute('content', cleanMode === 'light' ? '#f2f6fb' : '#060910');
    if (typeof window.__muxisStageRefreshTheme === 'function') window.__muxisStageRefreshTheme();

    document.querySelectorAll('[data-color-mode-toggle]').forEach((btn) => {
      const isLight = cleanMode === 'light';
      btn.setAttribute('aria-pressed', String(isLight));
      btn.style.setProperty('--knob-x', isLight ? '20px' : '0px');
      const lbl = btn.querySelector('[data-mode-label]');
      if (lbl) lbl.textContent = isLight ? 'Light Surface' : 'Obsidian Dark';
      if (animateSquash) {
        btn.classList.remove('is-squashing');
        void btn.offsetWidth;
        btn.classList.add('is-squashing');
        setTimeout(() => btn.classList.remove('is-squashing'), 360);
      }
    });
  }

  function applyTheme(id) {
    const theme = THEMES[id] || THEMES.obsidian_aurora;
    activeTheme = theme;
    const root = document.documentElement.style;
    document.documentElement.setAttribute('data-theme', id);
    root.setProperty('--hue', String(theme.hue || 155));
    root.setProperty('--accent', theme.accent);
    root.setProperty('--accent-rgb', theme.accentRgb);
    root.setProperty('--secondary', theme.secondary);
    root.setProperty('--secondary-rgb', theme.secondaryRgb);
    root.setProperty('--tertiary', theme.tertiary);
    root.setProperty('--tertiary-rgb', theme.tertiaryRgb);
    root.setProperty('--highlight', theme.highlight);
    root.setProperty('--highlight-rgb', theme.highlightRgb);
    if (document.documentElement.getAttribute('data-color-mode') !== 'light') {
      root.setProperty('--bg-deep', theme.bgDeep);
      root.setProperty('--bg-secondary', theme.bgSecondary);
    }
    if (typeof window.__muxisStageRefreshTheme === 'function') window.__muxisStageRefreshTheme();

    document.querySelectorAll('[data-theme-pick]').forEach((btn) => {
      const isCurrent = btn.dataset.themePick === id;
      btn.classList.toggle('active', isCurrent);
      btn.setAttribute('aria-pressed', String(isCurrent));
    });
    document.querySelectorAll('[data-active-theme-name]').forEach((label) => {
      label.textContent = theme.name;
    });
  }

  function safeStorageGet(k) {
    try { return window.localStorage.getItem(k); } catch (_) { return null; }
  }
  function safeStorageSet(k, v) {
    try { window.localStorage.setItem(k, v); } catch (_) {}
  }

  function stripEmDash(str) {
    return String(str || '').replace(/\s*[—–]\s*/g, ': ');
  }

  function formatNumber(n) {
    if (n === null || n === undefined || !Number.isFinite(Number(n))) return '--';
    return Number(n).toLocaleString('en-US');
  }

  // =========================================================================
  // 2. Subtle Pointer Light & Focal Stage Liquid Caustic (Max 2 Canvases)
  // =========================================================================
  function initGlobalPointerCaustic() {
    const halo = document.querySelector('.global-pointer-caustic');
    if (!halo) return;
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;

    let targetX = window.innerWidth * 0.5;
    let targetY = window.innerHeight * 0.25;
    let curX = targetX;
    let curY = targetY;
    let hasMoved = false;

    window.addEventListener('pointermove', (e) => {
      if (e.pointerType === 'touch') return;
      targetX = e.clientX;
      targetY = e.clientY;
      if (!hasMoved) {
        hasMoved = true;
        document.body.classList.add('has-pointer');
        curX = targetX;
        curY = targetY;
        tickHalo();
      }
    }, { passive: true });

    window.addEventListener('pointerleave', () => {
      document.body.classList.remove('has-pointer');
      hasMoved = false;
    });

    function tickHalo() {
      if (!hasMoved) return;
      curX += (targetX - curX) * 0.14;
      curY += (targetY - curY) * 0.14;
      halo.style.transform = `translate3d(${curX.toFixed(1)}px, ${curY.toFixed(1)}px, 0)`;
      requestAnimationFrame(tickHalo);
    }
  }

  function initLiquidSurfaces() {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    // Scoped strictly to focal hero + audio stage (dose cap <= 2 canvases)
    const surfaces = Array.from(document.querySelectorAll('.liquid-focal')).slice(0, 2);
    surfaces.forEach(mountLiquidSurface);
  }

  function mountLiquidSurface(el) {
    if (el.dataset.liquidMounted === '1') return;
    el.dataset.liquidMounted = '1';

    const canvas = document.createElement('canvas');
    canvas.className = 'liquid-fx-canvas';
    canvas.setAttribute('aria-hidden', 'true');
    el.insertBefore(canvas, el.firstChild);
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    let isHovered = false;
    let hoverBlend = 0;
    let hoverX = 0;
    let hoverY = 0;
    let wavePhase = 0;
    let droplets = [];
    let rafId = null;
    let w = 0;
    let h = 0;
    const DROP_DURATION = 780;

    function syncSize() {
      const rect = el.getBoundingClientRect();
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      w = rect.width;
      h = rect.height;
      if (w <= 0 || h <= 0) return;
      if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
        canvas.width = Math.round(w * dpr);
        canvas.height = Math.round(h * dpr);
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      }
    }

    function ensureTick() {
      if (rafId === null) rafId = requestAnimationFrame(render);
    }

    el.addEventListener('pointerenter', (e) => {
      syncSize();
      const rect = el.getBoundingClientRect();
      hoverX = e.clientX - rect.left;
      hoverY = e.clientY - rect.top;
      isHovered = true;
      ensureTick();
    }, { passive: true });

    el.addEventListener('pointermove', (e) => {
      const rect = el.getBoundingClientRect();
      hoverX = e.clientX - rect.left;
      hoverY = e.clientY - rect.top;
      if (!isHovered) {
        isHovered = true;
        syncSize();
      }
      ensureTick();
    }, { passive: true });

    el.addEventListener('pointerleave', () => {
      isHovered = false;
      ensureTick();
    }, { passive: true });

    el.addEventListener('pointerdown', (e) => {
      syncSize();
      const rect = el.getBoundingClientRect();
      droplets.push({ x: e.clientX - rect.left, y: e.clientY - rect.top, startMs: performance.now() });
      if (droplets.length > 4) droplets.shift();
      ensureTick();
    }, { passive: true });

    function render(now) {
      rafId = null;
      syncSize();
      if (w <= 0 || h <= 0) return;

      hoverBlend += isHovered ? Math.min(1 - hoverBlend, 0.14) : -Math.min(hoverBlend, 0.10);
      if (hoverBlend < 0.005 && !isHovered) hoverBlend = 0;
      droplets = droplets.filter((d) => now - d.startMs < DROP_DURATION);

      ctx.clearRect(0, 0, w, h);

      if (hoverBlend > 0.001) {
        const cx = hoverX || w * 0.5;
        const cy = hoverY || h * 0.5;
        const spotRadius = Math.max(w, h) * 0.55;
        const grad = ctx.createRadialGradient(cx, cy, 0, cx, cy, spotRadius);
        grad.addColorStop(0, `rgba(${activeTheme.accentRgb}, ${(0.12 * hoverBlend).toFixed(3)})`);
        grad.addColorStop(0.5, `rgba(${activeTheme.secondaryRgb}, ${(0.05 * hoverBlend).toFixed(3)})`);
        grad.addColorStop(1, 'rgba(0,0,0,0)');
        ctx.fillStyle = grad;
        ctx.fillRect(0, 0, w, h);
      }

      if (droplets.length > 0) {
        const maxR = Math.hypot(w, h) * 0.55;
        droplets.forEach((d) => {
          const rawT = Math.min(1, Math.max(0, (now - d.startMs) / DROP_DURATION));
          for (let ring = 0; ring < 2; ring++) {
            const delay = ring * 0.16;
            if (rawT <= delay) continue;
            const rt = Math.min(1, (rawT - delay) / (1 - delay));
            const r = 6 + maxR * (1 - ring * 0.2) * (1 - Math.pow(1 - rt, 3));
            const alpha = Math.pow(1 - rt, 1.6);
            ctx.beginPath();
            ctx.arc(d.x, d.y, r, 0, Math.PI * 2);
            ctx.strokeStyle = ring === 0
              ? `rgba(${activeTheme.accentRgb}, ${(0.34 * alpha).toFixed(3)})`
              : `rgba(${activeTheme.secondaryRgb}, ${(0.28 * alpha).toFixed(3)})`;
            ctx.lineWidth = Math.max(0.8, 2 - rt);
            ctx.stroke();
          }
        });
      }

      wavePhase = (wavePhase + 0.007) % 1;
      if (hoverBlend > 0.005 || isHovered || droplets.length > 0) {
        rafId = requestAnimationFrame(render);
      }
    }
  }

  // =========================================================================
  // 3. Engine-Inspired Expandable Floating Top-Center Navbar + Micro Motion
  // =========================================================================
  function initSidebarAndMobileDrawer() {
    initFloatingEngineNavbar();
    initTabPillGlide();
    initMagneticAndTilt();
  }

  function initFloatingEngineNavbar() {
    if (document.getElementById('muxis-float-nav')) return;

    const curPath = (window.location.pathname || '/').toLowerCase();
    const isHome = curPath === '/' || curPath.endsWith('/index.html');
    const isDl = curPath.includes('download');
    const isDocs = curPath.includes('documentation');
    const isPriv = curPath.includes('privacy');
    const isTerms = curPath.includes('terms');
    const homePrefix = isHome ? '' : 'index.html';

    const iconHome = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="m3 9 9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>';
    const iconStats = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M3 3v18h18"/><path d="M18 17V9"/><path d="M13 17V5"/><path d="M8 17v-3"/></svg>';
    const iconWave = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M2 10v3"/><path d="M6 6v11"/><path d="M10 3v18"/><path d="M14 8v7"/><path d="M18 5v13"/></svg>';
    const iconArch = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="3" width="7" height="7"/><rect x="14" y="3" width="7" height="7"/><rect x="3" y="14" width="7" height="7"/><rect x="14" y="14" width="7" height="7"/></svg>';
    const iconGuide = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><circle cx="12" cy="12" r="10"/><polygon points="10 8 16 12 10 16 10 8"/></svg>';
    const iconReview = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/></svg>';
    const iconPwa = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="5" y="2" width="14" height="20" rx="2"/><line x1="12" y1="18" x2="12.01" y2="18"/></svg>';
    const iconDl = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>';
    const iconDoc = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>';
    const iconShield = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/></svg>';
    const iconFile = '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg>';
    const iconGh = '<svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor"><path d="M12 .5C5.65.5.5 5.65.5 12c0 5.08 3.29 9.39 7.86 10.91.57.11.78-.25.78-.55 0-.27-.01-1.17-.02-2.12-3.2.7-3.87-1.36-3.87-1.36-.52-1.33-1.28-1.68-1.28-1.68-1.05-.72.08-.7.08-.7 1.16.08 1.77 1.19 1.77 1.19 1.03 1.77 2.7 1.26 3.36.96.1-.75.4-1.26.73-1.55-2.55-.29-5.24-1.28-5.24-5.69 0-1.26.45-2.28 1.19-3.09-.12-.29-.52-1.46.11-3.05 0 0 .97-.31 3.18 1.18a11.1 11.1 0 0 1 5.8 0c2.2-1.49 3.18-1.18 3.18-1.18.63 1.59.23 2.76.11 3.05.74.81 1.19 1.83 1.19 3.09 0 4.42-2.69 5.39-5.26 5.68.42.36.79 1.07.79 2.16 0 1.56-.01 2.82-.01 3.2 0 .31.21.67.79.56A11.51 11.51 0 0 0 23.5 12C23.5 5.65 18.35.5 12 .5Z"/></svg>';

    const linkItem = (href, icon, title, sub, active, extraAttrs = '', badge = '') => `
      <a href="${href}" class="engine-nav-item${active ? ' active' : ''}" ${extraAttrs}>
        <span class="engine-item-icon" aria-hidden="true">${icon}</span>
        <span class="engine-item-copy">
          <strong>${title}</strong>
          <small>${sub}</small>
        </span>
        ${badge ? `<span class="engine-item-badge" ${badge === 'VER' ? 'data-release-tag' : ''}>${badge === 'VER' ? currentRelease.tag : badge}</span>` : ''}
      </a>
    `;

    const scrim = document.createElement('div');
    scrim.id = 'engine-nav-scrim';
    scrim.className = 'engine-nav-scrim';
    scrim.setAttribute('aria-hidden', 'true');

    const navWrap = document.createElement('header');
    navWrap.id = 'muxis-float-nav';
    navWrap.className = 'muxis-float-nav';
    navWrap.innerHTML = `
      <button id="float-nav-trigger" type="button" class="float-nav-trigger" aria-expanded="false" aria-controls="engine-mega-panel" aria-label="Toggle MUXIS Navigation Menu">
        <span class="float-trigger-badge"><img src="assets/muxis_app_icon.png" width="20" height="20" alt=""></span>
        <span class="float-trigger-word">MUXIS</span>
        <span class="float-trigger-dot" aria-hidden="true"></span>
        <svg class="float-trigger-arrow" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polyline points="6 9 12 15 18 9"/></svg>
      </button>

      <nav id="engine-mega-panel" class="engine-mega-panel" aria-label="MUXIS Navigation">
        <div class="engine-mega-head">
          <div class="engine-head-brand">
            <img src="assets/muxis_app_icon.png" width="32" height="32" alt="MUXIS">
            <div>
              <strong>MUXIS</strong>
              <span>LIQUID AUDIO ECOSYSTEM · BY A LEAF ORG</span>
            </div>
          </div>
          <div class="engine-head-tools">
            <span class="status-chip"><span data-release-tag>${currentRelease.tag}</span></span>
            <button type="button" class="squash-mode-btn" data-color-mode-toggle aria-pressed="false" title="Switch Light or Dark surface theme">
              <span class="squash-track"><span class="squash-knob"></span></span>
              <span data-mode-label>Obsidian Dark</span>
            </button>
          </div>
        </div>

        <div class="engine-mobile-actions">
          <a href="app/" rel="nofollow" class="btn btn-glass" data-track-asset="pwa-app" data-track-platform="pwa">Web / iOS PWA</a>
          <a href="download.html" class="btn btn-primary">Download <span data-release-tag>${currentRelease.tag}</span></a>
        </div>

        <div class="engine-mega-body">
          <div class="engine-accordion-section">
            <button type="button" class="engine-col-head" data-acc-toggle aria-expanded="true">
              <span>Discover</span>
              <span aria-hidden="true" style="font-size:10px;opacity:.7;">&#9662;</span>
            </button>
            <div class="engine-link-list">
              ${linkItem('index.html', iconHome, 'Explore', 'Hero showcase & overview', isHome)}
              ${linkItem(`${homePrefix}#ecosystem-metrics`, iconStats, 'Stats & Stars', 'Downloads, devices & GitHub stars', false)}
              ${linkItem(`${homePrefix}#studio-stage`, iconWave, 'Audio Studio', 'Live 10-band spectrum & screens', false)}
              ${linkItem(`${homePrefix}#architecture`, iconArch, 'Architecture', 'WASAPI, WebAudio & Cloud stack', false)}
              ${linkItem(`${homePrefix}#platform-guides`, iconGuide, 'Install & Guide', 'Illustrated walkthroughs for 6 platforms', false)}
              ${linkItem(`${homePrefix}#reviews`, iconReview, 'Reviews', 'Verified user ratings & feedback', false)}
            </div>
          </div>

          <div class="engine-accordion-section">
            <button type="button" class="engine-col-head" data-acc-toggle aria-expanded="true">
              <span>Ecosystem &amp; Docs</span>
              <span aria-hidden="true" style="font-size:10px;opacity:.7;">&#9662;</span>
            </button>
            <div class="engine-link-list">
              ${linkItem('app/', iconPwa, 'Web / iOS PWA', 'Instant browser & Home Screen player', false, 'rel="nofollow" data-track-asset="pwa-app" data-track-platform="pwa"')}
              ${linkItem('download.html', iconDl, 'Download Center', 'Windows, macOS, Linux, Android, iOS', isDl, '', 'VER')}
              ${linkItem('documentation.html', iconDoc, 'Documentation', '10-band DSP, scan & keyboard guide', isDocs)}
              ${linkItem('privacy.html', iconShield, 'Privacy Policy', 'Local audio privacy & telemetry terms', isPriv)}
              ${linkItem('terms.html', iconFile, 'Terms of Service', 'Proprietary freeware license details', isTerms)}
              ${linkItem('https://github.com/DidarAlif/muxis/releases', iconGh, 'GitHub Releases', 'Checksums & release history', false, 'target="_blank" rel="noopener"')}
            </div>
          </div>

          <div class="engine-showcase-strip">
            <a href="app/" rel="nofollow" class="engine-photo-card card-slim" data-track-asset="pwa-app" data-track-platform="pwa">
              <img src="assets/screenshots/pwa_mobile_player.png" width="380" height="720" loading="lazy" alt="MUXIS Mobile & PWA Player">
              <div class="engine-photo-label"><span>Mobile PWA</span><strong>iOS &amp; Android</strong></div>
            </a>
            <a href="${homePrefix}#studio-stage" class="engine-photo-card card-mid">
              <img src="assets/screenshots/audio_studio_dsp.jpg" width="640" height="420" loading="lazy" alt="MUXIS 10-Band DSP Audio Studio">
              <div class="engine-photo-label"><span>10-Band DSP</span><strong>Audio Studio</strong></div>
            </a>
            <a href="download.html" class="engine-photo-card card-wide">
              <img src="assets/screenshots/home.jpg" width="960" height="540" loading="lazy" alt="MUXIS Desktop & Cross-Platform Hub">
              <div class="engine-photo-label"><span>Native Builds</span><strong>5 OS Platforms</strong></div>
            </a>
          </div>
        </div>

        <div class="engine-mega-foot">
          <div class="engine-theme-cluster">
            <span style="font-family:var(--font-mono);font-size:11px;color:var(--text-muted);">THEME STUDIO:</span>
            <span data-active-theme-name style="font-size:12px;font-weight:700;color:var(--secondary);min-width:116px;">Obsidian Aurora</span>
            <div class="theme-swatches">
              <button type="button" class="theme-dot active" data-theme-pick="obsidian_aurora" style="background: linear-gradient(135deg,#00ff88,#38bdf8);" title="Prismatic Obsidian" aria-label="Switch theme to Prismatic Obsidian" aria-pressed="true"></button>
              <button type="button" class="theme-dot" data-theme-pick="midnight_sapphire" style="background: linear-gradient(135deg,#38bdf8,#818cf8);" title="Midnight Sapphire" aria-label="Switch theme to Midnight Sapphire" aria-pressed="false"></button>
              <button type="button" class="theme-dot" data-theme-pick="botanical_jade" style="background: linear-gradient(135deg,#10b981,#2dd4bf);" title="Botanical Leaf" aria-label="Switch theme to Botanical Leaf" aria-pressed="false"></button>
              <button type="button" class="theme-dot" data-theme-pick="ultraviolet_synth" style="background: linear-gradient(135deg,#c084fc,#22d3ee);" title="Ultraviolet Synth" aria-label="Switch theme to Ultraviolet Synth" aria-pressed="false"></button>
              <button type="button" class="theme-dot" data-theme-pick="crimson_velvet" style="background: linear-gradient(135deg,#ff4d8d,#c084fc);" title="Crimson Velvet" aria-label="Switch theme to Crimson Velvet" aria-pressed="false"></button>
            </div>
          </div>
          <div class="engine-ctas">
            <a href="app/" rel="nofollow" class="btn btn-glass" data-track-asset="pwa-app" data-track-platform="pwa">Launch Web PWA</a>
            <a href="download.html" class="btn btn-primary">Download Builds</a>
          </div>
        </div>
      </nav>
    `;

    document.body.insertBefore(navWrap, document.body.firstChild);
    document.body.insertBefore(scrim, navWrap);

    const trigger = document.getElementById('float-nav-trigger');
    const panel = document.getElementById('engine-mega-panel');
    const isLightNow = document.documentElement.getAttribute('data-color-mode') === 'light';
    applyColorMode(isLightNow ? 'light' : 'dark', false);
    applyTheme(activeTheme.id || 'obsidian_aurora');

    const setOpen = (open) => {
      trigger.setAttribute('aria-expanded', String(open));
      panel.classList.toggle('open', open);
      scrim.classList.toggle('open', open);
      scrim.setAttribute('aria-hidden', String(!open));
    };

    trigger.addEventListener('click', () => {
      setOpen(trigger.getAttribute('aria-expanded') !== 'true');
    });
    scrim.addEventListener('click', () => setOpen(false));
    panel.querySelectorAll('a').forEach((link) => {
      link.addEventListener('click', () => setOpen(false));
    });
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && panel.classList.contains('open')) {
        setOpen(false);
        trigger.focus();
      }
    });

    panel.querySelectorAll('[data-acc-toggle]').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (window.innerWidth > 820) return;
        const section = btn.closest('.engine-accordion-section');
        if (!section) return;
        const collapsed = section.classList.toggle('is-collapsed');
        btn.setAttribute('aria-expanded', String(!collapsed));
      });
    });
  }

  function initTabPillGlide() {
    document.querySelectorAll('.stage-tabs, .guide-platform-tabs').forEach((group) => {
      if (group.dataset.glideMounted === '1') return;
      group.dataset.glideMounted = '1';
      group.classList.add('has-glide');

      const pill = document.createElement('span');
      pill.className = 'glide-pill';
      pill.setAttribute('aria-hidden', 'true');
      group.insertBefore(pill, group.firstChild);

      const syncPill = () => {
        const active = group.querySelector('.stage-tab.active') || group.querySelector('.stage-tab');
        if (!active) return;
        pill.style.width = `${active.offsetWidth}px`;
        pill.style.height = `${active.offsetHeight}px`;
        pill.style.transform = `translate3d(${active.offsetLeft}px, ${active.offsetTop}px, 0)`;
      };

      requestAnimationFrame(syncPill);
      group.addEventListener('click', () => requestAnimationFrame(syncPill));
      window.addEventListener('resize', () => requestAnimationFrame(syncPill), { passive: true });
    });
  }

  function initMagneticAndTilt() {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    if (!window.matchMedia('(hover: hover)').matches) return;

    document.querySelectorAll('.btn-primary, .dock-cta').forEach((btn) => {
      btn.addEventListener('pointermove', (e) => {
        const r = btn.getBoundingClientRect();
        const dx = ((e.clientX - r.left) / Math.max(1, r.width) - 0.5) * 6;
        const dy = ((e.clientY - r.top) / Math.max(1, r.height) - 0.5) * 4;
        btn.style.transform = `translate3d(${dx.toFixed(1)}px, ${dy.toFixed(1)}px, 0)`;
      }, { passive: true });
      btn.addEventListener('pointerleave', () => {
        btn.style.transform = '';
      }, { passive: true });
    });

    document.querySelectorAll('.panel-card, .dl-card, .review-card').forEach((card) => {
      card.addEventListener('pointermove', (e) => {
        const r = card.getBoundingClientRect();
        const px = (e.clientX - r.left) / Math.max(1, r.width) - 0.5;
        const py = (e.clientY - r.top) / Math.max(1, r.height) - 0.5;
        card.classList.add('tilt-active');
        card.style.transform = `perspective(900px) rotateX(${(-py * 3.2).toFixed(2)}deg) rotateY(${(px * 3.2).toFixed(2)}deg) translateY(-1px)`;
      }, { passive: true });
      card.addEventListener('pointerleave', () => {
        card.classList.remove('tilt-active');
        card.style.transform = '';
      }, { passive: true });
    });
  }

  function initScrollReveal() {
    const nodes = document.querySelectorAll('.reveal');
    if (!nodes.length) return;
    if (!('IntersectionObserver' in window) || window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
      nodes.forEach((n) => n.classList.add('is-visible'));
      return;
    }
    const obs = new IntersectionObserver((entries) => {
      entries.forEach((e) => {
        if (e.isIntersecting) {
          e.target.classList.add('is-visible');
          obs.unobserve(e.target);
        }
      });
    }, { threshold: 0.08 });
    nodes.forEach((n) => obs.observe(n));
  }

  // =========================================================================
  // 4. Interactive Showcase Stage + Accessible Tablist
  // =========================================================================
  function initShowcaseStage() {
    const tabs = Array.from(document.querySelectorAll('.stage-tab'));
    const slides = Array.from(document.querySelectorAll('.stage-slide'));
    const titleEl = document.getElementById('stage-caption-title');
    const descEl = document.getElementById('stage-caption-desc');
    if (!tabs.length || !slides.length) return;

    const activate = (idx) => {
      const t = tabs[idx];
      const target = t.dataset.target;
      tabs.forEach((b, i) => {
        b.classList.toggle('active', i === idx);
        b.setAttribute('aria-selected', String(i === idx));
      });
      slides.forEach((s) => s.classList.toggle('active', s.dataset.slide === target));
      if (titleEl && t.dataset.title) titleEl.textContent = t.dataset.title;
      if (descEl && t.dataset.desc) descEl.textContent = t.dataset.desc;
    };

    tabs.forEach((tab, idx) => {
      tab.addEventListener('click', () => activate(idx));
      tab.addEventListener('keydown', (e) => {
        if (e.key === 'ArrowRight') {
          const next = (idx + 1) % tabs.length;
          tabs[next].focus();
          activate(next);
        } else if (e.key === 'ArrowLeft') {
          const prev = (idx - 1 + tabs.length) % tabs.length;
          tabs[prev].focus();
          activate(prev);
        }
      });
    });
  }

  function initEqPresetButtons() {
    const pills = document.querySelectorAll('[data-eq-preset]');
    if (!pills.length) return;
    pills.forEach((p) => {
      p.addEventListener('click', () => {
        const key = p.dataset.eqPreset;
        if (EQ_PROFILES[key]) activeEqProfile = EQ_PROFILES[key];
        pills.forEach((b) => {
          const active = b === p;
          b.classList.toggle('active', active);
          b.setAttribute('aria-pressed', String(active));
        });
      });
    });
  }

  function initAudioVisualizers() {
    const studioCanvas = document.getElementById('studio-visualizer-canvas');
    const dockCanvas = document.getElementById('dock-eq-canvas');
    const stageToggleBtn = document.getElementById('visualizer-motion-toggle');
    const dockToggleBtn = document.getElementById('dock-visualizer-toggle');

    if (!studioCanvas && !dockCanvas) return;

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced) visualizerPlaying = false;

    const studioCount = 46;
    const dockCount = 24;
    const sLevels = new Float32Array(studioCount).fill(0.18);
    const sPeaks = new Float32Array(studioCount).fill(0.24);
    const dLevels = new Float32Array(dockCount).fill(0.24);
    let tick = 12;
    let rafHandle = null;

    function syncMotionControls() {
      [stageToggleBtn, dockToggleBtn].forEach((btn) => {
        if (!btn) return;
        btn.setAttribute('aria-pressed', String(!visualizerPlaying));
        if (btn === stageToggleBtn) {
          btn.textContent = visualizerPlaying ? 'Pause Visualizer' : 'Resume Visualizer';
        } else {
          btn.textContent = visualizerPlaying ? 'Pause' : 'Play';
          btn.setAttribute('aria-label', visualizerPlaying ? 'Pause bottom spectrum visualizer' : 'Play bottom spectrum visualizer');
        }
      });
    }

    function drawSpectrum(canvas, count, levels, peaks, showMirror, showPeaks) {
      if (!canvas) return;
      const rect = canvas.getBoundingClientRect();
      if (!rect.width || !rect.height) return;
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      if (canvas.width !== Math.round(rect.width * dpr) || canvas.height !== Math.round(rect.height * dpr)) {
        canvas.width = Math.round(rect.width * dpr);
        canvas.height = Math.round(rect.height * dpr);
      }
      const ctx = canvas.getContext('2d');
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      const w = rect.width;
      const h = rect.height;
      ctx.clearRect(0, 0, w, h);

      const phase = tick * 0.045;
      const kickPulse = 0.55 + 0.45 * Math.pow(Math.max(0, Math.sin(phase * 3.15)), 4);
      if (visualizerPlaying && canvas === studioCanvas && typeof window.__muxisSetStageEnergy === 'function') {
        window.__muxisSetStageEnergy((kickPulse - 0.5) * 0.9);
      }
      const midGroove = 0.55 + 0.45 * Math.sin(phase * 2.25 + 0.7);
      const airPulse = 0.45 + 0.55 * Math.pow(Math.max(0, Math.sin(phase * 5.8 + 1.4)), 2);

      const barGap = w / count;
      const barW = Math.max(3, barGap * 0.62);
      const baseline = showMirror ? h * 0.74 : h * 0.92;
      const maxBarH = showMirror ? h * 0.66 : h * 0.85;

      const grad = ctx.createLinearGradient(0, 0, w, 0);
      grad.addColorStop(0, activeTheme.accent);
      grad.addColorStop(0.55, activeTheme.secondary);
      grad.addColorStop(1, activeTheme.tertiary);

      ctx.fillStyle = grad;

      for (let i = 0; i < count; i++) {
        const u = i / (count - 1);
        const subW = Math.exp(-Math.pow((u - 0.12) / 0.16, 2));
        const midW = Math.exp(-Math.pow((u - 0.45) / 0.28, 2));
        const highW = Math.exp(-Math.pow((u - 0.80) / 0.22, 2));

        const h1 = 0.5 + 0.5 * Math.sin(phase * (2.6 + u * 4.8) + i * 0.41);
        const h2 = 0.5 + 0.5 * Math.cos(phase * (4.1 - u * 2.3) + i * 0.77);
        const h3 = 0.5 + 0.5 * Math.sin(phase * (6.7 + u * 6.2) - i * 0.29);

        const eqIdx = Math.min(9, Math.floor(u * 10));
        const eqBoost = 1 + activeEqProfile[eqIdx] * 0.045;

        const target = Math.min(1, Math.max(0.06,
          ((subW * kickPulse * (0.45 + 0.55 * h1) * 0.95) +
           (midW * midGroove * (0.35 + 0.65 * h2) * 0.86) +
           (highW * airPulse * (0.30 + 0.70 * h3) * 0.72)) * eqBoost
        ));

        if (visualizerPlaying || tick === 12) {
          levels[i] += (target - levels[i]) * 0.26;
          if (levels[i] > peaks[i]) peaks[i] = levels[i];
          else peaks[i] = Math.max(levels[i], peaks[i] - 0.008);
        }

        const barH = levels[i] * maxBarH;
        const x = i * barGap + (barGap - barW) * 0.5;
        const y = baseline - barH;

        ctx.globalAlpha = 0.92;
        ctx.beginPath();
        if (ctx.roundRect) ctx.roundRect(x, y, barW, barH, barW * 0.4);
        else ctx.rect(x, y, barW, barH);
        ctx.fill();

        if (showMirror) {
          ctx.globalAlpha = 0.20;
          ctx.beginPath();
          if (ctx.roundRect) ctx.roundRect(x, baseline + 3, barW, barH * 0.26, barW * 0.35);
          else ctx.rect(x, baseline + 3, barW, barH * 0.26);
          ctx.fill();
        }

        if (showPeaks) {
          ctx.globalAlpha = 0.85;
          const peakY = baseline - peaks[i] * maxBarH - 5;
          ctx.fillRect(x, peakY, barW, 2);
        }
      }
      ctx.globalAlpha = 1;
    }

    function renderFrame() {
      drawSpectrum(studioCanvas, studioCount, sLevels, sPeaks, true, true);
      drawSpectrum(dockCanvas, dockCount, dLevels, new Float32Array(dockCount), false, false);
    }

    function loop() {
      rafHandle = null;
      if (!document.hidden && visualizerPlaying) {
        tick++;
        renderFrame();
        rafHandle = requestAnimationFrame(loop);
      }
    }

    function togglePlay() {
      visualizerPlaying = !visualizerPlaying;
      syncMotionControls();
      renderFrame();
      if (visualizerPlaying && rafHandle === null) {
        rafHandle = requestAnimationFrame(loop);
      }
    }

    if (stageToggleBtn) stageToggleBtn.addEventListener('click', togglePlay);
    if (dockToggleBtn) dockToggleBtn.addEventListener('click', togglePlay);

    document.addEventListener('visibilitychange', () => {
      if (!document.hidden && visualizerPlaying && rafHandle === null) {
        rafHandle = requestAnimationFrame(loop);
      }
    });

    syncMotionControls();
    renderFrame();
    if (visualizerPlaying) rafHandle = requestAnimationFrame(loop);
  }

  // =========================================================================
  // 5. OS Auto-Detection & GitHub Release Sync
  // =========================================================================
  function detectOS() {
    const ua = navigator.userAgent || '';
    const platform = navigator.platform || '';
    const isIpadOS = /Macintosh/i.test(ua) && navigator.maxTouchPoints && navigator.maxTouchPoints > 1;
    if (/iPhone|iPad|iPod/i.test(ua) || isIpadOS) return 'ios';
    if (/Android/i.test(ua)) return 'android';
    if (/Win/i.test(platform) || /Windows/i.test(ua)) return 'windows';
    if (/Mac/i.test(platform) || /Mac OS/i.test(ua)) return 'macos';
    if (/Linux|X11/i.test(platform) || /Linux/i.test(ua)) return 'linux';
    return 'windows';
  }

  function formatBytes(bytes) {
    if (!bytes || bytes <= 0) return '';
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  function formatReleaseDate(iso) {
    if (!iso) return 'Latest Release';
    const d = new Date(iso);
    if (Number.isNaN(d.getTime())) return iso;
    return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
  }

  function initPlatformDetection() {
    const os = detectOS();
    applyPrimaryPlatformCTA(os);
    document.querySelectorAll('[data-platform-card]').forEach((card) => {
      card.classList.toggle('recommended', card.dataset.platformCard === os);
    });
  }

  function applyPrimaryPlatformCTA(os) {
    const primaryBtn = document.getElementById('primary-download-btn');
    const dockBtn = document.getElementById('dock-download-btn');
    const osHint = document.getElementById('detected-os-hint');
    const assets = currentRelease.assets;
    const tag = currentRelease.tag;

    const map = {
      windows: { asset: 'windows-exe', platform: 'windows', label: `Download for Windows (${tag})`, dock: `Windows (${tag})`, href: assets['windows-exe'].url, note: 'Detected Windows 10/11 (x64 Installer, portable .zip also available)' },
      macos: { asset: 'macos-dmg', platform: 'macos', label: `Download macOS Installer (${tag})`, dock: `macOS (${tag})`, href: assets['macos-dmg'].url, note: 'Detected macOS Universal DMG (Apple Silicon & Intel)' },
      linux: { asset: 'linux-tar', platform: 'linux', label: `Download for Linux (${tag})`, dock: `Linux (${tag})`, href: assets['linux-tar'].url, note: 'Detected Linux x86_64 App Bundle (.tar.gz)' },
      android: { asset: 'android-apk', platform: 'android', label: `Download Android APK (${tag})`, dock: `APK (${tag})`, href: assets['android-apk'].url, note: 'Detected Android 6.0+ Universal Signed APK' },
      ios: { asset: 'pwa-app', platform: 'ios', label: 'Open iPhone & iPad Web App', dock: 'iOS Web App', href: 'app/', note: 'Detected iOS: open in Safari and tap Add to Home Screen, or get .ipa on Download page' }
    };

    const sel = map[os] || map.windows;
    if (primaryBtn) {
      const span = primaryBtn.querySelector('[data-cta-label]');
      if (span) span.textContent = sel.label;
      else primaryBtn.textContent = sel.label;
      primaryBtn.href = sel.href;
      primaryBtn.dataset.trackAsset = sel.asset;
      primaryBtn.dataset.trackPlatform = sel.platform;
    }
    if (dockBtn) {
      dockBtn.textContent = sel.dock;
      dockBtn.href = sel.href;
      dockBtn.dataset.trackAsset = sel.asset;
      dockBtn.dataset.trackPlatform = sel.platform;
    }
    if (osHint) osHint.textContent = sel.note;
  }

  function resolveAssetMap(assetList) {
    const result = Object.assign({}, FALLBACK_ASSETS);
    if (!Array.isArray(assetList) || !assetList.length) return result;
    const matchers = [
      ['windows-exe', (n) => /^Muxis-Windows-x64-Setup\.exe$/i.test(n), /setup.*\.exe$/i],
      ['windows-zip', (n) => /^Muxis-Windows-x64\.zip$/i.test(n), /^Muxis-Windows.*\.zip$/i],
      ['macos-dmg', (n) => /^Muxis-macOS-Universal\.dmg$/i.test(n), /^Muxis-macOS.*\.(dmg|zip)$/i],
      ['linux-tar', (n) => /^Muxis-Linux-x64\.tar\.gz$/i.test(n), /^Muxis-Linux.*\.tar\.gz$/i],
      ['android-apk', (n) => /^Muxis-Android\.apk$/i.test(n), /^Muxis-Android.*\.apk$/i],
      ['android-aab', (n) => /^Muxis-Android\.aab$/i.test(n), /^Muxis-Android.*\.aab$/i],
      ['ios-ipa', (n) => /^Muxis-iOS\.ipa$/i.test(n), /^Muxis-iOS.*\.ipa$/i],
      ['ios-zip', (n) => /^Muxis-iOS-Unsigned\.zip$/i.test(n), /^Muxis-iOS-Unsigned.*\.zip$/i],
      ['checksums', (n) => /^checksums-sha256\.txt$/i.test(n), /checksums.*\.txt$/i]
    ];
    matchers.forEach(([key, exactFn, fallbackRegex]) => {
      const found = assetList.find((a) => a && a.name && exactFn(a.name)) ||
        assetList.find((a) => a && a.name && fallbackRegex.test(a.name));
      if (found && found.browser_download_url) {
        result[key] = { name: found.name, url: found.browser_download_url, size: Number(found.size || 0) };
      }
    });
    return result;
  }

  function compareSemverStrings(aRaw, bRaw) {
    const parse = (v) => String(v || '').trim().replace(/^v/i, '').split('+')[0].split('-')[0].split('.').map((n) => parseInt(n, 10) || 0);
    const a = parse(aRaw);
    const b = parse(bRaw);
    const len = Math.max(a.length, b.length, 3);
    for (let i = 0; i < len; i += 1) {
      const d = (a[i] || 0) - (b[i] || 0);
      if (d !== 0) return d;
    }
    return 0;
  }

  async function initLiveReleaseSync() {
    try {
      const localRes = await fetch(LOCAL_FALLBACK_JSON);
      if (localRes.ok) {
        const localData = await localRes.json();
        if (localData && localData.tag_name && compareSemverStrings(localData.tag_name, currentRelease.version) >= 0) {
          applyGitHubPayload(localData, 'Cached Release Manifest');
        }
      }
    } catch (_) {}

    try {
      const edgeRes = await fetch(WORKER_LATEST_RELEASE_API);
      if (edgeRes.ok) {
        const edgeData = await edgeRes.json();
        if (edgeData && edgeData.tag_name && compareSemverStrings(edgeData.tag_name, currentRelease.version) >= 0) {
          applyGitHubPayload(edgeData, 'Live via Cloudflare Edge Release Mirror');
          return;
        }
      }
    } catch (_) {}

    try {
      const ghRes = await fetch(GITHUB_RELEASE_API);
      if (ghRes.ok) {
        const ghData = await ghRes.json();
        if (ghData && ghData.tag_name && compareSemverStrings(ghData.tag_name, currentRelease.version) >= 0) {
          applyGitHubPayload(ghData, 'Live via GitHub Releases');
          return;
        }
      }
    } catch (_) {}

    try {
      const wkRes = await fetch(WORKER_VERSION_API);
      if (wkRes.ok) {
        const wkData = await wkRes.json();
        if (wkData && wkData.latest_version && compareSemverStrings(wkData.latest_version, currentRelease.version) >= 0) {
          applyWorkerPayload(wkData);
        }
      }
    } catch (_) {}
  }

  function applyGitHubPayload(data, sourceLabel) {
    const rawTag = String(data.tag_name || 'v1.2.31');
    const cleanVer = rawTag.replace(/^v/i, '');
    const normalizedTag = rawTag.startsWith('v') ? rawTag : `v${cleanVer}`;
    currentRelease = {
      version: cleanVer,
      tag: normalizedTag,
      title: stripEmDash(data.name || `MUXIS ${normalizedTag}`),
      publishedAt: data.published_at || '',
      htmlUrl: data.html_url || `${RELEASES_PAGE}/tag/${normalizedTag}`,
      body: data.body || '',
      sourceLabel: sourceLabel || 'Live via GitHub Releases',
      assets: resolveAssetMap(data.assets)
    };
    renderReleaseIntoDOM();
  }

  function applyWorkerPayload(wk) {
    const cleanVer = String(wk.latest_version || '1.2.31').replace(/^v/i, '');
    const tag = `v${cleanVer}`;
    const p = wk.platforms || {};
    const assets = Object.assign({}, FALLBACK_ASSETS);
    if (p.windows && (p.windows.setup_url || p.windows.download_url)) {
      const primaryWin = p.windows.setup_url || p.windows.download_url;
      if (/\.exe$/i.test(primaryWin)) assets['windows-exe'].url = primaryWin;
      else assets['windows-zip'].url = primaryWin;
    }
    if (p.windows && p.windows.portable_url) assets['windows-zip'].url = p.windows.portable_url;
    if (p.macos && p.macos.download_url) assets['macos-dmg'].url = p.macos.download_url;
    if (p.linux && p.linux.download_url) assets['linux-tar'].url = p.linux.download_url;
    if (p.android && p.android.download_url) assets['android-apk'].url = p.android.download_url;
    if (p.ios && p.ios.download_url) assets['ios-ipa'].url = p.ios.download_url;
    if (p.ios && p.ios.unsigned_zip_url) assets['ios-zip'].url = p.ios.unsigned_zip_url;
    currentRelease = {
      version: cleanVer,
      tag,
      title: wk.app_name ? `${stripEmDash(wk.app_name)} (${tag})` : `MUXIS ${tag}`,
      publishedAt: wk.release_date || '',
      htmlUrl: `${RELEASES_PAGE}/tag/${tag}`,
      body: Array.isArray(wk.changelog) ? wk.changelog.map((l) => `- ${l}`).join('\n') : '',
      sourceLabel: 'Via Cloudflare Edge Mirror',
      assets
    };
    renderReleaseIntoDOM();
  }

  function renderReleaseIntoDOM() {
    document.querySelectorAll('[data-release-tag]').forEach((el) => { el.textContent = currentRelease.tag; });
    document.querySelectorAll('[data-release-version]').forEach((el) => { el.textContent = currentRelease.version; });
    document.querySelectorAll('[data-release-title]').forEach((el) => { el.textContent = currentRelease.title; });
    document.querySelectorAll('[data-release-date]').forEach((el) => { el.textContent = `Published ${formatReleaseDate(currentRelease.publishedAt)}`; });
    document.querySelectorAll('[data-release-source]').forEach((el) => { el.textContent = currentRelease.sourceLabel; });
    document.querySelectorAll('[data-release-url]').forEach((el) => { el.href = currentRelease.htmlUrl; });

    Object.entries(currentRelease.assets).forEach(([key, asset]) => {
      document.querySelectorAll(`[data-asset-url="${key}"]`).forEach((el) => { el.href = asset.url; });
      document.querySelectorAll(`[data-asset-size="${key}"]`).forEach((el) => {
        const s = formatBytes(asset.size);
        if (s) el.textContent = s;
      });
    });

    const lists = document.querySelectorAll('[data-release-notes]');
    if (lists.length && currentRelease.body) {
      const lines = currentRelease.body
        .split(/\r?\n/)
        .map((l) => l.trim())
        .filter((l) => /^[-*]\s+/.test(l))
        .map((l) => l.replace(/^[-*]\s+/, ''))
        .slice(0, 6);
      if (lines.length) {
        lists.forEach((ul) => {
          ul.innerHTML = '';
          lines.forEach((raw) => {
            const li = document.createElement('li');
            const clean = stripEmDash(raw.replace(/\*\*/g, ''));
            clean.split(/(`[^`]+`)/g).forEach((part) => {
              if (part.startsWith('`') && part.endsWith('`') && part.length > 2) {
                const c = document.createElement('code');
                c.textContent = part.slice(1, -1);
                li.appendChild(c);
              } else {
                li.appendChild(document.createTextNode(part));
              }
            });
            ul.appendChild(li);
          });
        });
      }
    }

    applyPrimaryPlatformCTA(detectOS());
  }

  // =========================================================================
  // 5b. Per-Platform Download, Install & Visual App Navigation Tutorials
  // =========================================================================
  function initPlatformGuides() {
    const container = document.getElementById('guide-panel-container');
    const tabs = document.querySelectorAll('[data-guide-os]');
    if (!container || !tabs.length) return;

    const esc = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');

    const GUIDES = {
      windows: {
        badge: 'WINDOWS 10 & 11 (x64)',
        title: 'Download & Install MUXIS on Windows',
        assetKey: 'windows-exe',
        altAssetKey: 'windows-zip',
        primaryCta: 'Download Windows Setup (.exe)',
        altCta: 'Portable (.zip)',
        heroShot: 'assets/screenshots/home.jpg',
        heroCap: 'Windows native borderless shell with Prismatic Obsidian workspace & C++ WASAPI DSP.',
        steps: [
          'Click <strong>Download Windows Setup (.exe)</strong> (or grab portable <code>Muxis-Windows-x64.zip</code> if you prefer zero installation).',
          'Launch <code>Muxis-Windows-x64-Setup.exe</code>. If Windows SmartScreen appears on unsigned previews, click <strong>More info &rarr; Run anyway</strong>.',
          'Complete the wizard to create desktop &amp; Start Menu shortcuts and optionally associate <code>.flac/.mp3/.wav</code> audio files.',
          'Open MUXIS, allow network access when prompted for streaming hubs, and pin to taskbar for instant launch.'
        ],
        walkthrough: [
          { title: '1. Discover & Stream Platforms', desc: 'Use the crisp left sidebar to switch between Home, Explore Radio, YouTube Music, Spotify Bridge, SoundCloud, and Local Library.', img: 'assets/screenshots/home.jpg' },
          { title: '2. 10-Band Native WASAPI Audio Studio', desc: 'Open Audio Studio from Settings or the Now Playing dock to tune 32Hz-16kHz faders, Bass/Treble, Freeverb Reverb, Pitch & Vocal Cut.', img: 'assets/screenshots/audio_studio_dsp.jpg' },
          { title: '3. Library Scan & Cloud Sync', desc: 'Drag audio folders straight into MUXIS or pick music directories for instant indexing, then sign in with Google/Email for D1 sync.', img: 'assets/screenshots/library.jpg' },
          { title: '4. Minimize to Floating Mini-Player', desc: 'Clicking Minimize (or the Mini-Player toggle) switches into a sleek always-on-top compact dock without blocking your workflow.', img: 'assets/screenshots/mini_player.png', portrait: true }
        ]
      },
      macos: {
        badge: 'MACOS UNIVERSAL (APPLE SILICON + INTEL)',
        title: 'Download & Install MUXIS on macOS',
        assetKey: 'macos-dmg',
        primaryCta: 'Download macOS Universal (.dmg)',
        heroShot: 'assets/screenshots/home.jpg',
        heroCap: 'MUXIS running on macOS Universal (arm64 + x86_64) with translucent Vibrancy workspace.',
        steps: [
          'Download <code>Muxis-macOS-Universal.dmg</code> and double-click it in Finder to mount the disk image.',
          'Drag the <strong>MUXIS</strong> icon into your <strong>Applications</strong> folder.',
          'On first launch, if macOS Gatekeeper warns about an unidentified developer, open <strong>System Settings &rarr; Privacy &amp; Security &rarr; Open Anyway</strong> (or run <code>xattr -cr /Applications/Muxis.app</code> in Terminal).',
          'Sign in via Google or Email in Settings to synchronize playlists and EQ presets across your Mac and iPhone.'
        ],
        walkthrough: [
          { title: '1. Clean Unified Streaming Sidebar', desc: 'Browse trending mixes, global FM radio stations, and linked streaming hubs from one clean desktop shell with zero extra chrome.', img: 'assets/screenshots/home.jpg' },
          { title: '2. Fullscreen Aurora Now Playing Stage', desc: 'Expand the bottom playback bar to reveal the circular spectrum stage, LRCLIB time-synced lyrics, and studio transport dock.', img: 'assets/screenshots/spectrum_stage.jpg' },
          { title: '3. Parametric Equalizer & Speed/Pitch', desc: 'Shape live tracks with presets (Prismatic Neon, Sub-Bass Thump, Vocal Clarity) or craft custom EQ curves.', img: 'assets/screenshots/audio_studio_dsp.jpg' },
          { title: '4. Floating Mini-Player on Minimize', desc: 'Minimize the Mac window to snap cleanly into the compact MUXIS Mini-Player control strip while coding or browsing.', img: 'assets/screenshots/mini_player.png', portrait: true }
        ]
      },
      linux: {
        badge: 'LINUX x86_64 (UBUNTU / FEDORA / ARCH)',
        title: 'Download & Run MUXIS on Linux',
        assetKey: 'linux-tar',
        primaryCta: 'Download Linux Bundle (.tar.gz)',
        heroShot: 'assets/screenshots/spectrum_stage.jpg',
        heroCap: 'MUXIS native GTK3 / PipeWire / PulseAudio Linux desktop stage with Aurora Spectrum.',
        steps: [
          'Ensure GTK3 and audio runtime packages exist: <code>sudo apt install libgtk-3-0 libasound2t64 libpulse0</code> (or distro equivalents).',
          'Download <code>Muxis-Linux-x64.tar.gz</code> and extract it: <code>mkdir -p ~/Apps/muxis &amp;&amp; tar -xzf Muxis-Linux-x64.tar.gz -C ~/Apps/muxis</code>.',
          'Make the binary executable and launch: <code>chmod +x ~/Apps/muxis/muxis &amp;&amp; ~/Apps/muxis/muxis</code>.',
          'Optionally add a <code>~/.local/share/applications/muxis.desktop</code> shortcut using the bundled icon.'
        ],
        walkthrough: [
          { title: '1. Home Hub & Radio Explorer', desc: 'Launch straight into Discover, Trending streams, global Radio-Browser stations, or connected YouTube Music/Spotify libraries.', img: 'assets/screenshots/home.jpg' },
          { title: '2. Recursive Music Folder Library', desc: 'Point MUXIS at <code>~/Music</code> to index lossless FLAC, Opus, OGG, MP3, and WAV collections completely offline.', img: 'assets/screenshots/library.jpg' },
          { title: '3. Aurora Visualizer & Synced Lyrics', desc: 'Toggle between floating circular spectrum bars and clickable synced lyrics inside the expanded player.', img: 'assets/screenshots/spectrum_stage.jpg' },
          { title: '4. Audio Studio DSP Presets', desc: 'Switch presets in real time with stereo metering, Sleep Timer, and D1 account backup across devices.', img: 'assets/screenshots/audio_studio_dsp.jpg' }
        ]
      },
      android: {
        badge: 'ANDROID 8.0+ (.APK RELEASE SIGNED)',
        title: 'Download & Install MUXIS on Android',
        assetKey: 'android-apk',
        altAssetKey: 'android-aab',
        primaryCta: 'Download Android APK (.apk)',
        altCta: 'Play Bundle (.aab)',
        heroShot: 'assets/screenshots/pwa_mobile_player.png',
        heroCap: 'Android / Mobile Aurora Now Playing with orbital spectrum ring, frosted dock & clean foreground UX.',
        mobileHero: true,
        steps: [
          'Tap <strong>Download Android APK (.apk)</strong> from Chrome or your mobile browser to download <code>Muxis-Android.apk</code>.',
          'Open the downloaded file from the notification shade or Files app and enable <strong>Allow from this source</strong> when prompted.',
          'Tap <strong>Install</strong> and grant media/audio storage permission so MUXIS can index songs from Internal Storage &amp; SD cards.',
          'Optional: allow <strong>Display over other apps</strong> in Android Settings so minimizing MUXIS opens the Dynamic Island notch pill (closing it switches to the Notification Bar).'
        ],
        walkthrough: [
          { title: '1. Bottom Navigation & Floating Mini-Player', desc: 'Navigate 5 thumb-friendly tabs (Home, Explore, Search, Library, Settings) while tapping or swiping the floating Mini-Player to skip.', img: 'assets/screenshots/pwa_mobile_home.png', portrait: true },
          { title: '2. Aurora Fullscreen Player & Lyrics', desc: 'Tap the Mini-Player to reveal the orbital harmonic visualizer, gradient prism dock, LRCLIB synced lyrics, and speed/DSP controls.', img: 'assets/screenshots/pwa_mobile_player.png', portrait: true },
          { title: '3. Interactive Up Next Queue', desc: 'Tap the Queue button on the Mini-Player or top bar to reorder tracks up/down, shuffle, remove items, or jump instantly.', img: 'assets/screenshots/pwa_mobile_queue.png', portrait: true },
          { title: '4. Dynamic Island Only on Minimize', desc: 'While inside MUXIS the screen stays distraction-free; minimizing opens the notch Dynamic Island (or Android Notification Bar when dismissed).', img: 'assets/screenshots/audio_studio_dsp.jpg' }
        ]
      },
      ios: {
        badge: 'IPHONE & IPAD (IOS PWA + SIDELOAD .IPA)',
        title: 'Install MUXIS on iPhone & iPad',
        assetKey: 'pwa-app',
        altAssetKey: 'ios-ipa',
        primaryCta: 'Open iPhone PWA App',
        altCta: 'Download Unsigned .IPA',
        isPwaPrimary: true,
        heroShot: 'assets/screenshots/pwa_mobile_player.png',
        heroCap: 'iPhone & iOS Mobile Experience with native Aurora Now Playing parity, Offline IndexedDB & 10-band WebAudio DSP.',
        mobileHero: true,
        steps: [
          '<strong>Recommended (No PC Required):</strong> Open <code>https://muxis.pages.dev/app/</code> in <strong>Safari</strong> on your iPhone or iPad.',
          'Tap Safari&rsquo;s <strong>Share button (&square;&#8593;)</strong> &rarr; scroll down &rarr; tap <strong>Add to Home Screen</strong> &rarr; tap <strong>Add</strong>.',
          'Launch <strong>MUXIS</strong> from your Home Screen icon, sign in with Google or Gmail/Email, and once approved your full player unlocks automatically.',
          '<strong>Sideload Option:</strong> Prefer a native iOS package? Download <code>Muxis-iOS.ipa</code> and install with AltStore, SideStore, or Sideloadly.'
        ],
        walkthrough: [
          { title: '1. Thumb-Ready Mini-Player & Navigation', desc: 'Tap play/next/favorite/queue directly on the floating Mini-Player or swipe horizontally to switch tracks cleanly.', img: 'assets/screenshots/pwa_mobile_home.png', portrait: true },
          { title: '2. Identical Mobile Aurora Player', desc: 'Enjoy the exact circular orbital visualizer, frosted gradient control dock, volume/seek scrubbers, and live synced lyrics.', img: 'assets/screenshots/pwa_mobile_player.png', portrait: true },
          { title: '3. Operable Up Next Queue Manager', desc: 'Open Queue anytime from the Mini-Player or top bar to reorder songs, shuffle up-next, clear, or tap any track.', img: 'assets/screenshots/pwa_mobile_queue.png', portrait: true },
          { title: '4. Offline iPhone Files + 10-Band EQ', desc: 'Import audio from iOS Files into permanent offline IndexedDB storage and sculpt every frequency in the Vintage Studio DSP sheet.', img: 'assets/screenshots/audio_studio_dsp.jpg' }
        ]
      },
      pwa: {
        badge: 'WEB APP (PWA • CHROME / EDGE / SAFARI)',
        title: 'Use & Install MUXIS Web App (PWA)',
        assetKey: 'pwa-app',
        primaryCta: 'Launch MUXIS Web App',
        isPwaPrimary: true,
        heroShot: 'assets/screenshots/pwa_mobile_home.png',
        heroCap: 'Installable MUXIS PWA with Cloudflare D1 account sync, Audius/YouTube/Spotify/SoundCloud hubs & 10-band WebAudio EQ.',
        mobileHero: true,
        steps: [
          'Open <code>https://muxis.pages.dev/app/</code> in Chrome, Microsoft Edge, Brave, or Safari.',
          'Click the <strong>Install MUXIS</strong> icon in the address bar (or browser menu &rarr; <strong>Apps &rarr; Install this site as an app</strong>).',
          'Sign in with Google or Gmail credentials so your favorites, playlists, themes, and streaming links stay synced via Cloudflare D1.',
          'Drop local MP3/FLAC/WAV tracks in Library or link YouTube Music, Spotify, and SoundCloud in Settings.'
        ],
        walkthrough: [
          { title: '1. Clean Stream Hub & Featured Spotlight', desc: 'No cluttered bars while playing: access quick picks, radio modes, local import, and Cloud sync from the Home hub.', img: 'assets/screenshots/pwa_mobile_home.png', portrait: true },
          { title: '2. Fullscreen Aurora Player & Synced Lyrics', desc: 'Switch seamlessly between Orbital Spectrum stage and clickable LRCLIB synced lyrics from the top pill bar.', img: 'assets/screenshots/pwa_mobile_player.png', portrait: true },
          { title: '3. Full Queue Reordering & Controls', desc: 'Reorder tracks up/down, shuffle remaining tracks, remove entries, and monitor live active queue position.', img: 'assets/screenshots/pwa_mobile_queue.png', portrait: true },
          { title: '4. Analog VU & 10-Band Parametric EQ', desc: 'Real-time WebAudio Stereo VU meters, Karaoke center-vocal cut, Spatial Reverb, and Speed/Pitch mastering.', img: 'assets/screenshots/audio_studio_dsp.jpg' }
        ]
      }
    };

    function renderGuide(osKey) {
      const data = GUIDES[osKey] || GUIDES.windows;
      tabs.forEach((t) => {
        const active = t.dataset.guideOs === osKey;
        t.classList.toggle('active', active);
        t.setAttribute('aria-selected', active ? 'true' : 'false');
      });

      const primaryHref = data.isPwaPrimary
        ? 'app/'
        : (currentRelease.assets[data.assetKey]?.url || FALLBACK_ASSETS[data.assetKey]?.url || 'download.html');
      const altHref = data.altAssetKey
        ? (currentRelease.assets[data.altAssetKey]?.url || FALLBACK_ASSETS[data.altAssetKey]?.url || 'download.html')
        : '';

      container.innerHTML = `
        <div class="guide-top-grid">
          <div class="guide-install-card">
            <span class="guide-kicker">${esc(data.badge)}</span>
            <h3>${esc(data.title)}</h3>
            <ol class="guide-install-steps">
              ${data.steps.map((s) => `<li><div>${s}</div></li>`).join('')}
            </ol>
            <div class="guide-cta-row">
              <a href="${esc(primaryHref)}" class="btn btn-primary" ${data.isPwaPrimary ? 'rel="nofollow"' : ''} data-track-asset="${esc(data.assetKey)}" data-track-platform="${esc(osKey)}">${esc(data.primaryCta)}</a>
              ${data.altCta && altHref ? `<a href="${esc(altHref)}" class="btn btn-glass" data-track-asset="${esc(data.altAssetKey)}" data-track-platform="${esc(osKey)}">${esc(data.altCta)}</a>` : ''}
            </div>
          </div>
          <div class="guide-preview-card">
            <div class="guide-hero-shot ${data.mobileHero ? 'is-mobile-frame' : ''}">
              <img src="${esc(data.heroShot)}" alt="${esc(data.title)}" loading="lazy">
            </div>
            <p style="font-size:13px;color:var(--text-secondary);margin:0;">${esc(data.heroCap)}</p>
          </div>
        </div>
        <div class="guide-nav-heading">
          <h3>How to Navigate MUXIS on ${esc(data.badge.split('(')[0].trim())}</h3>
          <span>Step-by-step screenshots</span>
        </div>
        <div class="guide-walkthrough-grid">
          ${data.walkthrough.map((w) => `
            <article class="guide-shot-card">
              <div class="guide-shot-frame ${w.portrait ? 'is-portrait' : ''}">
                <img src="${esc(w.img)}" alt="${esc(w.title)}" loading="lazy">
              </div>
              <div class="guide-shot-body">
                <strong>${esc(w.title)}</strong>
                <p>${esc(w.desc)}</p>
              </div>
            </article>
          `).join('')}
        </div>
      `;
    }

    tabs.forEach((btn) => {
      btn.addEventListener('click', () => renderGuide(btn.dataset.guideOs));
    });

    const detected = detectOS();
    const initialOs = GUIDES[detected] ? detected : 'windows';
    renderGuide(initialOs);
  }

  // =========================================================================
  // 6. Visitor Presence Ping & Download Event Tracking (Cloudflare D1)
  // =========================================================================
  function getOrCreateVisitorId() {
    let cid = safeStorageGet('muxis_visitor_cid');
    if (!cid || cid.length < 8) {
      cid = (window.crypto && crypto.randomUUID)
        ? crypto.randomUUID()
        : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
      safeStorageSet('muxis_visitor_cid', cid);
    }
    return cid;
  }

  function initVisitorTelemetry() {
    const path = (window.location.pathname || '/').toLowerCase();
    if (/^\/(admin|auth-confirmed)/.test(path)) return;
    try {
      if (window.MuxisTelemetry && typeof window.MuxisTelemetry.sendTelemetryPing === 'function') {
        window.MuxisTelemetry.sendTelemetryPing(WORKER_BASE, {
          surface: 'website',
          platform: detectOS(),
          version: currentRelease.version
        });
        return;
      }
      if (window.sessionStorage && sessionStorage.getItem('muxis_site_visit_v1')) return;
      fetch(TRACK_VISIT_API, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        keepalive: true,
        body: JSON.stringify({
          client_id: getOrCreateVisitorId(),
          platform: detectOS(),
          surface: 'website',
          version: currentRelease.version
        })
      }).then((res) => {
        if (res.ok && window.sessionStorage) sessionStorage.setItem('muxis_site_visit_v1', '1');
      }).catch(() => {});
    } catch (_) {}
  }

  function inferAssetTrackingMeta(el) {
    const assetKey = el.dataset.trackAsset || el.dataset.assetUrl || '';
    const explicitPlat = el.dataset.trackPlatform || '';
    if (explicitPlat) return { assetKey: assetKey || `${explicitPlat}-asset`, platform: explicitPlat };
    if (assetKey.startsWith('windows')) return { assetKey, platform: 'windows' };
    if (assetKey.startsWith('android')) return { assetKey, platform: 'android' };
    if (assetKey.startsWith('ios')) return { assetKey, platform: 'ios' };
    if (assetKey.startsWith('macos')) return { assetKey, platform: 'macos' };
    if (assetKey.startsWith('linux')) return { assetKey, platform: 'linux' };
    if (assetKey === 'pwa-app') return { assetKey: 'pwa-app', platform: 'pwa' };
    return { assetKey: assetKey || 'detected-os', platform: detectOS() };
  }

  function initDownloadClickTracking() {
    document.addEventListener('click', (e) => {
      const link = e.target && e.target.closest ? e.target.closest('a[data-asset-url], a[data-track-asset], a[data-track-platform], #primary-download-btn, #dock-download-btn') : null;
      if (!link) return;
      const meta = inferAssetTrackingMeta(link);
      if (meta.assetKey === 'checksums') return;

      const payload = JSON.stringify({
        asset_key: meta.assetKey,
        platform: meta.platform,
        version: currentRelease.version,
        page_path: window.location.pathname || '/'
      });

      fetch(TRACK_DOWNLOAD_API, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        keepalive: true,
        body: payload
      })
        .then((r) => (r.ok ? r.json() : null))
        .then((d) => {
          if (d && d.websiteDownloads && latestStatsPayload) {
            latestStatsPayload.websiteDownloads = d.websiteDownloads;
            renderEcosystemStats(latestStatsPayload);
          }
        })
        .catch(() => {});
    });
  }

  // =========================================================================
  // 7. Live GitHub Stars, Downloads & Cross-Platform Users Showcase
  // =========================================================================
  function initEcosystemTelemetry() {
    const hasStatTargets = document.querySelector('[data-stat], #platform-metrics-rows');
    if (!hasStatTargets) return;

    const refreshBtn = document.getElementById('stats-refresh-btn');
    const retryBtn = document.getElementById('stats-retry-btn');

    async function fetchAndRender(forceRefresh) {
      setStatsUiState('loading');
      if (refreshBtn) {
        refreshBtn.disabled = true;
        refreshBtn.textContent = 'Refreshing...';
      }
      try {
        const endpoint = forceRefresh ? `${PUBLIC_STATS_API}?refresh=1` : PUBLIC_STATS_API;
        const res = await fetch(endpoint, { cache: 'no-store' });
        if (!res.ok) throw new Error(`Telemetry API returned HTTP ${res.status}`);
        const data = await res.json();
        if (!data || !data.ok) throw new Error('Malformed stats response');
        latestStatsPayload = data;
        renderEcosystemStats(data);
        setStatsUiState('ready');
      } catch (err) {
        setStatsUiState('error', err instanceof Error ? err.message : 'Unable to reach statistics worker');
      } finally {
        if (refreshBtn) {
          refreshBtn.disabled = false;
          refreshBtn.textContent = 'Refresh Live Counts';
        }
      }
    }

    if (refreshBtn) refreshBtn.addEventListener('click', () => fetchAndRender(true));
    if (retryBtn) retryBtn.addEventListener('click', () => fetchAndRender(true));

    fetchAndRender(false);
  }

  function setStatsUiState(state, errorMessage) {
    const loadingBox = document.getElementById('stats-loading-banner');
    const errorBox = document.getElementById('stats-error-banner');
    const errorMsgEl = document.getElementById('stats-error-msg');
    const matrixEl = document.getElementById('platform-metrics-rows');

    if (loadingBox) loadingBox.style.display = state === 'loading' ? 'flex' : 'none';
    if (errorBox) errorBox.style.display = state === 'error' ? 'flex' : 'none';
    if (errorMsgEl && errorMessage) errorMsgEl.textContent = `${errorMessage}. Verify network access or retry.`;
    if (matrixEl && state === 'error' && !latestStatsPayload) matrixEl.style.display = 'none';
    else if (matrixEl) matrixEl.style.display = 'flex';
  }

  function setTextForStat(key, value) {
    document.querySelectorAll(`[data-stat="${key}"]`).forEach((el) => {
      el.textContent = value;
    });
  }

  function renderEcosystemStats(data) {
    const gh = data.github || {};
    const wd = data.websiteDownloads || { totalClicks: 0, byPlatform: {}, byAsset: {} };
    const users = data.users || {
      cloudAccounts: 0,
      syncedDevicesTotal: 0,
      syncedByPlatform: {},
      siteVisitorsTotal: 0,
      pwaVisitorsTotal: 0,
      visitorsByPlatform: {}
    };

    const ghStars = gh.stars;
    const ghForks = gh.forks;
    const ghReleases = gh.releasesCount;
    const ghDownloadsTotal = gh.releaseDownloadsTotal;
    const siteClicksTotal = Number(wd.totalClicks || 0);
    const cloudUsers = Number(users.cloudAccounts || 0);
    const syncedDevices = Number(users.syncedDevicesTotal || 0);
    const uniqueVisitors = Number(users.siteVisitorsTotal || 0);

    setTextForStat('github-stars', formatNumber(ghStars));
    setTextForStat('github-forks', formatNumber(ghForks));
    setTextForStat('github-releases', formatNumber(ghReleases));
    setTextForStat('downloads-total', formatNumber(ghDownloadsTotal));
    setTextForStat('site-clicks-total', formatNumber(siteClicksTotal));
    setTextForStat('cloud-users', formatNumber(cloudUsers));
    setTextForStat('synced-devices', formatNumber(syncedDevices));
    setTextForStat('site-visitors', formatNumber(uniqueVisitors));
    setTextForStat('pwa-visitors', formatNumber(Number(users.pwaVisitorsTotal || 0)));

    const sourceStatus = gh.error
      ? 'Cloudflare D1 live; GitHub snapshot temporarily cached'
      : (gh.fetchedAt
        ? `GitHub API + Cloudflare D1 synced ${formatReleaseDate(gh.fetchedAt)}`
        : 'GitHub API + Cloudflare D1 live');
    setTextForStat('source-status', sourceStatus);

    const rowsContainer = document.getElementById('platform-metrics-rows');
    if (rowsContainer) {
      const metaList = [
        { key: 'windows', label: 'Windows x64', assetKey: 'windows-exe', actionText: '.exe' },
        { key: 'android', label: 'Android', assetKey: 'android-apk', actionText: '.apk' },
        { key: 'ios', label: 'iPhone & iPad', assetKey: 'ios-ipa', actionText: '.ipa' },
        { key: 'macos', label: 'macOS Universal', assetKey: 'macos-dmg', actionText: '.dmg' },
        { key: 'linux', label: 'Linux x86_64', assetKey: 'linux-tar', actionText: '.tar.gz' }
      ];

      const rowsData = Array.isArray(data.platforms) && data.platforms.length
        ? data.platforms
        : metaList.map((m) => ({
            platform: m.key,
            githubDownloads: gh.releaseDownloadsByPlatform ? gh.releaseDownloadsByPlatform[m.key] : 0,
            websiteClicks: wd.byPlatform ? (wd.byPlatform[m.key] || 0) : 0,
            syncedDevices: users.syncedByPlatform && users.syncedByPlatform[m.key] ? users.syncedByPlatform[m.key].devices : 0,
            uniqueVisitors: users.visitorsByPlatform && users.visitorsByPlatform[m.key] ? users.visitorsByPlatform[m.key].uniqueVisitors : 0
          }));

      const maxDownloads = Math.max(1, ...rowsData.map((r) => Number(r.githubDownloads || 0)));
      rowsContainer.innerHTML = '';

      metaList.forEach((meta) => {
        const entry = rowsData.find((r) => r.platform === meta.key) || {};
        const ghDl = Number(entry.githubDownloads || 0);
        const siteClicks = Number(entry.websiteClicks || 0);
        const devCount = Number(entry.syncedDevices || 0);
        const visCount = Number(entry.uniqueVisitors || 0);
        const pct = Math.max(4, Math.round((ghDl / maxDownloads) * 100));

        const row = document.createElement('div');
        row.className = 'platform-stat-row';

        const nameCol = document.createElement('div');
        nameCol.className = 'plat-name-col';
        const strong = document.createElement('strong');
        strong.textContent = meta.label;
        const sub = document.createElement('span');
        sub.textContent = `${formatNumber(devCount)} synced ${devCount === 1 ? 'device' : 'devices'} · ${formatNumber(visCount)} web ${visCount === 1 ? 'visitor' : 'visitors'}`;
        nameCol.appendChild(strong);
        nameCol.appendChild(sub);

        const barCol = document.createElement('div');
        barCol.className = 'plat-bar-col';
        const barTrack = document.createElement('div');
        barTrack.className = 'plat-bar-track';
        const barFill = document.createElement('div');
        barFill.className = 'plat-bar-fill';
        barFill.style.width = `${pct}%`;
        barTrack.appendChild(barFill);

        const barNumbers = document.createElement('div');
        barNumbers.className = 'plat-bar-numbers';
        const dlText = document.createElement('span');
        dlText.textContent = `${formatNumber(ghDl)} GitHub downloads`;
        const clickText = document.createElement('span');
        clickText.textContent = `${formatNumber(siteClicks)} site ${siteClicks === 1 ? 'click' : 'clicks'}`;
        barNumbers.appendChild(dlText);
        barNumbers.appendChild(clickText);

        barCol.appendChild(barTrack);
        barCol.appendChild(barNumbers);

        const actionLink = document.createElement('a');
        actionLink.className = 'plat-dl-link';
        actionLink.dataset.assetUrl = meta.assetKey;
        actionLink.dataset.trackPlatform = meta.key;
        const assetInfo = currentRelease.assets[meta.assetKey] || FALLBACK_ASSETS[meta.assetKey];
        actionLink.href = assetInfo ? assetInfo.url : 'download.html';
        actionLink.textContent = `Get ${meta.actionText}`;
        actionLink.setAttribute('aria-label', `Download ${meta.label} (${meta.actionText})`);

        row.appendChild(nameCol);
        row.appendChild(barCol);
        row.appendChild(actionLink);
        rowsContainer.appendChild(row);
      });

      // Add explicit Web / iOS PWA row tracked in D1 (user_devices + website_visitors surface='pwa')
      const pwaDevices = users.syncedByPlatform && users.syncedByPlatform.pwa ? Number(users.syncedByPlatform.pwa.devices || 0) : 0;
      const pwaVisitors = Number(users.pwaVisitorsTotal || 0);
      const pwaRow = document.createElement('div');
      pwaRow.className = 'platform-stat-row is-pwa';

      const pwaName = document.createElement('div');
      pwaName.className = 'plat-name-col';
      const pwaStrong = document.createElement('strong');
      pwaStrong.textContent = 'Web & iOS PWA (/app)';
      const pwaSub = document.createElement('span');
      pwaSub.textContent = `${formatNumber(pwaDevices)} synced ${pwaDevices === 1 ? 'session' : 'sessions'} · ${formatNumber(pwaVisitors)} PWA ${pwaVisitors === 1 ? 'visitor' : 'visitors'}`;
      pwaName.appendChild(pwaStrong);
      pwaName.appendChild(pwaSub);

      const pwaMid = document.createElement('div');
      pwaMid.className = 'plat-bar-col';
      const pwaNote = document.createElement('div');
      pwaNote.className = 'plat-bar-numbers';
      const noteSpan = document.createElement('span');
      noteSpan.textContent = 'Zero-install browser & iOS Home Screen player';
      const pwaClicks = Number((wd.byPlatform && wd.byPlatform.pwa) || 0);
      const clickSpan = document.createElement('span');
      clickSpan.textContent = `${formatNumber(pwaClicks)} web launches`;
      pwaNote.appendChild(noteSpan);
      pwaNote.appendChild(clickSpan);
      pwaMid.appendChild(pwaNote);

      const pwaLink = document.createElement('a');
      pwaLink.className = 'plat-dl-link';
      pwaLink.href = 'app/';
      pwaLink.rel = 'nofollow';
      pwaLink.dataset.trackAsset = 'pwa-app';
      pwaLink.dataset.trackPlatform = 'pwa';
      pwaLink.textContent = 'Launch';
      pwaLink.setAttribute('aria-label', 'Launch MUXIS Web and iOS PWA');

      pwaRow.appendChild(pwaName);
      pwaRow.appendChild(pwaMid);
      pwaRow.appendChild(pwaLink);
      rowsContainer.appendChild(pwaRow);
    }

    // Also update per-platform download cards on download.html if present
    (['windows', 'android', 'ios', 'macos', 'linux']).forEach((plat) => {
      const ghPlat = gh.releaseDownloadsByPlatform ? Number(gh.releaseDownloadsByPlatform[plat] || 0) : null;
      const sitePlat = wd.byPlatform ? Number(wd.byPlatform[plat] || 0) : 0;
      document.querySelectorAll(`[data-plat-stat="${plat}"]`).forEach((el) => {
        if (ghPlat !== null) {
          el.textContent = `${formatNumber(ghPlat)} GitHub downloads · ${formatNumber(sitePlat)} site clicks`;
        } else {
          el.textContent = `${formatNumber(sitePlat)} site clicks recorded`;
        }
      });
    });
  }

  // =========================================================================
  // 8. Scoped Google AdSense Loader (Public Informational Pages Only)
  // =========================================================================
  async function initPublicAdSense() {
    const p = (window.location.pathname || '/').toLowerCase();
    if (/^\/(app|admin|auth-confirmed)/.test(p)) return;

    const metaCid = document.querySelector('meta[name="google-adsense-account"]')?.getAttribute('content')?.trim() || '';
    let cfg = { enabled: false, clientId: '', slots: {} };

    try {
      const res = await fetch(`${WORKER_BASE}/api/public/monetization`);
      if (res.ok) {
        const d = await res.json();
        if (d && d.clientId) cfg = d;
      }
    } catch (_) {}

    const clientId = /^ca-pub-\d{10,20}$/.test(cfg.clientId || '')
      ? cfg.clientId
      : (/^ca-pub-\d{10,20}$/.test(metaCid) ? metaCid : '');
    if (!clientId) return;

    if (!document.querySelector('script[data-muxis-adsense="1"]')) {
      const s = document.createElement('script');
      s.async = true;
      s.crossOrigin = 'anonymous';
      s.dataset.muxisAdsense = '1';
      s.src = `https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=${encodeURIComponent(clientId)}`;
      document.head.appendChild(s);
    }

    const containers = document.querySelectorAll('[data-ad-placement]');
    containers.forEach((box) => {
      const placement = box.dataset.adPlacement || '';
      const slotId = (cfg.slots && cfg.slots[placement]) || box.dataset.adSlot || '';
      if (!/^\d{6,20}$/.test(slotId)) return;

      box.innerHTML = `<span class="muxis-ad-label">Advertisement · Supports Free MUXIS</span><ins class="adsbygoogle" style="display:block" data-ad-client="${clientId}" data-ad-slot="${slotId}" data-ad-format="auto" data-full-width-responsive="true"></ins>`;
      box.style.display = 'block';
      try {
        (window.adsbygoogle = window.adsbygoogle || []).push({});
      } catch (_) {}
    });
  }

  // =========================================================================
  // 9. Community Reviews (Cloudflare D1, 1 IP = 1 Editable Review)
  // =========================================================================
  function initCommunityReviews() {
    const section = document.getElementById('reviews');
    if (!section) return;

    const REVIEWS_API = `${WORKER_BASE}/api/reviews`;
    const PREVIEW_LIMIT = 3;

    const collapsibleBody = document.getElementById('reviews-collapsible-body');
    const collapseBtn = document.getElementById('reviews-collapse-btn');
    const avgStarsEl = document.getElementById('reviews-avg-stars');
    const avgScoreEl = document.getElementById('reviews-avg-score');
    const totalCountEl = document.getElementById('reviews-total-count');

    const composerToggle = document.getElementById('review-composer-toggle');
    const formEl = document.getElementById('review-form-body');
    const modeChipEl = document.getElementById('review-mode-chip');
    const formHeadingEl = document.getElementById('review-form-heading');
    const nameInput = document.getElementById('review-name');
    const roleSelect = document.getElementById('review-role');
    const commentInput = document.getElementById('review-comment');
    const charCountEl = document.getElementById('review-char-count');
    const statusEl = document.getElementById('review-status-msg');
    const submitBtn = document.getElementById('review-submit-btn');
    const starBtns = Array.from(document.querySelectorAll('#review-stars-input .star-btn'));

    const listContainer = document.getElementById('reviews-list-container');
    const expandRow = document.getElementById('reviews-expand-row');
    const expandToggleBtn = document.getElementById('reviews-expand-toggle');

    let selectedRating = 5;
    let isSectionCollapsed = false;
    let isFormShrunk = false;
    let showAllReviews = false;
    let cachedPayload = { totalCount: 0, averageRating: 0, reviews: [], myReview: null };

    function renderStarButtons(hoverValue) {
      const target = hoverValue || selectedRating;
      starBtns.forEach((btn) => {
        const val = Number(btn.dataset.star || 0);
        const isActive = val <= selectedRating;
        btn.classList.toggle('active', isActive);
        btn.classList.toggle('hovered', Boolean(hoverValue && val <= target));
        btn.setAttribute('aria-checked', String(val === selectedRating));
      });
    }

    starBtns.forEach((btn, idx) => {
      const val = Number(btn.dataset.star || 5);
      btn.addEventListener('click', () => {
        selectedRating = val;
        renderStarButtons(0);
      });
      btn.addEventListener('keydown', (e) => {
        if (e.key === 'ArrowRight' || e.key === 'ArrowUp') {
          e.preventDefault();
          const next = starBtns[Math.min(starBtns.length - 1, idx + 1)];
          selectedRating = Number(next.dataset.star || 5);
          renderStarButtons(0);
          next.focus();
        } else if (e.key === 'ArrowLeft' || e.key === 'ArrowDown') {
          e.preventDefault();
          const prev = starBtns[Math.max(0, idx - 1)];
          selectedRating = Number(prev.dataset.star || 1);
          renderStarButtons(0);
          prev.focus();
        }
      });
      btn.addEventListener('mouseenter', () => renderStarButtons(val));
      btn.addEventListener('mouseleave', () => renderStarButtons(0));
    });

    function updateCharCounter() {
      if (!commentInput || !charCountEl) return;
      charCountEl.textContent = `${commentInput.value.length} / 800`;
    }
    if (commentInput) {
      commentInput.addEventListener('input', updateCharCounter);
    }

    if (collapseBtn && collapsibleBody) {
      collapseBtn.addEventListener('click', () => {
        isSectionCollapsed = !isSectionCollapsed;
        collapsibleBody.classList.toggle('is-collapsed', isSectionCollapsed);
        collapseBtn.setAttribute('aria-expanded', String(!isSectionCollapsed));
        collapseBtn.textContent = isSectionCollapsed ? 'Expand Reviews' : 'Collapse Reviews';
      });
    }

    function setFormShrunk(shrunk) {
      isFormShrunk = shrunk;
      if (formEl) formEl.classList.toggle('is-shrunk', shrunk);
      if (composerToggle) {
        composerToggle.setAttribute('aria-expanded', String(!shrunk));
        composerToggle.textContent = shrunk
          ? (cachedPayload.myReview ? 'Edit Your Review' : 'Write Review')
          : 'Shrink Form';
      }
    }

    if (composerToggle) {
      composerToggle.addEventListener('click', () => setFormShrunk(!isFormShrunk));
    }

    if (expandToggleBtn) {
      expandToggleBtn.addEventListener('click', () => {
        showAllReviews = !showAllReviews;
        renderReviews();
        if (!showAllReviews) {
          section.scrollIntoView({ behavior: 'smooth', block: 'start' });
        }
      });
    }

    function formatStarsText(rating) {
      const n = Math.min(5, Math.max(1, Math.round(Number(rating) || 5)));
      return '\u2605'.repeat(n) + '\u2606'.repeat(5 - n);
    }

    function formatReviewDate(iso) {
      if (!iso) return 'Just now';
      const d = new Date(iso);
      if (Number.isNaN(d.getTime())) return 'Recent';
      return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
    }

    function applyFormState(myReview) {
      if (myReview) {
        if (modeChipEl) modeChipEl.textContent = 'Submitted on Your IP (Editable)';
        if (formHeadingEl) formHeadingEl.textContent = 'Edit Your Review';
        if (submitBtn) submitBtn.textContent = 'Update & Resubmit Review';
        if (nameInput && !nameInput.value.trim()) nameInput.value = myReview.reviewer_name || '';
        if (roleSelect && myReview.reviewer_role) {
          const exists = Array.from(roleSelect.options).some((o) => o.value === myReview.reviewer_role);
          if (!exists) {
            const opt = document.createElement('option');
            opt.value = myReview.reviewer_role;
            opt.textContent = myReview.reviewer_role;
            roleSelect.appendChild(opt);
          }
          roleSelect.value = myReview.reviewer_role;
        }
        if (commentInput && !commentInput.value.trim()) commentInput.value = myReview.comment || '';
        if (myReview.rating) {
          selectedRating = Number(myReview.rating);
          renderStarButtons(0);
        }
        updateCharCounter();
      } else {
        if (modeChipEl) modeChipEl.textContent = 'One Review Per IP';
        if (formHeadingEl) formHeadingEl.textContent = 'Share Your Experience';
        if (submitBtn) submitBtn.textContent = 'Submit Review';
      }
      if (composerToggle) {
        composerToggle.textContent = isFormShrunk
          ? (myReview ? 'Edit Your Review' : 'Write Review')
          : 'Shrink Form';
      }
    }

    function openEditorForMyReview(review) {
      if (isSectionCollapsed && collapseBtn) collapseBtn.click();
      setFormShrunk(false);
      if (review) {
        if (nameInput) nameInput.value = review.reviewer_name || '';
        if (roleSelect && review.reviewer_role) roleSelect.value = review.reviewer_role;
        if (commentInput) commentInput.value = review.comment || '';
        selectedRating = Number(review.rating || 5);
        renderStarButtons(0);
        updateCharCounter();
      }
      if (commentInput) {
        commentInput.scrollIntoView({ behavior: 'smooth', block: 'center' });
        commentInput.focus();
      }
    }

    function renderReviews() {
      const reviews = Array.isArray(cachedPayload.reviews) ? cachedPayload.reviews : [];
      const total = Number(cachedPayload.totalCount || reviews.length || 0);
      const avg = Number(cachedPayload.averageRating || 0);

      if (avgScoreEl) avgScoreEl.textContent = total > 0 ? `${avg.toFixed(1)} / 5.0` : 'No ratings yet';
      if (avgStarsEl) avgStarsEl.textContent = total > 0 ? formatStarsText(Math.round(avg)) : '\u2606\u2606\u2606\u2606\u2606';
      if (totalCountEl) totalCountEl.textContent = `${total} ${total === 1 ? 'Review' : 'Reviews'}`;

      if (!listContainer) return;
      listContainer.innerHTML = '';

      if (reviews.length === 0) {
        const empty = document.createElement('div');
        empty.className = 'panel-card';
        empty.style.gridColumn = '1 / -1';
        const p = document.createElement('p');
        p.textContent = 'No reviews submitted yet. Use the form above to add the first review for your setup.';
        empty.appendChild(p);
        listContainer.appendChild(empty);
        if (expandRow) expandRow.style.display = 'none';
        return;
      }

      const visible = showAllReviews ? reviews : reviews.slice(0, PREVIEW_LIMIT);
      visible.forEach((rev) => {
        const card = document.createElement('article');
        card.className = `review-card panel-card${rev.is_mine ? ' is-mine' : ''}`;

        const top = document.createElement('div');
        top.className = 'review-card-top';

        const left = document.createElement('div');
        const nameEl = document.createElement('div');
        nameEl.className = 'review-author';
        nameEl.textContent = rev.reviewer_name || 'Listener';
        left.appendChild(nameEl);

        const metaRow = document.createElement('div');
        metaRow.className = 'review-meta-row';
        const roleTag = document.createElement('span');
        roleTag.className = 'pill-tag';
        roleTag.textContent = rev.reviewer_role || 'Listener';
        metaRow.appendChild(roleTag);

        if (rev.is_mine) {
          const mineTag = document.createElement('span');
          mineTag.className = 'pill-tag';
          mineTag.style.borderColor = 'rgba(var(--accent-rgb), 0.45)';
          mineTag.style.color = 'var(--accent)';
          mineTag.textContent = 'Your Review';
          metaRow.appendChild(mineTag);
        }
        left.appendChild(metaRow);

        const starsEl = document.createElement('div');
        starsEl.className = 'review-stars-display';
        starsEl.title = `${rev.rating} out of 5 stars`;
        starsEl.textContent = formatStarsText(rev.rating);

        top.appendChild(left);
        top.appendChild(starsEl);
        card.appendChild(top);

        const bodyEl = document.createElement('p');
        bodyEl.className = 'review-comment-text';
        const fullText = rev.comment || '';
        bodyEl.textContent = fullText;
        const isLong = fullText.length > 180 || fullText.split('\n').length > 4;
        if (isLong) bodyEl.classList.add('is-clamped');
        card.appendChild(bodyEl);

        const foot = document.createElement('div');
        foot.className = 'review-card-foot';
        const dateSpan = document.createElement('span');
        dateSpan.textContent = `${formatReviewDate(rev.updated_at || rev.created_at)}${rev.is_edited ? ' (edited)' : ''}`;
        foot.appendChild(dateSpan);

        const actions = document.createElement('span');
        actions.style.display = 'inline-flex';
        actions.style.gap = '10px';
        if (isLong) {
          const moreBtn = document.createElement('button');
          moreBtn.type = 'button';
          moreBtn.className = 'review-inline-btn';
          moreBtn.textContent = 'Read more';
          moreBtn.addEventListener('click', () => {
            const clamped = bodyEl.classList.toggle('is-clamped');
            moreBtn.textContent = clamped ? 'Read more' : 'Show less';
          });
          actions.appendChild(moreBtn);
        }
        if (rev.is_mine) {
          const editBtn = document.createElement('button');
          editBtn.type = 'button';
          editBtn.className = 'review-inline-btn';
          editBtn.textContent = 'Edit';
          editBtn.addEventListener('click', () => openEditorForMyReview(rev));
          actions.appendChild(editBtn);
        }
        foot.appendChild(actions);
        card.appendChild(foot);
        listContainer.appendChild(card);
      });

      if (expandRow && expandToggleBtn) {
        if (reviews.length > PREVIEW_LIMIT) {
          expandRow.style.display = 'flex';
          const hiddenCount = reviews.length - PREVIEW_LIMIT;
          expandToggleBtn.textContent = showAllReviews
            ? `Show Top ${PREVIEW_LIMIT}`
            : `Show All ${reviews.length} Reviews (+${hiddenCount} more)`;
        } else {
          expandRow.style.display = 'none';
        }
      }
    }

    async function loadReviews() {
      try {
        const res = await fetch(REVIEWS_API, { cache: 'no-store' });
        if (!res.ok) throw new Error('Failed to load reviews');
        const data = await res.json();
        cachedPayload = data || { totalCount: 0, averageRating: 0, reviews: [], myReview: null };
        applyFormState(cachedPayload.myReview);
        renderReviews();
      } catch (_) {
        if (listContainer) {
          listContainer.innerHTML = '';
          const fallback = document.createElement('div');
          fallback.className = 'panel-card';
          fallback.style.gridColumn = '1 / -1';
          const p = document.createElement('p');
          p.textContent = 'Unable to load community reviews from MUXIS Cloud right now. Reload the page or try submitting below.';
          fallback.appendChild(p);
          listContainer.appendChild(fallback);
        }
      }
    }

    if (formEl) {
      formEl.addEventListener('submit', async (ev) => {
        ev.preventDefault();
        const reviewerName = (nameInput?.value || '').trim();
        const reviewerRole = (roleSelect?.value || 'Listener').trim();
        const comment = (commentInput?.value || '').trim();

        if (reviewerName.length < 2) {
          if (statusEl) {
            statusEl.className = 'review-status err';
            statusEl.textContent = 'Please enter your name (at least 2 characters).';
          }
          nameInput?.focus();
          return;
        }
        if (comment.length < 5) {
          if (statusEl) {
            statusEl.className = 'review-status err';
            statusEl.textContent = 'Please write at least 5 characters in your review.';
          }
          commentInput?.focus();
          return;
        }

        if (submitBtn) {
          submitBtn.disabled = true;
          submitBtn.textContent = cachedPayload.myReview ? 'Updating...' : 'Submitting...';
        }
        if (statusEl) {
          statusEl.className = 'review-status';
          statusEl.textContent = 'Saving your review to MUXIS Cloud...';
        }

        try {
          const res = await fetch(REVIEWS_API, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              reviewer_name: reviewerName,
              reviewer_role: reviewerRole,
              rating: selectedRating,
              comment
            })
          });
          const data = await res.json();
          if (!res.ok) {
            throw new Error(data.error || 'Could not submit review.');
          }
          cachedPayload = {
            totalCount: data.totalCount ?? 0,
            averageRating: data.averageRating ?? 0,
            reviews: data.reviews || [],
            myReview: data.myReview || data.review || null
          };
          applyFormState(cachedPayload.myReview);
          renderReviews();
          if (statusEl) {
            statusEl.className = 'review-status ok';
            statusEl.textContent = data.action === 'updated'
              ? 'Your review was updated and resubmitted.'
              : 'Your review is live, and you can edit or resubmit it anytime.';
          }
        } catch (err) {
          if (statusEl) {
            statusEl.className = 'review-status err';
            statusEl.textContent = err instanceof Error ? err.message : 'Network error submitting review.';
          }
          applyFormState(cachedPayload.myReview);
        } finally {
          if (submitBtn) submitBtn.disabled = false;
        }
      });
    }

    renderStarButtons(0);
    updateCharCounter();
    loadReviews();
  }
})();
