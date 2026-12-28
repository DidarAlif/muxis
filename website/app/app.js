// MUXIS Installable PWA: Full Android Feature Parity
// Offline Local Library + ID3v2 Tags, Playlists/Albums/Artists, Real 10-Band EQ + Bass/Treble/Preamp,
// WebAudio Vocal Cut & Spatial Reverb, Synced Lyrics, Radio/Search & Cloud Sync

(function () {
  'use strict';

  const WORKER_URL = 'https://muxis-api-worker.a-leaf-org.workers.dev';
  const RADIO_MIRRORS = [
    'https://de1.api.radio-browser.info',
    'https://fr1.api.radio-browser.info',
    'https://at1.api.radio-browser.info'
  ];

  const FEATURED_TRACKS = [
    { id: 'cc-1', title: 'Neon Odyssey', artist: 'Aura Synthesis', album: 'Prismatic Dreams', badge: 'OPEN HI-FI', url: 'https://files.freemusicarchive.org/storage-freemusicarchive-org/music/no_curator/Tours/Enthusiast/Tours_-_01_-_Enthusiast.mp3' },
    { id: 'cc-2', title: 'Obsidian Reflections', artist: 'Kroma Soundworks', album: 'Atmospheres Vol. 1', badge: '320KBPS', url: 'https://files.freemusicarchive.org/storage-freemusicarchive-org/music/ccCommunity/Broke_For_Free/Directionless_EP/Broke_For_Free_-_01_-_Night_Owl.mp3' },
    { id: 'cc-3', title: 'Velvet Aurora', artist: 'Lunar Pulse', album: 'Celestial Echoes', badge: 'HI-FI', url: 'https://files.freemusicarchive.org/storage-freemusicarchive-org/music/WFMU/Lame_Drivers/Frozen_Air/Lame_Drivers_-_01_-_Frozen_Air.mp3' },
    { id: 'cc-4', title: 'Midnight Frequency', artist: 'Subtle Wave', album: 'Deep Space', badge: 'HI-FI', url: 'https://files.freemusicarchive.org/storage-freemusicarchive-org/music/Music_for_Video/Doctor_Turtle/The_Double-Down_Two-Step/Doctor_Turtle_-_01_-_The_Double-Down_Two-Step.mp3' }
  ];

  const EQ_BANDS = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  const EQ_LABELS = ['32Hz', '64Hz', '125', '250', '500', '1kHz', '2kHz', '4kHz', '8kHz', '16k'];
  const EQ_PRESETS = {
    'Flat': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'Prismatic Neon': [4.5, 4.0, 2.0, -0.5, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0],
    'Sub-Bass Thump': [7.5, 6.5, 4.5, 1.5, 0.0, 0.0, 1.0, 1.5, 2.0, 2.0],
    'Vocal Clarity': [-1.5, -1.0, 0.5, 2.5, 4.5, 5.5, 4.0, 2.0, 1.0, 0.5],
    'Electronic & EDM': [6.0, 5.0, 2.5, -1.0, 0.5, 2.0, 3.5, 4.5, 6.0, 6.5],
    'Rock & Metal': [5.0, 3.5, 1.0, -1.5, 0.0, 2.5, 4.5, 5.0, 4.0, 3.0],
    'Jazz & Acoustic': [2.0, 1.5, 1.0, 2.0, 1.5, 1.0, 2.5, 3.0, 2.5, 1.5],
    'Lo-Fi Warmth': [4.0, 4.5, 3.0, 1.5, -0.5, -1.5, -2.0, -3.0, -4.0, -5.0],
    'Custom': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  };

  const THEMES = {
    obsidian_aurora: { hue: 155, accent: '#00FF88', accentRgb: '0, 255, 136', secondary: '#38BDF8', secondaryRgb: '56, 189, 248', tertiary: '#2DD4BF', tertiaryRgb: '45, 212, 191', bgDeep: '#070B09', bgSpace: '#0C1411' },
    midnight_sapphire: { hue: 230, accent: '#38BDF8', accentRgb: '56, 189, 248', secondary: '#818CF8', secondaryRgb: '129, 140, 248', tertiary: '#60A5FA', tertiaryRgb: '96, 165, 250', bgDeep: '#050B16', bgSpace: '#091426' },
    botanical_jade: { hue: 168, accent: '#10B981', accentRgb: '16, 185, 129', secondary: '#2DD4BF', secondaryRgb: '45, 212, 191', tertiary: '#6EE7B7', tertiaryRgb: '110, 231, 183', bgDeep: '#040F0B', bgSpace: '#081A14' },
    crimson_velvet: { hue: 340, accent: '#FF4D8D', accentRgb: '255, 77, 141', secondary: '#C084FC', secondaryRgb: '192, 132, 252', tertiary: '#FB7185', tertiaryRgb: '251, 113, 133', bgDeep: '#0F060A', bgSpace: '#180A11' },
    ultraviolet_synth: { hue: 288, accent: '#C084FC', accentRgb: '192, 132, 252', secondary: '#22D3EE', secondaryRgb: '34, 211, 238', tertiary: '#F472B6', tertiaryRgb: '244, 114, 182', bgDeep: '#080514', bgSpace: '#100A24' }
  };

  // Dual Audio Elements (Local WebAudio DSP Graph + Remote Stream Element)
  const localAudio = new Audio();
  localAudio.preload = 'metadata';
  const streamAudio = new Audio();
  streamAudio.preload = 'metadata';
  let activeAudio = streamAudio;

  // Web Audio DSP Graph Nodes
  let audioCtx = null;
  let preAnalyser = null;
  let eqFilters = [];
  let bassShelf = null;
  let trebleShelf = null;
  let preampGain = null;
  let masterGain = null;
  let dryGain = null;
  let reverbGain = null;
  let reverbConvolver = null;
  let normalMerge = null;
  let normalGain = null;
  let vocalCutGain = null;
  let leftCut = null;
  let rightCut = null;
  let sideWidthGain = null;
  let pitchWorkletNode = null;
  let pitchWorkletReady = false;
  let pitchWorkletAttempted = false;
  let analyser = null;
  let analyserL = null;
  let analyserR = null;

  // Studio Mastering State (loaded/persisted in muxis_pwa_studio_v2)
  const STUDIO_STORAGE_KEY = 'muxis_pwa_studio_v2';
  let eqEnabled = true;
  let eqGains = [...EQ_PRESETS['Prismatic Neon']];
  let activePresetName = 'Prismatic Neon';
  let bassBoost = 0.35; // 0..1
  let trebleBoost = 0.25; // 0..1
  let spatialBoost = 0.30; // 0..1
  let preampDb = 0.0; // -12..+12 dB
  let masterGainDb = 0.0; // -12..+6 dB
  let playbackSpeed = 1.0;
  let pitchSemitones = 0.0;
  let isSlowedReverb = false;
  let slowedDepth = 0.65;
  let isKaraoke = false;
  let vocalAttenuation = 0.85;
  let isReverb = false;
  let reverbMix = 0.35;
  let reverbDecay = 2.5;
  let reverbRoomSize = 0.62;
  let lastImpulseSig = '';
  let customPresets = [];
  let activeAbSlot = 'A';
  let slotASnapshot = null;
  let slotBSnapshot = null;
  let eqUndoStack = [];
  let eqRedoStack = [];
  let gestureCheckpoint = null;
  let clipLatched = false;
  let clipLeftHot = false;
  let clipRightHot = false;
  let liveInputDb = -60.0;
  let liveLeftDb = -60.0;
  let liveRightDb = -60.0;
  let preTimeBuf = null;
  let leftTimeBuf = null;
  let rightTimeBuf = null;
  let fftBinsBuf = null;

  function makeDspSnapshot() {
    return {
      activePresetName,
      eqGains: [...eqGains],
      bassBoost,
      trebleBoost,
      spatialBoost,
      preampDb,
      masterGainDb,
    };
  }

  function applyDspSnapshot(snap, recordUndo = false) {
    if (!snap) return;
    if (recordUndo) pushUndoSnapshot(makeDspSnapshot());
    activePresetName = snap.activePresetName || 'Custom';
    eqGains = Array.isArray(snap.eqGains) && snap.eqGains.length === EQ_BANDS.length
      ? snap.eqGains.map((v) => Math.max(-12, Math.min(12, Number(v) || 0)))
      : [...EQ_PRESETS.Flat];
    bassBoost = Math.max(0, Math.min(1, Number(snap.bassBoost ?? 0)));
    trebleBoost = Math.max(0, Math.min(1, Number(snap.trebleBoost ?? 0)));
    spatialBoost = Math.max(0, Math.min(1, Number(snap.spatialBoost ?? 0.3)));
    preampDb = Math.max(-12, Math.min(12, Number(snap.preampDb ?? 0)));
    masterGainDb = Math.max(-12, Math.min(6, Number(snap.masterGainDb ?? 0)));
    syncStudioUiAll();
    applyDspParameters();
  }

  function pushUndoSnapshot(snap) {
    if (!snap) return;
    const prev = eqUndoStack[eqUndoStack.length - 1];
    if (prev && JSON.stringify(prev) === JSON.stringify(snap)) return;
    eqUndoStack.push(JSON.parse(JSON.stringify(snap)));
    if (eqUndoStack.length > 30) eqUndoStack.shift();
    eqRedoStack = [];
  }

  function beginEqGesture() {
    gestureCheckpoint = makeDspSnapshot();
  }

  function endEqGesture() {
    if (!gestureCheckpoint) return;
    const nowSnap = makeDspSnapshot();
    if (JSON.stringify(gestureCheckpoint) !== JSON.stringify(nowSnap)) {
      pushUndoSnapshot(gestureCheckpoint);
    }
    gestureCheckpoint = null;
    syncStudioActionButtons();
    saveStudioPersistence();
  }

  function saveStudioPersistence() {
    try {
      localStorage.setItem(STUDIO_STORAGE_KEY, JSON.stringify({
        eqEnabled,
        activePresetName,
        eqGains,
        bassBoost,
        trebleBoost,
        spatialBoost,
        preampDb,
        masterGainDb,
        playbackSpeed,
        pitchSemitones,
        isSlowedReverb,
        slowedDepth,
        isKaraoke,
        vocalAttenuation,
        isReverb,
        reverbMix,
        reverbDecay,
        reverbRoomSize,
        customPresets,
        activeAbSlot,
        slotASnapshot,
        slotBSnapshot,
      }));
    } catch (_) {}
  }

  function loadStudioPersistence() {
    const saved = loadJson(STUDIO_STORAGE_KEY, null);
    if (!saved || typeof saved !== 'object') return;
    if (typeof saved.eqEnabled === 'boolean') eqEnabled = saved.eqEnabled;
    if (typeof saved.activePresetName === 'string') activePresetName = saved.activePresetName;
    if (Array.isArray(saved.eqGains) && saved.eqGains.length === EQ_BANDS.length) {
      eqGains = saved.eqGains.map((v) => Math.max(-12, Math.min(12, Number(v) || 0)));
    }
    if (typeof saved.bassBoost === 'number') bassBoost = Math.max(0, Math.min(1, saved.bassBoost));
    if (typeof saved.trebleBoost === 'number') trebleBoost = Math.max(0, Math.min(1, saved.trebleBoost));
    if (typeof saved.spatialBoost === 'number') spatialBoost = Math.max(0, Math.min(1, saved.spatialBoost));
    if (typeof saved.preampDb === 'number') preampDb = Math.max(-12, Math.min(12, saved.preampDb));
    if (typeof saved.masterGainDb === 'number') masterGainDb = Math.max(-12, Math.min(6, saved.masterGainDb));
    if (typeof saved.playbackSpeed === 'number') playbackSpeed = Math.max(0.5, Math.min(2.0, saved.playbackSpeed));
    if (typeof saved.pitchSemitones === 'number') pitchSemitones = Math.max(-12, Math.min(12, saved.pitchSemitones));
    if (typeof saved.isSlowedReverb === 'boolean') isSlowedReverb = saved.isSlowedReverb;
    if (typeof saved.slowedDepth === 'number') slowedDepth = Math.max(0, Math.min(1, saved.slowedDepth));
    if (typeof saved.isKaraoke === 'boolean') isKaraoke = saved.isKaraoke;
    if (typeof saved.vocalAttenuation === 'number') vocalAttenuation = Math.max(0, Math.min(1, saved.vocalAttenuation));
    if (typeof saved.isReverb === 'boolean') isReverb = saved.isReverb;
    if (typeof saved.reverbMix === 'number') reverbMix = Math.max(0, Math.min(1, saved.reverbMix));
    if (typeof saved.reverbDecay === 'number') reverbDecay = Math.max(0.5, Math.min(8, saved.reverbDecay));
    if (typeof saved.reverbRoomSize === 'number') reverbRoomSize = Math.max(0.2, Math.min(1, saved.reverbRoomSize));
    if (Array.isArray(saved.customPresets)) customPresets = saved.customPresets;
    if (saved.activeAbSlot === 'B' || saved.activeAbSlot === 'A') activeAbSlot = saved.activeAbSlot;
    if (saved.slotASnapshot) slotASnapshot = saved.slotASnapshot;
    if (saved.slotBSnapshot) slotBSnapshot = saved.slotBSnapshot;
  }
  loadStudioPersistence();

  // Player & Library State
  let activeThemeId = localStorage.getItem('muxis_pwa_theme') || 'obsidian_aurora';
  let activeSkinId = localStorage.getItem('muxis_pwa_skin') === 'og_skin' ? 'og_skin' : 'ng_skin';
  let queue = [...FEATURED_TRACKS];
  let currentTrack = null;
  let activeObjectUrl = null;
  let isShuffle = false;
  let shuffleOrder = [];
  let shuffleCursor = 0;
  let repeatMode = 'all'; // 'off' | 'all' | 'one'
  let consecutiveStreamErrors = 0;
  let userExplicitlyPaused = false;
  let radioAutoplayEnabled = false;
  let radioFetchInFlight = false;
  let sessionRecentArtists = [];
  const prefetchedTrackIds = new Set();
  const preloadAudioPool = [new Audio(), new Audio()];
  preloadAudioPool.forEach((a) => { a.preload = 'auto'; a.muted = true; });
  let stallWatchdogTimer = null;
  let lastAutoAdvanceAt = 0;
  let studioBgMode = localStorage.getItem('muxis_pwa_eq_bg_mode') === 'theme' ? 'theme' : 'classic';

  let trendingTracks = [];
  let localTracks = [];
  let radioStations = [];
  let favorites = loadJson('muxis_pwa_favorites', []);
  let history = loadJson('muxis_pwa_history', []);
  let playCounts = loadJson('muxis_pwa_play_counts', {});
  let playlists = loadJson('muxis_pwa_playlists', []); // { title, tracks: [...] }
  const activeDownloads = new Set();

  let libFilter = 'all';
  let libSearch = '';
  let libSort = 'recent';
  let openPlaylistTitle = null;
  let openGroupFilter = null; // { type: 'album'|'artist', value: string }
  let pendingAddTrack = null;

  const PLATFORM_META = {
    youtube: {
      key: 'youtube', cls: 'yt', shortLabel: 'YT', name: 'YouTube Music', badge: 'YT',
      desc: 'Sync playlists, channels, mixes & stream audio directly',
      liveLabel: 'YT MUSIC LIVE'
    },
    spotify: {
      key: 'spotify', cls: 'sp', shortLabel: 'Spotify', name: 'Spotify', badge: 'S',
      desc: 'Import playlists, catalog & stream via audio bridge',
      liveLabel: 'SPOTIFY BRIDGE LIVE'
    },
    soundcloud: {
      key: 'soundcloud', cls: 'sc', shortLabel: 'SC', name: 'SoundCloud', badge: 'SC',
      desc: 'Stream sets, likes, user uploads & SoundCloud charts',
      liveLabel: 'SOUNDCLOUD LIVE'
    }
  };
  let platformLinks = loadJson('muxis_pwa_platform_links', {
    youtube: { isConnected: false },
    spotify: { isConnected: false },
    soundcloud: { isConnected: false }
  });
  let activePlatformKey = 'youtube';
  let activePlatformSubTab = 'picks';
  let activeConnectPlatform = null;
  let activeConnectMode = 'profile_url';
  let openHubPlaylistId = null;
  let platformSearchResults = null;
  let oauthConfig = { spotifyClientId: '', soundcloudClientId: '' };
  let isHydratingHubPlaylist = false;

  let syncedLyrics = []; // { timeSec, text }
  let activeLyricIdx = -1;
  let sleepInterval = null;
  let sleepDeadline = 0;

  let lastSearchQuery = '';
  let lastSearchSourceFilter = 'all';
  let lastSearchResults = [];
  const navTabHistory = ['home'];

  let authToken = localStorage.getItem('muxis_cloud_token') || '';
  let authUser = loadJson('muxis_cloud_user', null);
  let isSignupMode = false;
  let approvalTimer = null;
  let deferredInstallPrompt = null;
  let launchDismissed = false;

  function transitionLaunchOverlay(stage) {
    const el = document.getElementById('pwa-launch-overlay');
    if (!el || launchDismissed) return;
    if (stage === 'skeleton') {
      el.classList.remove('phase-logo');
      el.classList.add('phase-skeleton');
    } else if (stage === 'done') {
      launchDismissed = true;
      el.classList.add('is-hidden');
      setTimeout(() => { try { el.remove(); } catch (_) {} }, 420);
    }
  }

  async function resumePendingCloudGoogleRedirect() {
    const st = localStorage.getItem('muxis_cloud_pending_state');
    const sec = localStorage.getItem('muxis_cloud_pending_secret');
    const ts = Number(localStorage.getItem('muxis_cloud_pending_ts') || '0');
    if (!st || !sec) return false;
    if (ts && Date.now() - ts > 5 * 60 * 1000) {
      localStorage.removeItem('muxis_cloud_pending_state');
      localStorage.removeItem('muxis_cloud_pending_secret');
      localStorage.removeItem('muxis_cloud_pending_ts');
      return false;
    }
    try {
      const poll = await fetch(`${WORKER_URL}/api/auth/google/poll`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ state: st, poll_secret: sec })
      });
      const pData = await poll.json().catch(() => ({}));
      if (pData.status === 'complete' && pData.access_token) {
        localStorage.removeItem('muxis_cloud_pending_state');
        localStorage.removeItem('muxis_cloud_pending_secret');
        localStorage.removeItem('muxis_cloud_pending_ts');
        authToken = pData.access_token;
        authUser = pData.user;
        localStorage.setItem('muxis_cloud_token', authToken);
        saveJson('muxis_cloud_user', authUser);
        return true;
      }
      if (pData.status === 'error' || pData.status === 'expired') {
        localStorage.removeItem('muxis_cloud_pending_state');
        localStorage.removeItem('muxis_cloud_pending_secret');
        localStorage.removeItem('muxis_cloud_pending_ts');
      }
    } catch (_) {}
    return false;
  }

  document.addEventListener('DOMContentLoaded', async () => {
    const reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    setTimeout(() => transitionLaunchOverlay('skeleton'), reduced ? 10 : 420);
    setTimeout(() => transitionLaunchOverlay('done'), 2600);

    captureOAuthReturns();
    registerServiceWorker();
    initInstallBanner();
    initSkin(activeSkinId);
    initColorMode(localStorage.getItem('muxis_pwa_color_mode') || 'dark', false);
    initTheme(activeThemeId);
    initGateHandlers();
    initShellHandlers();
    initLiquidRipples();
    initEqStudio();
    initAudioControls();
    initFooterWaveformBar();
    initSpectrumLoop();
    renderStreamingPlatformUI();
    updateFavButtonState();
    updateDownloadButtonState();

    await resumePendingCloudGoogleRedirect();

    if (authToken) await verifyApprovalAndRoute();
    else showGateAuth();

    transitionLaunchOverlay('done');
  });

  function registerServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    const hadCtrl = Boolean(navigator.serviceWorker.controller);
    let refreshed = false;
    navigator.serviceWorker.addEventListener('controllerchange', () => {
      if (!hadCtrl || refreshed) return;
      refreshed = true;
      window.location.reload();
    });
    navigator.serviceWorker.register('./sw.js').then((reg) => {
      reg.update().catch(() => {});
    }).catch(() => {});
  }

  function initInstallBanner() {
    const installBtn = document.getElementById('install-pwa-btn');
    const banner = document.getElementById('ios-install-banner');
    const instr = document.getElementById('install-instructions');
    const dismiss = document.getElementById('dismiss-install-btn');
    const isStandalone = window.navigator.standalone === true || window.matchMedia('(display-mode: standalone)').matches;
    const isIOS = /iPhone|iPad|iPod/i.test(navigator.userAgent || '') || (/Macintosh/i.test(navigator.userAgent || '') && navigator.maxTouchPoints > 1);
    if (!isStandalone && localStorage.getItem('muxis_hide_install_banner') !== '1' && isIOS) banner.classList.add('visible');
    dismiss.addEventListener('click', () => { banner.classList.remove('visible'); localStorage.setItem('muxis_hide_install_banner', '1'); });
    window.addEventListener('beforeinstallprompt', (e) => {
      e.preventDefault();
      deferredInstallPrompt = e;
      installBtn.style.display = 'inline-flex';
      installBtn.addEventListener('click', async () => {
        if (!deferredInstallPrompt) return;
        deferredInstallPrompt.prompt();
        await deferredInstallPrompt.userChoice;
        deferredInstallPrompt = null;
        banner.classList.remove('visible');
      });
      if (!isStandalone && !isIOS) {
        instr.textContent = 'Install MUXIS straight onto your device Home Screen in 1 tap.';
        banner.classList.add('visible');
      }
    });
  }

  // =========================================================================
  // GATE & OWNER APPROVAL
  // =========================================================================
  function initGateHandlers() {
    const tabIn = document.getElementById('tab-signin');
    const tabUp = document.getElementById('tab-signup');
    const nameField = document.getElementById('gate-name');
    const submitBtn = document.getElementById('gate-submit-btn');

    tabIn.addEventListener('click', () => {
      isSignupMode = false;
      tabIn.classList.add('active'); tabUp.classList.remove('active');
      nameField.style.display = 'none';
      submitBtn.textContent = 'Sign In to MUXIS Cloud';
    });
    tabUp.addEventListener('click', () => {
      isSignupMode = true;
      tabUp.classList.add('active'); tabIn.classList.remove('active');
      nameField.style.display = 'block';
      submitBtn.textContent = 'Create Account & Request Approval';
    });

    submitBtn.addEventListener('click', submitEmailAuth);
    document.getElementById('gate-google-btn').addEventListener('click', startGoogleOAuth);
    document.getElementById('check-approval-btn').addEventListener('click', () => verifyApprovalAndRoute(false));
    document.getElementById('gate-signout-btn').addEventListener('click', signOutAll);
  }

  function showGateAuth() {
    stopApprovalPolling();
    document.getElementById('gate-shell').style.display = 'flex';
    document.getElementById('gate-auth-card').style.display = 'block';
    document.getElementById('gate-approval-card').style.display = 'none';
    document.getElementById('app-shell').style.display = 'none';
  }

  function showGatePending(status, note, email) {
    document.getElementById('gate-shell').style.display = 'flex';
    document.getElementById('gate-auth-card').style.display = 'none';
    document.getElementById('gate-approval-card').style.display = 'block';
    document.getElementById('app-shell').style.display = 'none';
    const badge = document.getElementById('approval-badge');
    const title = document.getElementById('approval-title');
    const desc = document.getElementById('approval-desc');
    document.getElementById('approval-email-line').textContent = email || '';
    if (status === 'rejected') {
      badge.className = 'status-badge rejected'; badge.textContent = 'ACCESS NOT APPROVED';
      title.textContent = 'Access Revoked / Rejected';
      desc.textContent = note || 'Your account is not approved for PWA access. Contact A Leaf ORG.';
      stopApprovalPolling();
    } else {
      badge.className = 'status-badge pending'; badge.textContent = 'PENDING OWNER APPROVAL';
      title.textContent = 'Pending Access Approval';
      desc.textContent = 'Your MUXIS Cloud request is queued for access verification. Once approved, this app unlocks automatically.';
      startApprovalPolling();
    }
  }

  function unlockApprovedApp() {
    stopApprovalPolling();
    document.getElementById('gate-shell').style.display = 'none';
    document.getElementById('app-shell').style.display = 'flex';
    hydrateAppData();
  }

  function startApprovalPolling() {
    if (approvalTimer) return;
    approvalTimer = setInterval(() => { if (authToken && !document.hidden) verifyApprovalAndRoute(true); }, 6000);
  }
  function stopApprovalPolling() { if (approvalTimer) { clearInterval(approvalTimer); approvalTimer = null; } }

  async function verifyApprovalAndRoute(silent = true) {
    if (!authToken) { showGateAuth(); return; }
    try {
      const res = await fetch(`${WORKER_URL}/api/auth/pwa/status`, { headers: { Authorization: `Bearer ${authToken}` } });
      if (res.status === 401 || res.status === 404) { signOutAll(); return; }
      if (!res.ok) {
        if (authUser && (authUser.is_admin || authUser.pwa_approval_status === 'approved')) unlockApprovedApp();
        return;
      }
      const data = await res.json();
      if (data.user) { authUser = data.user; saveJson('muxis_cloud_user', authUser); }
      if (data.is_admin || data.approval_status === 'approved') unlockApprovedApp();
      else {
        showGatePending(data.approval_status || 'pending', data.note, data.user?.email || authUser?.email);
        if (!silent) showToast('Still awaiting owner approval');
      }
    } catch (_) {
      if (authUser && (authUser.is_admin || authUser.pwa_approval_status === 'approved')) unlockApprovedApp();
    }
  }

  async function submitEmailAuth() {
    const email = document.getElementById('gate-email').value.trim();
    const password = document.getElementById('gate-pass').value;
    const displayName = document.getElementById('gate-name').value.trim();
    const errEl = document.getElementById('gate-error-box');
    errEl.style.display = 'none';
    if (isSignupMode) {
      if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        errEl.textContent = 'Please enter a valid Gmail or email address.';
        errEl.style.display = 'block';
        return;
      }
      if (password.length < 8) {
        errEl.textContent = 'Password must be at least 8 characters long.';
        errEl.style.display = 'block';
        return;
      }
    } else if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !password.length) {
      errEl.textContent = 'Enter both your Gmail / email address and password.';
      errEl.style.display = 'block';
      return;
    }
    try {
      const res = await fetch(`${WORKER_URL}${isSignupMode ? '/api/auth/register' : '/api/auth/login'}`, {
        method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email, password, display_name: displayName })
      });
      const data = await res.json();
      if (!res.ok || !data.access_token) { errEl.textContent = data.error || 'Authentication failed.'; errEl.style.display = 'block'; return; }
      authToken = data.access_token; authUser = data.user;
      localStorage.setItem('muxis_cloud_token', authToken); saveJson('muxis_cloud_user', authUser);
      await verifyApprovalAndRoute();
    } catch (_) { errEl.textContent = 'Network timeout.'; errEl.style.display = 'block'; }
  }

  async function startGoogleOAuth() {
    const errEl = document.getElementById('gate-error-box'); errEl.style.display = 'none';
    const rand = new Uint8Array(24); crypto.getRandomValues(rand);
    const pollSecret = Array.from(rand, (b) => b.toString(16).padStart(2, '0')).join('');
    try {
      const res = await fetch(`${WORKER_URL}/api/auth/google/start?poll_secret=${encodeURIComponent(pollSecret)}&app_redirect=${encodeURIComponent(window.location.href.split('#')[0])}`);
      const start = await res.json();
      if (!res.ok || !start.auth_url) { errEl.textContent = start.error || 'Google Sign-In unavailable.'; errEl.style.display = 'block'; return; }
      localStorage.setItem('muxis_cloud_pending_state', start.state);
      localStorage.setItem('muxis_cloud_pending_secret', pollSecret);
      localStorage.setItem('muxis_cloud_pending_ts', String(Date.now()));
      const isStandalone = window.navigator.standalone === true || window.matchMedia('(display-mode: standalone)').matches;
      const popup = isStandalone ? null : window.open(start.auth_url, '_blank', 'width=480,height=640');
      if (!popup || popup.closed) {
        window.location.assign(start.auth_url);
        return;
      }
      const deadline = Date.now() + 3 * 60 * 1000;
      const timer = setInterval(async () => {
        if (Date.now() > deadline) { clearInterval(timer); return; }
        try {
          const poll = await fetch(`${WORKER_URL}/api/auth/google/poll`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ state: start.state, poll_secret: pollSecret }) });
          if (!poll.ok) return;
          const pData = await poll.json();
          if (pData.status === 'complete' && pData.access_token) {
            clearInterval(timer);
            localStorage.removeItem('muxis_cloud_pending_state');
            localStorage.removeItem('muxis_cloud_pending_secret');
            localStorage.removeItem('muxis_cloud_pending_ts');
            try { if (popup && !popup.closed) popup.close(); } catch (_) {}
            authToken = pData.access_token; authUser = pData.user;
            localStorage.setItem('muxis_cloud_token', authToken); saveJson('muxis_cloud_user', authUser);
            await verifyApprovalAndRoute();
          } else if (pData.status === 'error' || pData.status === 'expired') {
            clearInterval(timer);
            localStorage.removeItem('muxis_cloud_pending_state');
            localStorage.removeItem('muxis_cloud_pending_secret');
            localStorage.removeItem('muxis_cloud_pending_ts');
            errEl.textContent = pData.error || 'Sign-in expired.';
            errEl.style.display = 'block';
          }
        } catch (_) {}
      }, 1300);
    } catch (_) { errEl.textContent = 'Could not reach MUXIS Cloud.'; errEl.style.display = 'block'; }
  }

  function signOutAll() {
    authToken = ''; authUser = null;
    platformLinks = { youtube: { isConnected: false }, spotify: { isConnected: false }, soundcloud: { isConnected: false } };
    localStorage.removeItem('muxis_cloud_token'); localStorage.removeItem('muxis_cloud_user');
    localStorage.removeItem('muxis_pwa_platform_links');
    showGateAuth();
  }

  // =========================================================================
  // SHELL, HYDRATION & ANDROID TABS
  // =========================================================================
  function switchTab(name, pushHistory = true) {
    document.querySelectorAll('.tab-view').forEach((v) => v.classList.toggle('active', v.id === `tab-${name}`));
    document.querySelectorAll('.bnav-btn').forEach((b) => b.classList.toggle('active', b.dataset.tab === name));
    renderTopPlatformPills();
    if (pushHistory && navTabHistory[navTabHistory.length - 1] !== name) {
      navTabHistory.push(name);
      if (navTabHistory.length > 24) navTabHistory.shift();
      try { window.history.pushState({ muxisTab: name }, ''); } catch (_) {}
    }
    if (name === 'search' && lastSearchResults.length) {
      renderStoredSearchResults();
    }
    if (name === 'explore') {
      renderExplorePersonalized();
    }
  }

  function handleAppBackNavigation() {
    const npOverlay = document.getElementById('aurora-now-playing');
    if (npOverlay?.classList.contains('open')) {
      npOverlay.classList.remove('open');
      document.body.classList.remove('np-open');
      return true;
    }
    for (const id of ['studio-sheet-backdrop', 'platform-connect-backdrop', 'playlist-picker-backdrop']) {
      const sheet = document.getElementById(id);
      if (sheet?.classList.contains('open')) { sheet.classList.remove('open'); return true; }
    }
    if (openPlaylistTitle || openGroupFilter) {
      openPlaylistTitle = null; openGroupFilter = null; renderLibraryArea(); return true;
    }
    if (navTabHistory.length > 1) {
      navTabHistory.pop();
      const prev = navTabHistory[navTabHistory.length - 1] || 'home';
      switchTab(prev, false);
      return true;
    }
    return false;
  }

  function initShellHandlers() {
    document.querySelectorAll('.bnav-btn').forEach((btn) => btn.addEventListener('click', () => switchTab(btn.dataset.tab)));
    document.querySelectorAll('[data-go-tab]').forEach((el) => el.addEventListener('click', () => switchTab(el.dataset.goTab)));
    document.getElementById('brand-home-btn')?.addEventListener('click', () => switchTab('home'));
    document.getElementById('top-radio-btn')?.addEventListener('click', () => switchTab('explore'));
    document.getElementById('top-cloud-pill')?.addEventListener('click', () => switchTab('settings'));

    const studioSheet = document.getElementById('studio-sheet-backdrop');
    const cabinet = studioSheet?.querySelector('.studio-vintage-cabinet');
    const minBtn = document.getElementById('minimize-studio-btn');
    const studioThemeBtn = document.getElementById('studio-theme-mode-btn');
    const applyStudioBgMode = (mode) => {
      studioBgMode = mode === 'theme' ? 'theme' : 'classic';
      const isTheme = studioBgMode === 'theme';
      cabinet?.classList.toggle('theme-matched', isTheme);
      if (studioThemeBtn) {
        studioThemeBtn.classList.toggle('active', isTheme);
        studioThemeBtn.setAttribute('aria-pressed', String(isTheme));
        studioThemeBtn.textContent = isTheme ? 'Studio' : 'Theme';
      }
    };
    applyStudioBgMode(studioBgMode);
    studioThemeBtn?.addEventListener('click', () => {
      const next = studioBgMode === 'theme' ? 'classic' : 'theme';
      localStorage.setItem('muxis_pwa_eq_bg_mode', next);
      applyStudioBgMode(next);
      showToast(next === 'theme' ? 'EQ matched to App Theme' : 'Classic Studio EQ restored');
    });
    const openDsp = () => {
      applyStudioBgMode(studioBgMode);
      cabinet?.classList.remove('minimized');
      if (minBtn) minBtn.innerHTML = '&minus;';
      studioSheet.classList.add('open');
      requestAnimationFrame(() => { syncStudioUiAll(); kickVuMeters(); });
    };
    if (minBtn) {
      minBtn.addEventListener('click', () => {
        const minNow = cabinet?.classList.toggle('minimized');
        minBtn.innerHTML = minNow ? '&#9633;' : '&minus;';
      });
    }
    document.getElementById('top-dsp-btn')?.addEventListener('click', openDsp);
    document.getElementById('settings-open-dsp')?.addEventListener('click', openDsp);
    document.getElementById('np-open-dsp')?.addEventListener('click', openDsp);
    document.getElementById('di-dsp-btn')?.addEventListener('click', () => {
      document.getElementById('muxis-dynamic-island')?.classList.remove('expanded');
      openDsp();
    });
    document.getElementById('close-studio-btn').addEventListener('click', () => studioSheet.classList.remove('open'));
    studioSheet.addEventListener('click', (e) => { if (e.target === studioSheet) studioSheet.classList.remove('open'); });

    const pickerSheet = document.getElementById('playlist-picker-backdrop');
    document.getElementById('close-picker-btn').addEventListener('click', () => pickerSheet.classList.remove('open'));
    pickerSheet.addEventListener('click', (e) => { if (e.target === pickerSheet) pickerSheet.classList.remove('open'); });
    document.getElementById('picker-create-playlist-btn').addEventListener('click', () => {
      const inp = document.getElementById('new-playlist-name-input');
      const title = inp.value.trim();
      if (!title) return;
      createPlaylist(title, pendingAddTrack);
      inp.value = '';
      pickerSheet.classList.remove('open');
    });

    const npOverlay = document.getElementById('aurora-now-playing');
    let npShowLyrics = true;
    let npShowQueue = false;
    window._syncNpLayoutMode = () => {
      const body = document.getElementById('np-stage-body');
      const stagePane = document.getElementById('np-pane-stage');
      const lyricsPane = document.getElementById('np-pane-lyrics');
      const queuePane = document.getElementById('np-pane-queue');
      const lyrBtn = document.getElementById('np-lyrics-toggle-btn');
      const qBtn = document.getElementById('np-queue-toggle-btn');
      const modeLbl = document.getElementById('np-stage-mode-label');
      const modeDot = document.getElementById('np-status-dot');
      const eqChip = document.getElementById('np-eq-status-pill');
      const specLbl = document.getElementById('np-spectrum-status-text');
      const qChip = document.getElementById('np-queue-chip');
      const hasLyrics = Array.isArray(syncedLyrics) && syncedLyrics.length > 0;
      const showLyricsSplit = !npShowQueue && npShowLyrics && hasLyrics;
      if (eqChip) eqChip.textContent = eqEnabled ? String(activePresetName || 'CUSTOM').toUpperCase() : 'DIRECT';
      if (specLbl) specLbl.textContent = (!activeAudio.paused && !!activeAudio.src) ? 'STUDIO SPECTRUM ACTIVE' : 'STUDIO SPECTRUM STANDBY';
      if (qChip) {
        const idx = currentTrack ? queue.findIndex((t) => t.id === currentTrack.id) : (queue.length ? 0 : -1);
        qChip.textContent = queue.length > 0 ? `QUEUE ${Math.max(1, idx + 1)}/${queue.length}` : 'READY';
      }
      if (npShowQueue) {
        body?.classList.remove('lyrics-split');
        stagePane?.classList.remove('active');
        lyricsPane?.classList.remove('active');
        queuePane?.classList.add('active');
        qBtn?.classList.add('toggle-on');
        lyrBtn?.classList.remove('toggle-on');
        if (modeLbl) { modeLbl.textContent = 'UP NEXT QUEUE'; modeLbl.hidden = false; }
        if (modeDot) modeDot.hidden = false;
        renderNpQueue();
      } else {
        queuePane?.classList.remove('active');
        stagePane?.classList.add('active');
        body?.classList.toggle('lyrics-split', showLyricsSplit);
        lyricsPane?.classList.toggle('active', showLyricsSplit);
        lyrBtn?.classList.toggle('toggle-on', showLyricsSplit);
        qBtn?.classList.remove('toggle-on');
        if (modeLbl) { modeLbl.textContent = ''; modeLbl.hidden = true; }
        if (modeDot) modeDot.hidden = true;
      }
    };
    const ensurePreviewLoaded = () => {
      if (!currentTrack && queue.length) {
        syncTrackPreviewUi(queue[0]);
      }
      updateFavButtonState();
      updateDownloadButtonState();
      updateClipAndStatusBadges();
    };
    const openNp = () => {
      ensurePreviewLoaded();
      npShowQueue = false;
      window._syncNpLayoutMode();
      npOverlay.classList.add('open');
      document.body.classList.add('np-open');
      renderNpQueue();
    };
    const openQueueOverlay = () => {
      ensurePreviewLoaded();
      npShowQueue = true;
      window._syncNpLayoutMode();
      npOverlay.classList.add('open');
      document.body.classList.add('np-open');
    };
    const closeNp = () => {
      npOverlay.classList.remove('open');
      document.body.classList.remove('np-open');
    };
    const pbExpand = document.getElementById('pb-expand-area');
    const pbArtBox = document.getElementById('pb-art-box');
    const pbBarEl = document.getElementById('mobile-playback-bar');
    pbExpand?.addEventListener('click', openNp);
    pbArtBox?.addEventListener('click', openNp);
    document.getElementById('pb-queue-btn')?.addEventListener('click', (e) => {
      e.stopPropagation();
      openQueueOverlay();
    });
    if (pbBarEl) {
      pbBarEl.addEventListener('click', (e) => {
        if (e.target.closest('button')) return;
        openNp();
      });
      let touchStartX = 0;
      let touchStartY = 0;
      pbBarEl.addEventListener('touchstart', (e) => {
        if (e.touches.length !== 1) return;
        touchStartX = e.touches[0].clientX;
        touchStartY = e.touches[0].clientY;
      }, { passive: true });
      pbBarEl.addEventListener('touchend', (e) => {
        if (!touchStartX || e.changedTouches.length !== 1) return;
        const dx = e.changedTouches[0].clientX - touchStartX;
        const dy = e.changedTouches[0].clientY - touchStartY;
        touchStartX = 0;
        touchStartY = 0;
        if (Math.abs(dx) > 52 && Math.abs(dx) > Math.abs(dy) * 1.4) {
          if (dx < 0) playNext(); else playPrev();
        }
      }, { passive: true });
    }
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && npOverlay.classList.contains('open')) closeNp();
    });
    document.getElementById('top-queue-btn')?.addEventListener('click', openQueueOverlay);
    document.getElementById('np-queue-chip')?.addEventListener('click', () => {
      npShowQueue = !npShowQueue;
      window._syncNpLayoutMode();
    });
    const npCloseBtn = document.getElementById('np-close-btn');
    if (npCloseBtn) npCloseBtn.addEventListener('click', closeNp);
    document.getElementById('np-lyrics-toggle-btn')?.addEventListener('click', () => {
      if (!syncedLyrics.length) {
        showToast('No synced lyrics available for this track');
      }
      npShowQueue = false;
      npShowLyrics = !npShowLyrics;
      window._syncNpLayoutMode();
    });
    document.getElementById('np-queue-toggle-btn')?.addEventListener('click', () => {
      npShowQueue = !npShowQueue;
      window._syncNpLayoutMode();
    });
    document.getElementById('np-queue-back-btn')?.addEventListener('click', () => {
      npShowQueue = false;
      window._syncNpLayoutMode();
    });
    document.getElementById('np-queue-shuffle-btn')?.addEventListener('click', () => {
      if (queue.length < 2) return;
      const curId = currentTrack?.id;
      const head = curId ? queue.filter((t) => t.id === curId) : [];
      const rest = curId ? queue.filter((t) => t.id !== curId) : [...queue];
      for (let i = rest.length - 1; i > 0; i--) {
        const j = Math.floor(Math.random() * (i + 1));
        [rest[i], rest[j]] = [rest[j], rest[i]];
      }
      queue = [...head, ...rest];
      if (isShuffle) rebuildShuffleOrder(0);
      renderNpQueue();
      window._syncNpLayoutMode();
      showToast('Queue shuffled');
    });
    document.getElementById('np-queue-clear-btn')?.addEventListener('click', () => {
      if (!queue.length) return;
      queue = currentTrack ? [currentTrack] : [];
      renderNpQueue();
      window._syncNpLayoutMode();
      showToast('Cleared up-next queue');
    });

    document.querySelectorAll('#lib-filter-chips .filter-chip').forEach((chip) => {
      chip.addEventListener('click', () => {
        libFilter = chip.dataset.libFilter;
        openPlaylistTitle = null; openGroupFilter = null;
        document.querySelectorAll('#lib-filter-chips .filter-chip').forEach((c) => c.classList.toggle('active', c === chip));
        renderLibraryArea();
      });
    });

    document.getElementById('lib-filter-input').addEventListener('input', (e) => { libSearch = e.target.value.trim().toLowerCase(); renderLibraryArea(); });
    document.getElementById('lib-sort-select').addEventListener('change', (e) => { libSort = e.target.value; renderLibraryArea(); });

    document.querySelectorAll('#explore-mode-chips .filter-chip').forEach((chip) => {
      chip.addEventListener('click', () => {
        document.querySelectorAll('#explore-mode-chips .filter-chip').forEach((c) => c.classList.toggle('active', c === chip));
        const mode = chip.dataset.exploreMode;
        if (mode === 'audius-trending') renderTrackRows(document.getElementById('explore-list'), trendingTracks);
        else loadRadioStations(mode.replace('radio-', '').replace('top', ''), 'explore-list');
      });
    });

    document.getElementById('global-search-btn').addEventListener('click', runGlobalSearch);
    document.getElementById('global-search-input').addEventListener('keydown', (e) => { if (e.key === 'Enter') runGlobalSearch(); });
    document.getElementById('global-search-clear')?.addEventListener('click', () => {
      const inp = document.getElementById('global-search-input');
      if (inp) { inp.value = ''; inp.focus(); }
      lastSearchQuery = '';
      lastSearchResults = [];
      renderStoredSearchResults();
    });
    document.getElementById('search-tab-toggle-btn')?.addEventListener('click', (e) => {
      const shell = document.getElementById('search-expand-shell');
      if (!shell) return;
      const isOpen = shell.classList.toggle('is-open');
      e.currentTarget.setAttribute('aria-expanded', String(isOpen));
      if (isOpen) document.getElementById('global-search-input')?.focus();
    });
    document.querySelectorAll('#search-source-chips .filter-chip').forEach((chip) => {
      chip.addEventListener('click', () => {
        document.querySelectorAll('#search-source-chips .filter-chip').forEach((c) => c.classList.toggle('active', c === chip));
        lastSearchSourceFilter = chip.dataset.searchSrc || 'all';
        renderStoredSearchResults();
      });
    });

    const homeSearchWrap = document.getElementById('home-search-wrap');
    const homeSearchToggle = document.getElementById('home-search-toggle');
    const homeSearchForm = document.getElementById('home-search-form');
    const homeSearchInput = document.getElementById('home-search-input');
    const homeSearchClose = document.getElementById('home-search-close');
    if (homeSearchWrap && homeSearchToggle && homeSearchForm && homeSearchInput) {
      homeSearchToggle.addEventListener('click', () => {
        homeSearchWrap.classList.add('is-open');
        homeSearchToggle.setAttribute('aria-expanded', 'true');
        setTimeout(() => homeSearchInput.focus(), 60);
      });
      homeSearchClose?.addEventListener('click', () => {
        homeSearchWrap.classList.remove('is-open');
        homeSearchToggle.setAttribute('aria-expanded', 'false');
      });
      homeSearchForm.addEventListener('submit', async (ev) => {
        ev.preventDefault();
        const q = homeSearchInput.value.trim();
        if (!q) return;
        const gInp = document.getElementById('global-search-input');
        if (gInp) gInp.value = q;
        switchTab('search');
        await runGlobalSearch();
      });
    }

    document.querySelectorAll('[data-pwa-mode-toggle]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const nextMode = document.documentElement.getAttribute('data-color-mode') === 'light' ? 'dark' : 'light';
        initColorMode(nextMode, true);
        localStorage.setItem('muxis_pwa_color_mode', nextMode);
        if (authToken) pushCloudSync({ settings: { dark_preset: activeThemeId, eq_preset: activePresetName, theme_mode: nextMode } });
      });
    });

    window.addEventListener('popstate', () => { handleAppBackNavigation(); });
    let edgeTouchStartX = -1;
    let edgeTouchStartY = 0;
    document.addEventListener('touchstart', (e) => {
      if (e.touches.length !== 1) return;
      const t = e.touches[0];
      if (t.clientX <= 26) {
        edgeTouchStartX = t.clientX;
        edgeTouchStartY = t.clientY;
      } else {
        edgeTouchStartX = -1;
      }
    }, { passive: true });
    document.addEventListener('touchend', (e) => {
      if (edgeTouchStartX < 0 || e.changedTouches.length !== 1) return;
      const t = e.changedTouches[0];
      const dx = t.clientX - edgeTouchStartX;
      const dy = Math.abs(t.clientY - edgeTouchStartY);
      edgeTouchStartX = -1;
      if (dx > 68 && dx > dy * 1.65) {
        handleAppBackNavigation();
      }
    }, { passive: true });

    document.querySelectorAll('[data-skin-option]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const nextSkin = btn.dataset.skinOption === 'og_skin' ? 'og_skin' : 'ng_skin';
        initSkin(nextSkin);
        localStorage.setItem('muxis_pwa_skin', nextSkin);
      });
    });

    document.querySelectorAll('[data-theme]').forEach((dot) => {
      dot.addEventListener('click', () => {
        initTheme(dot.dataset.theme);
        localStorage.setItem('muxis_pwa_theme', dot.dataset.theme);
        if (authToken) pushCloudSync({ settings: { dark_preset: dot.dataset.theme, eq_preset: activePresetName } });
      });
    });

    document.getElementById('sleep-timer-select').addEventListener('change', (e) => setSleepTimer(Number(e.target.value)));
    document.getElementById('settings-sync-btn').addEventListener('click', async () => { await pullCloudSync(); await pushAllStateToCloud(); await loadPlatformLinks(); showToast('Cloud library synced!'); });
    document.getElementById('settings-regen-key-btn').addEventListener('click', regenerateRecoveryKey);
    document.getElementById('settings-signout-btn').addEventListener('click', signOutAll);
    document.getElementById('settings-delete-btn').addEventListener('click', deleteCloudAccount);

    const pcSheet = document.getElementById('platform-connect-backdrop');
    document.getElementById('close-pc-btn').addEventListener('click', () => pcSheet.classList.remove('open'));
    pcSheet.addEventListener('click', (e) => { if (e.target === pcSheet) pcSheet.classList.remove('open'); });
    document.getElementById('pc-submit-btn').addEventListener('click', submitPlatformConnect);
    document.getElementById('pc-oauth-btn').addEventListener('click', handlePlatformOAuthAction);
  }

  function syncTrackPreviewUi(track) {
    if (!track) return;
    const artSrc = track.artwork || track.artworkUrl || '../assets/muxis_app_icon.png';
    const pbTitle = document.getElementById('pb-title');
    const pbArtist = document.getElementById('pb-artist');
    const pbImg = document.getElementById('pb-art');
    const bigTitle = document.getElementById('np-big-title');
    const bigArtist = document.getElementById('np-big-artist');
    const srcTagEl = document.getElementById('np-source-tag');
    const bigImg = document.getElementById('np-big-art');
    const ambImg = document.getElementById('np-ambient-art');
    if (pbTitle) pbTitle.textContent = track.title || 'MUXIS';
    if (pbArtist) pbArtist.textContent = track.artist || 'MUXIS';
    if (pbImg) { pbImg.onerror = () => { pbImg.src = '../assets/muxis_app_icon.png'; }; pbImg.src = artSrc; }
    const diTitle = document.getElementById('di-title');
    const diArt = document.getElementById('di-art');
    const diExpTitle = document.getElementById('di-exp-title');
    const diExpArtist = document.getElementById('di-exp-artist');
    const diExpArt = document.getElementById('di-exp-art');
    const diExpBadge = document.getElementById('di-exp-badge');
    if (diTitle) diTitle.textContent = track.title || 'MUXIS';
    if (diExpTitle) diExpTitle.textContent = track.title || 'MUXIS';
    if (diExpArtist) diExpArtist.textContent = track.artist || 'MUXIS';
    if (diArt) { diArt.onerror = () => { diArt.src = '../assets/muxis_app_icon.png'; }; diArt.src = artSrc; }
    if (diExpArt) { diExpArt.onerror = () => { diExpArt.src = '../assets/muxis_app_icon.png'; }; diExpArt.src = artSrc; }
    if (bigTitle) bigTitle.textContent = track.title || 'MUXIS';
    if (bigArtist) {
      const subParts = [track.artist || 'MUXIS'];
      if (track.album) subParts.push(track.album);
      bigArtist.textContent = subParts.join(' • ');
    }
    if (srcTagEl) {
      const srcStr = String(track.source || (isRadioTrack(track) ? 'radio' : (String(track.id || '').startsWith('yt-') ? 'youtube' : (String(track.id || '').startsWith('sc-') ? 'soundcloud' : (String(track.id || '').startsWith('sp-') ? 'spotify' : 'local'))))).toLowerCase();
      const srcBadge = srcStr === 'youtube' ? 'YOUTUBE MUSIC' : (srcStr === 'spotify' ? 'SPOTIFY BRIDGE' : (srcStr === 'soundcloud' ? 'SOUNDCLOUD' : (srcStr === 'radio' ? 'LIVE RADIO' : (track.audioFormat ? String(track.audioFormat).toUpperCase() : 'LOCAL HI-RES'))));
      srcTagEl.textContent = srcBadge;
      const npEl = document.getElementById('aurora-now-playing');
      if (npEl) {
        npEl.style.setProperty('--np-accent', srcStr === 'youtube' ? '#ff2d55' : (srcStr === 'spotify' ? '#1db954' : (srcStr === 'soundcloud' ? '#ff5500' : (srcStr === 'radio' ? '#00e5ff' : 'var(--accent)'))));
      }
    }
    if (bigImg) { bigImg.onerror = () => { bigImg.src = '../assets/muxis_app_icon.png'; }; bigImg.src = artSrc; }
    if (ambImg) { ambImg.onerror = () => { ambImg.src = '../assets/muxis_app_icon.png'; }; ambImg.src = artSrc; }
  }

  function renderHomeSpotlightCarousel() {
    const demoIds = new Set(FEATURED_TRACKS.map((t) => t.id));
    const seen = new Set();
    const real = [];
    const personal = [];
    const pushTrack = (t, isPersonal = false) => {
      if (!t || !t.title || demoIds.has(t.id)) return;
      const key = t.id || `${String(t.title).toLowerCase()}::${String(t.artist || '').toLowerCase()}`;
      if (seen.has(key)) return;
      seen.add(key);
      real.push(t);
      if (isPersonal) personal.push(t);
    };

    ['youtube', 'spotify', 'soundcloud'].forEach((k) => {
      const conn = platformLinks[k];
      if (!conn?.isConnected) return;
      (conn.likedTracks || []).forEach((t) => pushTrack(t, true));
      (conn.recommendedTracks || []).forEach((t) => pushTrack(t, true));
      (conn.playlists || []).forEach((pl) => (pl.tracks || []).forEach((t) => pushTrack(t, true)));
    });
    (localTracks || []).forEach((t) => pushTrack(t, true));
    (favorites || []).forEach((t) => pushTrack(t, true));
    (trendingTracks || []).forEach((t) => pushTrack(t, false));

    const list = real.length ? real.slice(0, 14) : FEATURED_TRACKS;
    const headEl = document.getElementById('home-featured-heading');
    if (headEl) headEl.textContent = personal.length ? 'Your Synced & Liked Picks' : 'Live Music Picks';
    renderCarousel('home-featured-carousel', list);
    if (!currentTrack && list.length) {
      queue = [...list];
      if (!activeAudio.currentSrc) syncTrackPreviewUi(queue[0]);
    }
  }

  async function hydrateAppData() {
    document.getElementById('top-cloud-name') && (document.getElementById('top-cloud-name').textContent = (authUser?.display_name || authUser?.email || 'Cloud').split(' ')[0]);
    document.getElementById('settings-user-meta').textContent = `${authUser?.email || ''} · MUXIS Cloud Sync`;

    if (favorites.length || ['youtube', 'spotify', 'soundcloud'].some((k) => platformLinks[k]?.isConnected)) {
      renderHomeSpotlightCarousel();
    }
    await completePendingOAuth();
    await loadLocalTracksFromDb();
    await pullCloudSync();
    await loadPlatformLinks();
    await loadTrendingStreams();
    renderHomeSpotlightCarousel();
    renderHomeRecent();
    renderHomeSmartSpotlight();
    renderExplorePersonalized();
    renderLibraryArea();
    loadRadioStations('', 'explore-list');
  }

  function initSkin(id) {
    const clean = id === 'og_skin' ? 'og_skin' : 'ng_skin';
    activeSkinId = clean;
    document.documentElement.setAttribute('data-skin', clean);
    document.querySelectorAll('[data-skin-option]').forEach((btn) => {
      const active = btn.dataset.skinOption === clean;
      btn.classList.toggle('active', active);
      btn.setAttribute('aria-pressed', String(active));
    });
    if (typeof window.__muxisStageRefreshTheme === 'function') window.__muxisStageRefreshTheme();
  }

  function initColorMode(mode, animateSquash = false) {
    const clean = mode === 'light' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-color-mode', clean);
    const metaTheme = document.querySelector('meta[name="theme-color"]');
    if (metaTheme) metaTheme.setAttribute('content', clean === 'light' ? '#ecf4f3' : (activeSkinId === 'og_skin' ? '#0a0f1a' : '#070b09'));
    if (typeof window.__muxisStageRefreshTheme === 'function') window.__muxisStageRefreshTheme();
    document.querySelectorAll('[data-pwa-mode-toggle]').forEach((btn) => {
      const isLight = clean === 'light';
      btn.setAttribute('aria-pressed', String(isLight));
      btn.style.setProperty('--knob-x', isLight ? '16px' : '0px');
      const lbl = btn.querySelector('[data-mode-label]');
      if (lbl) lbl.textContent = isLight ? 'Light Mode' : 'Obsidian Dark';
      if (animateSquash) {
        btn.classList.remove('is-squashing');
        void btn.offsetWidth;
        btn.classList.add('is-squashing');
        setTimeout(() => btn.classList.remove('is-squashing'), 340);
      }
    });
  }

  function initTheme(id) {
    const t = THEMES[id] || THEMES.obsidian_aurora; activeThemeId = id;
    const s = document.documentElement.style;
    document.documentElement.setAttribute('data-theme', id);
    s.setProperty('--hue', String(t.hue || 155));
    s.setProperty('--accent', t.accent); s.setProperty('--accent-rgb', t.accentRgb);
    s.setProperty('--secondary', t.secondary); s.setProperty('--secondary-rgb', t.secondaryRgb);
    s.setProperty('--tertiary', t.tertiary); s.setProperty('--tertiary-rgb', t.tertiaryRgb);
    if (document.documentElement.getAttribute('data-color-mode') !== 'light') {
      const bgDeep = activeSkinId === 'og_skin' && id === 'obsidian_aurora' ? '#0a0f1a' : t.bgDeep;
      const bgSpace = activeSkinId === 'og_skin' && id === 'obsidian_aurora' ? '#0f1626' : t.bgSpace;
      s.setProperty('--bg-deep', bgDeep); s.setProperty('--bg-deep-space', bgSpace);
    }
    if (typeof window.__muxisStageRefreshTheme === 'function') window.__muxisStageRefreshTheme();
    document.querySelectorAll('[data-theme]').forEach((d) => d.classList.toggle('active', d.dataset.theme === id));
  }

  function initLiquidRipples() {
    document.addEventListener('pointerdown', (e) => {
      const card = e.target.closest('.liquid-card');
      if (!card) return;
      let canvas = card.querySelector(':scope > canvas.ripple-layer');
      if (!canvas) { canvas = document.createElement('canvas'); canvas.className = 'ripple-layer'; card.insertBefore(canvas, card.firstChild); }
      const rect = card.getBoundingClientRect(); const dpr = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = Math.round(rect.width * dpr); canvas.height = Math.round(rect.height * dpr);
      const ctx = canvas.getContext('2d'); ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      const ox = e.clientX - rect.left, oy = e.clientY - rect.top, maxR = Math.hypot(rect.width, rect.height) * 0.8, start = performance.now();
      const t = THEMES[activeThemeId] || THEMES.obsidian_aurora;
      function tick(now) {
        const p = Math.min(1, (now - start) / 650); ctx.clearRect(0, 0, rect.width, rect.height);
        for (let r = 0; r < 2; r++) {
          const delay = r * 0.16; if (p <= delay) continue;
          const rp = (p - delay) / (1 - delay), alpha = Math.pow(1 - rp, 1.7);
          ctx.beginPath(); ctx.arc(ox, oy, 6 + maxR * (1 - Math.pow(1 - rp, 3)), 0, Math.PI * 2);
          ctx.strokeStyle = r === 0 ? `rgba(255,255,255,${(0.42 * alpha).toFixed(3)})` : `rgba(${t.secondaryRgb},${(0.42 * alpha).toFixed(3)})`;
          ctx.lineWidth = 2 * (1 - rp * 0.5); ctx.stroke();
        }
        if (p < 1) requestAnimationFrame(tick); else ctx.clearRect(0, 0, rect.width, rect.height);
      }
      requestAnimationFrame(tick);
    }, { passive: true });
  }

  // =========================================================================
  // LOCAL DEVICE LIBRARY + ID3v2 METADATA & ALBUM ART PARSER
  // =========================================================================
  function openDb() {
    return new Promise((resolve, reject) => {
      const req = indexedDB.open('muxis_pwa_db', 1);
      req.onupgradeneeded = () => { if (!req.result.objectStoreNames.contains('tracks')) req.result.createObjectStore('tracks', { keyPath: 'id' }); };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error);
    });
  }

  async function saveLocalTrackToDb(item) {
    const db = await openDb();
    await new Promise((res, rej) => {
      const tx = db.transaction('tracks', 'readwrite');
      tx.objectStore('tracks').put(item);
      tx.oncomplete = () => res(); tx.onerror = () => rej(tx.error);
    });
  }

  async function loadLocalTracksFromDb() {
    try {
      const db = await openDb();
      const rows = await new Promise((res, rej) => {
        const req = db.transaction('tracks', 'readonly').objectStore('tracks').getAll();
        req.onsuccess = () => res(req.result || []); req.onerror = () => rej(req.error);
      });
      localTracks = rows.sort((a, b) => (b.addedAt || 0) - (a.addedAt || 0));
    } catch (_) { localTracks = []; }
    updateLibrarySummary();
  }

  async function extractId3Metadata(file) {
    const fallbackBase = file.name.replace(/\.[^.]+$/, '').replace(/_/g, ' ').trim();
    const split = fallbackBase.split(/\s+-\s+/);
    const meta = {
      title: split.length >= 2 ? split.slice(1).join(' - ') : fallbackBase,
      artist: split.length >= 2 ? split[0] : 'Local Device File',
      album: 'Imported Music',
      artwork: ''
    };
    try {
      const buf = new Uint8Array(await file.slice(0, 262144).arrayBuffer());
      if (buf[0] !== 0x49 || buf[1] !== 0x44 || buf[2] !== 0x33) return meta; // Not ID3v2
      const tagSize = ((buf[6] & 0x7f) << 21) | ((buf[7] & 0x7f) << 14) | ((buf[8] & 0x7f) << 7) | (buf[9] & 0x7f);
      let pos = 10;
      const limit = Math.min(buf.length - 10, 10 + tagSize);
      const dec = new TextDecoder('utf-8');
      while (pos + 10 < limit) {
        const frameId = String.fromCharCode(buf[pos], buf[pos + 1], buf[pos + 2], buf[pos + 3]);
        const fSize = (buf[pos + 4] << 24) | (buf[pos + 5] << 16) | (buf[pos + 6] << 8) | buf[pos + 7];
        pos += 10;
        if (!frameId.trim() || fSize <= 0 || pos + fSize > limit) break;
        const data = buf.subarray(pos, pos + fSize);
        if (frameId === 'TIT2' || frameId === 'TPE1' || frameId === 'TALB') {
          const encByte = data[0];
          const text = (encByte === 1 || encByte === 2 ? new TextDecoder('utf-16') : dec).decode(data.subarray(1)).replace(/\0/g, '').trim();
          if (text) {
            if (frameId === 'TIT2') meta.title = text;
            else if (frameId === 'TPE1') meta.artist = text;
            else if (frameId === 'TALB') meta.album = text;
          }
        } else if (frameId === 'APIC' && !meta.artwork) {
          let i = 1;
          let mime = '';
          while (i < data.length && data[i] !== 0) mime += String.fromCharCode(data[i++]);
          i += 2; // skip null + pic type
          if (data[0] === 1 || data[0] === 2) { while (i + 1 < data.length && !(data[i] === 0 && data[i + 1] === 0)) i += 2; i += 2; }
          else { while (i < data.length && data[i] !== 0) i++; i++; }
          if (i < data.length) {
            const pic = data.subarray(i);
            let b64 = '';
            for (let k = 0; k < pic.length; k += 8192) b64 += String.fromCharCode(...pic.subarray(k, k + 8192));
            meta.artwork = `data:${mime || 'image/jpeg'};base64,${btoa(b64)}`;
          }
        }
        pos += fSize;
      }
    } catch (_) {}
    return meta;
  }

  async function handleFileImport(fileList) {
    const files = Array.from(fileList || []).filter((f) => /\.(mp3|m4a|aac|flac|wav|ogg|opus)$/i.test(f.name) || f.type.startsWith('audio/'));
    if (!files.length) { showToast('No supported audio files found'); return; }
    showToast(`Importing ${files.length} audio file(s)...`);
    for (const f of files) {
      const meta = await extractId3Metadata(f);
      await saveLocalTrackToDb({
        id: `local-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
        title: meta.title, artist: meta.artist, album: meta.album, artwork: meta.artwork,
        badge: f.name.split('.').pop().toUpperCase(), blob: f, addedAt: Date.now()
      });
    }
    await loadLocalTracksFromDb();
    libFilter = 'all'; openPlaylistTitle = null; openGroupFilter = null;
    renderLibraryArea();
    switchTab('library');
    showToast(`Saved ${files.length} track(s) offline`);
  }

  // =========================================================================
  // LOCAL DEVICE DOWNLOADER (Stream -> Local Device File + Offline Library)
  // =========================================================================
  function isRadioTrack(track) {
    return Boolean(!track || track.source === 'radio' || track.badge === 'LIVE FM' || String(track.id || '').startsWith('radio-'));
  }

  function findOfflineBlobTrack(track) {
    if (!track) return null;
    if (track.blob) return track;
    return localTracks.find((x) => x.id === track.id || (x.sourceTrackId && x.sourceTrackId === track.id)) || null;
  }

  function dlIconSvg(mode) {
    if (mode === 'downloading') {
      return '<svg class="spin-dl" width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M21 12a9 9 0 1 1-6.219-8.56"/></svg>';
    }
    if (mode === 'done') {
      return '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M20 6L9 17l-5-5"/></svg>';
    }
    return '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>';
  }

  function buildWorkerDownloadUrl(track) {
    const qs = new URLSearchParams({
      id: track.id || '',
      source: track.source || '',
      title: track.title || '',
      artist: track.artist || ''
    });
    const raw = (track.url || track.streamUrl || '').trim();
    if (raw && /^https?:\/\//i.test(raw) && !/googlevideo\.com|\.m3u8/i.test(raw)) {
      qs.set('url', raw);
    }
    return `${WORKER_URL}/api/stream/download?${qs.toString()}`;
  }

  function sanitizeDownloadBase(track) {
    const artist = (track.artist && track.artist !== 'Unknown Artist' && track.artist !== 'Local Device File') ? `${track.artist} - ` : '';
    const raw = `${artist}${track.title || 'Muxis Track'}`
      .replace(/[<>:"/\\|?*\x00-\x1F]+/g, ' ')
      .replace(/\s+/g, ' ')
      .trim()
      .replace(/^[. ]+|[. ]+$/g, '');
    return (raw || 'Muxis Track').slice(0, 100);
  }

  function inferDownloadExt(disposition, contentType) {
    const dispMatch = (disposition || '').match(/filename\*?=(?:UTF-8'')?"?([^";\r\n]+)"?/i);
    if (dispMatch) {
      const mExt = dispMatch[1].trim().toLowerCase().match(/(\.[a-z0-9]{2,5})$/);
      if (mExt) {
        if (mExt[1] === '.mp4') return '.m4a';
        if (['.mp3', '.m4a', '.flac', '.wav', '.ogg', '.opus', '.aac'].includes(mExt[1])) return mExt[1];
      }
    }
    const ct = (contentType || '').toLowerCase();
    if (ct.includes('mpeg') || ct.includes('mp3')) return '.mp3';
    if (ct.includes('flac')) return '.flac';
    if (ct.includes('opus')) return '.opus';
    if (ct.includes('ogg')) return '.ogg';
    if (ct.includes('wav')) return '.wav';
    if (ct.includes('aac')) return '.aac';
    return '.m4a';
  }

  function triggerDeviceBlobSave(blob, fileName) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = fileName;
    a.rel = 'noopener';
    a.style.display = 'none';
    document.body.appendChild(a);
    a.click();
    setTimeout(() => {
      try { document.body.removeChild(a); } catch (_) {}
      URL.revokeObjectURL(url);
    }, 60000);
  }

  function refreshDownloadIndicators() {
    document.querySelectorAll('[data-dl-id]').forEach((btn) => {
      const id = btn.dataset.dlId;
      const busy = activeDownloads.has(id);
      const saved = localTracks.some((x) => x.id === id || x.sourceTrackId === id);
      btn.classList.toggle('downloaded', saved && !busy);
      btn.innerHTML = dlIconSvg(busy ? 'downloading' : (saved ? 'done' : 'idle'));
      btn.title = busy ? 'Downloading to device...' : (saved ? 'Saved on device (tap to save copy)' : 'Download to Device');
    });
    updateDownloadButtonState();
  }

  async function downloadTrackToDevice(track) {
    if (!track) return false;
    if (isRadioTrack(track)) {
      showToast('Live radio stations cannot be downloaded as local audio files.');
      return false;
    }

    const offlineCopy = findOfflineBlobTrack(track);
    if (offlineCopy?.blob) {
      const ext = inferDownloadExt('', offlineCopy.blob.type || (offlineCopy.badge === 'MP3' ? 'audio/mpeg' : 'audio/mp4'));
      triggerDeviceBlobSave(offlineCopy.blob, `${sanitizeDownloadBase(track)}${ext}`);
      showToast(`Saving "${track.title}" to your device Downloads...`);
      return true;
    }

    if (activeDownloads.has(track.id)) return false;
    activeDownloads.add(track.id);
    refreshDownloadIndicators();
    showToast(`Downloading "${track.title}" to device...`);

    try {
      const res = await fetch(buildWorkerDownloadUrl(track));
      const ct = (res.headers.get('content-type') || '').toLowerCase();
      if (!res.ok || ct.includes('text/') || ct.includes('json')) {
        throw new Error(`HTTP ${res.status}`);
      }
      const blob = await res.blob();
      if (!blob || blob.size < 16384) {
        throw new Error('Incomplete audio payload');
      }

      const ext = inferDownloadExt(res.headers.get('content-disposition'), ct || blob.type);
      const fileName = `${sanitizeDownloadBase(track)}${ext}`;

      await saveLocalTrackToDb({
        id: track.id || `dl-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
        sourceTrackId: track.id || '',
        title: track.title || 'Untitled Track',
        artist: track.artist || 'MUXIS',
        album: track.album || 'Downloaded Music',
        artwork: track.artwork || track.artworkUrl || '',
        source: track.source || 'download',
        badge: ext.replace(/^\./, '').toUpperCase(),
        blob,
        addedAt: Date.now()
      });

      await loadLocalTracksFromDb();
      if (document.getElementById('tab-library')?.classList.contains('active')) {
        renderLibraryArea();
      }
      triggerDeviceBlobSave(blob, fileName);
      showToast(`Saved "${track.title}" to device & Offline Library`);
      return true;
    } catch (_) {
      showToast(`Download failed for "${track.title}". Please try again.`);
      return false;
    } finally {
      activeDownloads.delete(track.id);
      refreshDownloadIndicators();
    }
  }

  async function downloadPlaylistToDevice(tracks, label) {
    const list = (tracks || []).filter((t) => !isRadioTrack(t));
    if (!list.length) {
      showToast('No downloadable tracks found in this list.');
      return;
    }
    showToast(`Downloading ${list.length} track(s)${label ? ` from ${label}` : ''}...`);
    let saved = 0;
    for (const t of list) {
      if (await downloadTrackToDevice(t)) saved++;
    }
    showToast(`Saved ${saved}/${list.length} track(s) to device!`);
  }

  // =========================================================================
  // REAL WEB AUDIO DSP ENGINE (10-Band EQ + Knobs + Reverb + M/S + Pitch Worklet + L/R Meters)
  // =========================================================================
  function buildImpulseResponse(ctx, seconds = 2.5, roomSize = 0.62) {
    const dur = Math.max(0.4, Math.min(8.0, Number(seconds) || 2.5));
    const room = Math.max(0.2, Math.min(1.0, Number(roomSize) || 0.62));
    const len = Math.floor(ctx.sampleRate * dur);
    const impulse = ctx.createBuffer(2, len, ctx.sampleRate);
    const decayPower = 3.2 - room * 1.35;
    const preDelayFrames = Math.floor(ctx.sampleRate * (0.004 + room * 0.022));
    for (let ch = 0; ch < 2; ch++) {
      const d = impulse.getChannelData(ch);
      for (let i = 0; i < len; i++) {
        if (i < preDelayFrames) {
          d[i] = 0;
        } else {
          const t = (i - preDelayFrames) / Math.max(1, len - preDelayFrames);
          const env = Math.pow(1 - t, decayPower);
          const early = i < preDelayFrames + ctx.sampleRate * 0.045 && (i % (ch === 0 ? 197 : 241) === 0) ? 0.85 : 0;
          d[i] = ((Math.random() * 2 - 1) * 0.72 + early) * env;
        }
      }
    }
    return impulse;
  }

  function rebuildReverbImpulseIfNeeded() {
    if (!audioCtx || !reverbConvolver) return;
    const sig = `${reverbDecay.toFixed(2)}|${reverbRoomSize.toFixed(2)}`;
    if (sig === lastImpulseSig) return;
    lastImpulseSig = sig;
    reverbConvolver.buffer = buildImpulseResponse(audioCtx, reverbDecay, reverbRoomSize);
  }

  async function ensurePitchWorklet(ctx) {
    if (pitchWorkletAttempted || !ctx?.audioWorklet) return;
    pitchWorkletAttempted = true;
    try {
      const workletCode = `
        class MuxisPitchShifterProcessor extends AudioWorkletProcessor {
          static get parameterDescriptors() {
            return [
              { name: 'pitchRatio', defaultValue: 1.0, minValue: 0.5, maxValue: 2.0, automationRate: 'k-rate' },
              { name: 'bypass', defaultValue: 1.0, minValue: 0.0, maxValue: 1.0, automationRate: 'k-rate' }
            ];
          }
          constructor() {
            super();
            this.bufSize = 8192;
            this.grainSize = 2048;
            this.bufL = new Float32Array(this.bufSize);
            this.bufR = new Float32Array(this.bufSize);
            this.writePos = 0;
            this.phase0 = 0.0;
            this.phase1 = 0.5;
          }
          _readSample(buf, delaySamples) {
            const mask = this.bufSize - 1;
            const pos = (this.writePos - delaySamples + this.bufSize * 2) % this.bufSize;
            const i0 = Math.floor(pos) & mask;
            const i1 = (i0 + 1) & mask;
            const frac = pos - Math.floor(pos);
            return buf[i0] * (1.0 - frac) + buf[i1] * frac;
          }
          process(inputs, outputs, parameters) {
            const inp = inputs[0];
            const out = outputs[0];
            if (!inp || !out || !out.length) return true;
            const inL = inp[0];
            const inR = inp[1] || inp[0];
            const outL = out[0];
            const outR = out[1] || out[0];
            if (!inL) return true;
            const ratioArr = parameters.pitchRatio;
            const bypassArr = parameters.bypass;
            const pitchRatio = Math.max(0.5, Math.min(2.0, ratioArr ? ratioArr[0] : 1.0));
            const bypass = (bypassArr && bypassArr[0] > 0.5) || Math.abs(pitchRatio - 1.0) < 0.002;
            const step = (1.0 - pitchRatio) / this.grainSize;
            const n = inL.length;
            const mask = this.bufSize - 1;
            for (let i = 0; i < n; i++) {
              const sL = inL[i];
              const sR = inR ? inR[i] : sL;
              this.bufL[this.writePos] = sL;
              this.bufR[this.writePos] = sR;
              if (bypass) {
                outL[i] = sL;
                if (outR && outR !== outL) outR[i] = sR;
              } else {
                const w0 = 0.5 - 0.5 * Math.cos(6.283185307 * this.phase0);
                const w1 = 0.5 - 0.5 * Math.cos(6.283185307 * this.phase1);
                const d0 = 32 + this.phase0 * this.grainSize;
                const d1 = 32 + this.phase1 * this.grainSize;
                const yL = this._readSample(this.bufL, d0) * w0 + this._readSample(this.bufL, d1) * w1;
                const yR = this._readSample(this.bufR, d0) * w0 + this._readSample(this.bufR, d1) * w1;
                outL[i] = yL;
                if (outR && outR !== outL) outR[i] = yR;
                this.phase0 = (this.phase0 + step + 10.0) % 1.0;
                this.phase1 = (this.phase1 + step + 10.0) % 1.0;
              }
              this.writePos = (this.writePos + 1) & mask;
            }
            return true;
          }
        }
        registerProcessor('muxis-pitch-shifter', MuxisPitchShifterProcessor);
      `;
      const blob = new Blob([workletCode], { type: 'application/javascript' });
      const url = URL.createObjectURL(blob);
      await ctx.audioWorklet.addModule(url);
      URL.revokeObjectURL(url);
      pitchWorkletNode = new AudioWorkletNode(ctx, 'muxis-pitch-shifter', {
        numberOfInputs: 1,
        numberOfOutputs: 1,
        outputChannelCount: [2],
      });
      if (masterGain && analyser) {
        masterGain.disconnect();
        masterGain.connect(pitchWorkletNode);
        pitchWorkletNode.connect(analyser);
        pitchWorkletReady = true;
        applyDspParameters();
        syncAdvancedCapabilities();
      }
    } catch (_) {
      pitchWorkletReady = false;
      syncAdvancedCapabilities();
    }
  }

  function ensureWebAudioGraphForLocal() {
    if (!audioCtx) {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx) return;
      audioCtx = new Ctx();

      const src = audioCtx.createMediaElementSource(localAudio);
      preAnalyser = audioCtx.createAnalyser();
      preAnalyser.fftSize = 256;
      src.connect(preAnalyser);

      preampGain = audioCtx.createGain();
      masterGain = audioCtx.createGain();
      bassShelf = audioCtx.createBiquadFilter(); bassShelf.type = 'lowshelf'; bassShelf.frequency.value = 80;
      trebleShelf = audioCtx.createBiquadFilter(); trebleShelf.type = 'highshelf'; trebleShelf.frequency.value = 10000;

      eqFilters = EQ_BANDS.map((freq, idx) => {
        const f = audioCtx.createBiquadFilter();
        f.type = idx === 0 ? 'lowshelf' : (idx === EQ_BANDS.length - 1 ? 'highshelf' : 'peaking');
        f.frequency.value = freq; f.Q.value = 1.25;
        return f;
      });

      // Chain: src -> preamp -> bass -> treble -> 10 EQ bands
      let node = src;
      node.connect(preampGain); node = preampGain;
      node.connect(bassShelf); node = bassShelf;
      node.connect(trebleShelf); node = trebleShelf;
      eqFilters.forEach((f) => { node.connect(f); node = f; });

      // Mid-Side Karaoke Matrix: split stereo -> (normalMix OR (L - atten*R))
      const splitter = audioCtx.createChannelSplitter(2);
      const cutMerger = audioCtx.createChannelMerger(2);
      leftCut = audioCtx.createGain(); rightCut = audioCtx.createGain();
      normalGain = audioCtx.createGain();
      vocalCutGain = audioCtx.createGain();
      normalMerge = audioCtx.createGain();

      // Normal direct path
      node.connect(normalGain); normalGain.connect(normalMerge);

      // Side-only L-R path cancels center vocals
      node.connect(splitter);
      splitter.connect(cutMerger, 0, 0);
      splitter.connect(rightCut, 1);
      rightCut.connect(cutMerger, 0, 0);
      splitter.connect(cutMerger, 1, 1);
      splitter.connect(leftCut, 0);
      leftCut.connect(cutMerger, 0, 1);
      cutMerger.connect(vocalCutGain);
      vocalCutGain.connect(normalMerge);

      // M-S Stereo Widener path for Spatial knob
      sideWidthGain = audioCtx.createGain();
      cutMerger.connect(sideWidthGain);

      // Dry vs Spatial Reverb Wet Mix -> Master Output Gain
      dryGain = audioCtx.createGain();
      reverbGain = audioCtx.createGain();
      reverbConvolver = audioCtx.createConvolver();
      rebuildReverbImpulseIfNeeded();

      analyser = audioCtx.createAnalyser(); analyser.fftSize = 1024; analyser.smoothingTimeConstant = 0.78;
      analyserL = audioCtx.createAnalyser(); analyserL.fftSize = 512;
      analyserR = audioCtx.createAnalyser(); analyserR.fftSize = 512;
      const stereoSplitter = audioCtx.createChannelSplitter(2);
      const outMerger = audioCtx.createChannelMerger(2);

      normalMerge.connect(dryGain); dryGain.connect(masterGain);
      sideWidthGain.connect(masterGain);
      normalMerge.connect(reverbConvolver); reverbConvolver.connect(reverbGain); reverbGain.connect(masterGain);

      masterGain.connect(analyser);
      analyser.connect(stereoSplitter);
      stereoSplitter.connect(analyserL, 0);
      stereoSplitter.connect(analyserR, 1);
      analyserL.connect(outMerger, 0, 0);
      analyserR.connect(outMerger, 0, 1);
      outMerger.connect(audioCtx.destination);

      preTimeBuf = new Float32Array(preAnalyser.fftSize);
      leftTimeBuf = new Float32Array(analyserL.fftSize);
      rightTimeBuf = new Float32Array(analyserR.fftSize);
      fftBinsBuf = new Uint8Array(analyser.frequencyBinCount);

      ensurePitchWorklet(audioCtx);
    }
    if (audioCtx.state === 'suspended') audioCtx.resume().catch(() => {});
    applyDspParameters();
  }

  function smoothAudioParam(param, val, tc = 0.016) {
    if (!param || !audioCtx) return;
    try {
      param.setTargetAtTime(val, audioCtx.currentTime, tc);
    } catch (_) {
      param.value = val;
    }
  }

  function applyDspParameters() {
    const effectiveSlowFactor = isSlowedReverb ? (1.0 - slowedDepth * 0.24) : 1.0;
    const tempoRate = Math.max(0.35, Math.min(2.5, (eqEnabled ? playbackSpeed : 1.0) * effectiveSlowFactor));

    if (pitchWorkletReady && pitchWorkletNode) {
      localAudio.playbackRate = tempoRate;
      try { localAudio.preservesPitch = true; } catch (_) {}
      const pRatio = eqEnabled ? Math.pow(2, pitchSemitones / 12) : 1.0;
      const pParam = pitchWorkletNode.parameters.get('pitchRatio');
      const bParam = pitchWorkletNode.parameters.get('bypass');
      smoothAudioParam(pParam, Math.max(0.5, Math.min(2.0, pRatio)), 0.018);
      if (bParam) bParam.value = (!eqEnabled || Math.abs(pitchSemitones) < 0.05) ? 1.0 : 0.0;
      streamAudio.playbackRate = Math.max(0.25, Math.min(3.5, tempoRate * Math.pow(2, pitchSemitones / 12)));
      try { streamAudio.preservesPitch = !isSlowedReverb && Math.abs(pitchSemitones) < 0.05; } catch (_) {}
    } else {
      const combinedRate = Math.max(0.25, Math.min(3.5, tempoRate * (eqEnabled ? Math.pow(2, pitchSemitones / 12) : 1.0)));
      localAudio.playbackRate = combinedRate;
      streamAudio.playbackRate = combinedRate;
      const preserve = !isSlowedReverb && Math.abs(pitchSemitones) < 0.05;
      try { localAudio.preservesPitch = preserve; streamAudio.preservesPitch = preserve; } catch (_) {}
    }

    if (audioCtx) {
      eqFilters.forEach((f, idx) => { smoothAudioParam(f.gain, eqEnabled ? eqGains[idx] : 0, 0.015); });
      smoothAudioParam(bassShelf.gain, eqEnabled ? bassBoost * 9 : 0, 0.018);
      smoothAudioParam(trebleShelf.gain, eqEnabled ? trebleBoost * 9 : 0, 0.018);
      smoothAudioParam(preampGain.gain, eqEnabled ? Math.pow(10, preampDb / 20) : 1, 0.016);
      if (masterGain) smoothAudioParam(masterGain.gain, eqEnabled ? Math.pow(10, masterGainDb / 20) : 1, 0.016);
      if (sideWidthGain) smoothAudioParam(sideWidthGain.gain, eqEnabled ? spatialBoost * 0.42 : 0, 0.02);

      if (eqEnabled && isKaraoke) {
        smoothAudioParam(normalGain.gain, 1 - vocalAttenuation, 0.02);
        smoothAudioParam(vocalCutGain.gain, vocalAttenuation, 0.02);
        leftCut.gain.value = -1;
        rightCut.gain.value = -1;
      } else {
        smoothAudioParam(normalGain.gain, 1, 0.02);
        smoothAudioParam(vocalCutGain.gain, 0, 0.02);
      }

      rebuildReverbImpulseIfNeeded();
      const reverbActive = eqEnabled && (isReverb || isSlowedReverb);
      if (reverbActive) {
        const wet = Math.max(0, Math.min(1, isSlowedReverb ? Math.max(reverbMix, 0.35 + slowedDepth * 0.25) : reverbMix));
        smoothAudioParam(dryGain.gain, Math.max(0.32, 1.0 - wet * 0.48), 0.022);
        smoothAudioParam(reverbGain.gain, wet, 0.022);
      } else {
        smoothAudioParam(dryGain.gain, 1.0, 0.022);
        smoothAudioParam(reverbGain.gain, 0, 0.022);
      }
    }

    drawResponseAnalyzer();
    updateClipAndStatusBadges();
    saveStudioPersistence();
  }

  // =========================================================================
  // PLAYBACK ENGINE & SYNCED LYRICS
  // =========================================================================
  const SVG_SHUFFLE = '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M10.59 9.17 5.41 4 4 5.41l5.17 5.17 1.42-1.41zM14.5 4l2.04 2.04L4 18.59 5.41 20 17.96 7.46 20 9.5V4h-5.5zm.33 9.41-1.41 1.41 3.13 3.13L14.5 20H20v-5.5l-2.04 2.04-3.13-3.13z"/></svg>';
  const SVG_REPEAT = '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4z"/></svg>';
  const SVG_REPEAT_ONE = '<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4zm-4-2V9h-1l-2 1v1h1.5v4H13z"/></svg>';

  function rebuildShuffleOrder(anchorIdx = 0) {
    shuffleOrder = [];
    if (!queue.length) { shuffleCursor = 0; return; }
    const anchor = Math.max(0, Math.min(queue.length - 1, anchorIdx));
    const rest = [];
    for (let i = 0; i < queue.length; i++) if (i !== anchor) rest.push(i);
    for (let i = rest.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [rest[i], rest[j]] = [rest[j], rest[i]];
    }
    shuffleOrder = [anchor, ...rest];
    shuffleCursor = 0;
  }

  function recordSessionTaste(track) {
    const artist = String(track?.artist || '').replace(/[,&/].*$/, '').trim();
    if (!artist || /^muxis|unknown artist$/i.test(artist)) return;
    sessionRecentArtists = [artist, ...sessionRecentArtists.filter((a) => a.toLowerCase() !== artist.toLowerCase())].slice(0, 6);
  }

  function resolveDirectStreamUrl(track) {
    if (!track) return '';
    if (track.url || track.streamUrl) return track.url || track.streamUrl;
    const metaQ = `${track.title ? `&title=${encodeURIComponent(track.title)}` : ''}${track.artist ? `&artist=${encodeURIComponent(track.artist)}` : ''}`;
    if (track.id && String(track.id).startsWith('yt-')) {
      return `${WORKER_URL}/api/stream/yt/audio?videoId=${encodeURIComponent(String(track.id).replace(/^yt-/, ''))}${metaQ}`;
    }
    if (track.id && String(track.id).startsWith('sc-')) {
      return `${WORKER_URL}/api/stream/soundcloud/stream?trackId=${encodeURIComponent(track.id)}${metaQ}`;
    }
    return '';
  }

  function getUpcomingQueueIndices(count = 2) {
    if (!queue.length) return [];
    const curIdx = currentTrack ? queue.findIndex((t) => t.id === currentTrack.id) : 0;
    const out = [];
    if (isShuffle && shuffleOrder.length === queue.length) {
      for (let step = 1; step <= count; step++) {
        const c = shuffleCursor + step;
        if (c < shuffleOrder.length) out.push(shuffleOrder[c]);
      }
    } else {
      for (let step = 1; step <= count; step++) {
        const idx = curIdx + step;
        if (idx >= 0 && idx < queue.length) out.push(idx);
      }
    }
    return out;
  }

  function preloadUpcomingTracks() {
    if (navigator.onLine === false) return;
    const indices = getUpcomingQueueIndices(2);
    indices.forEach((qIdx, slot) => {
      const tr = queue[qIdx];
      if (!tr || !tr.id || prefetchedTrackIds.has(tr.id) || isRadioTrack(tr) || findOfflineBlobTrack(tr)) return;
      const warmUrl = resolveDirectStreamUrl(tr);
      if (!warmUrl || !warmUrl.startsWith('http')) return;
      prefetchedTrackIds.add(tr.id);
      if (prefetchedTrackIds.size > 40) {
        const first = prefetchedTrackIds.values().next().value;
        prefetchedTrackIds.delete(first);
      }
      setTimeout(() => {
        try {
          const el = preloadAudioPool[slot % preloadAudioPool.length];
          el.src = warmUrl;
          el.load();
        } catch (_) {}
      }, 800 + slot * 900);
    });
  }

  function clearStallWatchdog() {
    if (stallWatchdogTimer) { clearTimeout(stallWatchdogTimer); stallWatchdogTimer = null; }
  }

  function armStallWatchdog() {
    clearStallWatchdog();
    if (userExplicitlyPaused || !currentTrack || isRadioTrack(currentTrack)) return;
    stallWatchdogTimer = setTimeout(() => {
      if (userExplicitlyPaused || !activeAudio || activeAudio.paused || activeAudio.readyState >= 3) return;
      if (Date.now() - lastAutoAdvanceAt < 1800) return;
      if (consecutiveStreamErrors < 3 && queue.length > 1) {
        consecutiveStreamErrors++;
        lastAutoAdvanceAt = Date.now();
        showToast('Network slow — moving to next track...');
        playNext(false);
      }
    }, 11000);
  }

  async function populateRadioRecommendations(seed) {
    if (!seed || radioFetchInFlight) return;
    radioFetchInFlight = true;
    try {
      const cleanArtist = String(seed.artist || '').replace(/[,&/].*$/, '').trim();
      const queries = [];
      if (cleanArtist && !/^muxis|unknown artist$/i.test(cleanArtist)) queries.push(`${cleanArtist} popular hits mix`);
      if (seed.title) queries.push(`${seed.title} similar songs`);
      if (sessionRecentArtists.length > 1) queries.push(`${sessionRecentArtists[1]} best songs`);

      const existingIds = new Set(queue.map((t) => t.id));
      const additions = [];
      const isSc = String(seed.id || '').startsWith('sc-') || seed.source === 'soundcloud';
      for (const q of queries) {
        if (additions.length >= 14) break;
        const ep = isSc
          ? `${WORKER_URL}/api/stream/soundcloud/search?q=${encodeURIComponent(q)}`
          : `${WORKER_URL}/api/stream/yt/search?q=${encodeURIComponent(q)}`;
        try {
          const r = await fetch(ep);
          if (!r.ok) continue;
          const items = ((await r.json()).tracks || []).filter(isPlayableStreamItem).map(mapStreamItem);
          for (const t of items) {
            if (!t.id || t.id === seed.id || existingIds.has(t.id)) continue;
            existingIds.add(t.id);
            additions.push(t);
            if (additions.length >= 14) break;
          }
        } catch (_) {}
      }
      if (radioAutoplayEnabled && additions.length) {
        queue = [...queue, ...additions];
        if (isShuffle) {
          const curIdx = currentTrack ? Math.max(0, queue.findIndex((t) => t.id === currentTrack.id)) : 0;
          rebuildShuffleOrder(curIdx);
        }
        renderNpQueue();
        preloadUpcomingTracks();
      }
    } finally {
      radioFetchInFlight = false;
    }
  }

  async function playTrackWithRadio(seed) {
    radioAutoplayEnabled = true;
    consecutiveStreamErrors = 0;
    await playTrack(seed, [seed], true);
    populateRadioRecommendations(seed);
  }

  async function playTrack(track, trackQueue, recordShuffle = true) {
    userExplicitlyPaused = false;
    clearStallWatchdog();
    if (trackQueue && trackQueue.length) {
      queue = [...trackQueue];
      consecutiveStreamErrors = 0;
      if (trackQueue.length > 1) radioAutoplayEnabled = false;
      const startIdx = Math.max(0, queue.findIndex((t) => t.id === track?.id));
      if (isShuffle) rebuildShuffleOrder(startIdx);
      else { shuffleOrder = []; shuffleCursor = 0; }
    } else if (isShuffle && recordShuffle && queue.length) {
      const idx = Math.max(0, queue.findIndex((t) => t.id === track?.id));
      const pos = shuffleOrder.indexOf(idx);
      if (shuffleOrder.length !== queue.length || pos < 0) rebuildShuffleOrder(idx);
      else shuffleCursor = pos;
    }
    currentTrack = track;
    recordSessionTaste(track);
    localAudio.pause(); streamAudio.pause();
    if (activeObjectUrl) { URL.revokeObjectURL(activeObjectUrl); activeObjectUrl = null; }

    let playUrl = track.url || track.streamUrl || '';
    const offlineEntry = findOfflineBlobTrack(track);
    if (offlineEntry?.blob) {
      activeObjectUrl = URL.createObjectURL(offlineEntry.blob);
      playUrl = activeObjectUrl;
    }

    const metaQ = `${track.title ? `&title=${encodeURIComponent(track.title)}` : ''}${track.artist ? `&artist=${encodeURIComponent(track.artist)}` : ''}`;
    if (!playUrl && track.id && track.id.startsWith('yt-')) {
      showToast('Resolving YouTube audio stream...');
      playUrl = `${WORKER_URL}/api/stream/yt/audio?videoId=${encodeURIComponent(track.id.replace(/^yt-/, ''))}${metaQ}`;
    } else if (!playUrl && track.id && track.id.startsWith('sc-')) {
      showToast('Resolving SoundCloud audio...');
      playUrl = `${WORKER_URL}/api/stream/soundcloud/stream?trackId=${encodeURIComponent(track.id)}${metaQ}`;
    } else if (!playUrl && (track.source === 'spotify' || (track.id && track.id.startsWith('sp-')))) {
      showToast('Resolving Spotify Audio Bridge...');
      try {
        const bRes = await fetch(`${WORKER_URL}/api/stream/spotify/bridge?title=${encodeURIComponent(track.title || '')}&artist=${encodeURIComponent(track.artist || '')}`);
        if (bRes.ok) {
          const bData = await bRes.json();
          if (bData.streamUrl) {
            playUrl = bData.streamUrl;
            track.url = playUrl;
          }
        }
      } catch (_) {}
    }

    const useLocalDspGraph = Boolean(
      offlineEntry?.blob || playUrl.startsWith('blob:') || (playUrl && playUrl.startsWith(WORKER_URL))
    );
    if (useLocalDspGraph) {
      if (playUrl.startsWith('http')) localAudio.crossOrigin = 'anonymous';
      else localAudio.removeAttribute('crossorigin');
      ensureWebAudioGraphForLocal();
      activeAudio = localAudio;
    } else {
      activeAudio = streamAudio;
      activeAudio.playbackRate = playbackSpeed;
    }

    activeAudio.src = playUrl;
    document.getElementById('pb-title').textContent = track.title;
    document.getElementById('pb-artist').textContent = track.artist || 'MUXIS';
    const pbImg = document.getElementById('pb-art');
    pbImg.onerror = () => { pbImg.src = '../assets/muxis_app_icon.png'; };
    pbImg.src = track.artwork || track.artworkUrl || '../assets/muxis_app_icon.png';
    document.getElementById('np-big-title').textContent = track.title;
    const subParts = [track.artist || 'MUXIS'];
    if (track.album) subParts.push(track.album);
    document.getElementById('np-big-artist').textContent = subParts.join(' • ');
    const srcTagEl = document.getElementById('np-source-tag');
    if (srcTagEl) {
      const srcStr = String(track.source || (isRadioTrack(track) ? 'radio' : (String(track.id || '').startsWith('yt-') ? 'youtube' : (String(track.id || '').startsWith('sc-') ? 'soundcloud' : (String(track.id || '').startsWith('sp-') ? 'spotify' : 'local'))))).toLowerCase();
      const srcBadge = srcStr === 'youtube' ? 'YOUTUBE MUSIC' : (srcStr === 'spotify' ? 'SPOTIFY BRIDGE' : (srcStr === 'soundcloud' ? 'SOUNDCLOUD' : (srcStr === 'radio' ? 'LIVE RADIO' : (track.audioFormat ? String(track.audioFormat).toUpperCase() : 'LOCAL HI-RES'))));
      srcTagEl.textContent = srcBadge;
      const npEl = document.getElementById('aurora-now-playing');
      if (npEl) {
        npEl.style.setProperty('--np-accent', srcStr === 'youtube' ? '#ff2d55' : (srcStr === 'spotify' ? '#1db954' : (srcStr === 'soundcloud' ? '#ff5500' : (srcStr === 'radio' ? '#00e5ff' : 'var(--accent)'))));
      }
    }
    const bigImg = document.getElementById('np-big-art');
    const ambImg = document.getElementById('np-ambient-art');
    const artSrc = track.artwork || track.artworkUrl || '../assets/muxis_app_icon.png';
    bigImg.onerror = () => { bigImg.src = '../assets/muxis_app_icon.png'; };
    bigImg.src = artSrc;
    if (ambImg) {
      ambImg.onerror = () => { ambImg.src = '../assets/muxis_app_icon.png'; };
      ambImg.src = artSrc;
    }
    updateFavButtonState();
    updateDownloadButtonState();
    updateClipAndStatusBadges();
    if (typeof window._syncNpLayoutMode === 'function') window._syncNpLayoutMode();

    const finishStarted = () => {
      consecutiveStreamErrors = 0;
      clearStallWatchdog();
      updatePlayButtons(true);
      updateMediaSession(track);
      recordHistory(track);
      highlightCurrentTrack();
      fetchSyncedLyricsForTrack(track);
      renderNpQueue();
      kickVuMeters();
      preloadUpcomingTracks();
      if (radioAutoplayEnabled) {
        const curIdx = queue.findIndex((t) => t.id === track.id);
        if (curIdx >= 0 && queue.length - curIdx <= 3) populateRadioRecommendations(track);
      }
    };

    try {
      await activeAudio.play();
      finishStarted();
    } catch (_) {
      // Seamless fallback if an external CORS redirect blocks MediaElementSource on localAudio
      if (activeAudio === localAudio && !offlineEntry?.blob && playUrl) {
        try {
          localAudio.pause();
          activeAudio = streamAudio;
          streamAudio.src = playUrl;
          await streamAudio.play();
          finishStarted();
          return;
        } catch (_) {}
      }
      if (!track.blob && track.id?.startsWith('yt-') && !track._bridgedRetry) {
        try {
          const br = await fetch(`${WORKER_URL}/api/stream/spotify/bridge?title=${encodeURIComponent(track.title || '')}&artist=${encodeURIComponent(track.artist || '')}`);
          if (br.ok) {
            const bd = await br.json();
            if (bd.streamUrl) {
              track._bridgedRetry = true;
              track.url = bd.streamUrl;
              if (bd.streamUrl.startsWith(WORKER_URL)) {
                localAudio.crossOrigin = 'anonymous';
                ensureWebAudioGraphForLocal();
                activeAudio = localAudio;
              } else {
                activeAudio = streamAudio;
              }
              activeAudio.src = bd.streamUrl;
              await activeAudio.play();
              finishStarted();
              showToast('Playing via Open Audio Bridge');
              return;
            }
          }
        } catch (_) {}
      }
      if (consecutiveStreamErrors < 3 && queue.length > 1 && !userExplicitlyPaused && Date.now() - lastAutoAdvanceAt > 1200) {
        consecutiveStreamErrors++;
        lastAutoAdvanceAt = Date.now();
        showToast('Skipping unavailable stream...');
        setTimeout(() => { if (!userExplicitlyPaused) playNext(false); }, 800);
        return;
      }
      showToast(track.id?.startsWith('yt-') ? 'Stream unavailable on this track; try another song or Search' : 'Tap play again to start audio');
    }
  }

  function updatePlayButtons(isPlaying) {
    const sym = isPlaying ? '&#10074;&#10074;' : '&#9654;';
    document.getElementById('pb-play-btn').innerHTML = sym;
    document.getElementById('np-play-btn').innerHTML = sym;
    const diPlay = document.getElementById('di-play-btn');
    if (diPlay) diPlay.innerHTML = sym;
    document.getElementById('muxis-dynamic-island')?.classList.toggle('playing', Boolean(isPlaying));
    const specLbl = document.getElementById('np-spectrum-status-text');
    if (specLbl) specLbl.textContent = isPlaying ? 'STUDIO SPECTRUM ACTIVE' : 'STUDIO SPECTRUM STANDBY';
  }

  function updateMediaSession(track) {
    if (!('mediaSession' in navigator)) return;
    navigator.mediaSession.metadata = new MediaMetadata({
      title: track.title, artist: track.artist || 'MUXIS', album: track.album || 'MUXIS Audio',
      artwork: [{ src: track.artwork || track.artworkUrl || 'icons/icon-512.png', sizes: '512x512', type: 'image/png' }]
    });
    navigator.mediaSession.setActionHandler('play', () => { userExplicitlyPaused = false; activeAudio.play().catch(() => {}); });
    navigator.mediaSession.setActionHandler('pause', () => { userExplicitlyPaused = true; activeAudio.pause(); });
    navigator.mediaSession.setActionHandler('nexttrack', () => playNext(true));
    navigator.mediaSession.setActionHandler('previoustrack', playPrev);
    try {
      navigator.mediaSession.setActionHandler('seekto', (d) => {
        if (d.seekTime != null && Number.isFinite(d.seekTime)) activeAudio.currentTime = Math.max(0, d.seekTime);
      });
      navigator.mediaSession.setActionHandler('seekbackward', () => { activeAudio.currentTime = Math.max(0, activeAudio.currentTime - 10); });
      navigator.mediaSession.setActionHandler('seekforward', () => { activeAudio.currentTime = Math.min(activeAudio.duration || Infinity, activeAudio.currentTime + 10); });
    } catch (_) {}
  }

  function playNext(manual = true) {
    if (!queue.length) return;
    if (repeatMode === 'one' && !manual && currentTrack) { activeAudio.currentTime = 0; activeAudio.play().catch(() => {}); return; }
    if (isShuffle && queue.length > 1) {
      const curIdx = currentTrack ? Math.max(0, queue.findIndex((t) => t.id === currentTrack.id)) : 0;
      if (shuffleOrder.length !== queue.length) rebuildShuffleOrder(curIdx);
      const nextCursor = shuffleCursor + 1;
      if (nextCursor >= shuffleOrder.length) {
        if (!manual && repeatMode === 'off') return;
        rebuildShuffleOrder(curIdx);
        shuffleCursor = shuffleOrder.length > 1 ? 1 : 0;
      } else {
        shuffleCursor = nextCursor;
      }
      playTrack(queue[shuffleOrder[shuffleCursor]] || queue[0], null, false);
      return;
    }
    const idx = currentTrack ? queue.findIndex((t) => t.id === currentTrack.id) : -1;
    if (idx + 1 >= queue.length && repeatMode === 'off' && !manual) return;
    playTrack(queue[(idx + 1) % queue.length]);
  }

  function playPrev() {
    if (!queue.length) return;
    if (activeAudio && activeAudio.currentTime > 3) {
      activeAudio.currentTime = 0;
      return;
    }
    if (isShuffle && queue.length > 1) {
      const curIdx = currentTrack ? Math.max(0, queue.findIndex((t) => t.id === currentTrack.id)) : 0;
      if (shuffleOrder.length !== queue.length) rebuildShuffleOrder(curIdx);
      shuffleCursor = shuffleCursor > 0 ? shuffleCursor - 1 : shuffleOrder.length - 1;
      playTrack(queue[shuffleOrder[shuffleCursor]] || queue[0], null, false);
      return;
    }
    const idx = currentTrack ? queue.findIndex((t) => t.id === currentTrack.id) : 0;
    playTrack(queue[(idx - 1 + queue.length) % queue.length]);
  }

  function fmtTime(sec) {
    if (!sec || !Number.isFinite(sec)) return '0:00';
    const m = Math.floor(sec / 60);
    const s = Math.floor(sec % 60);
    return `${m}:${s < 10 ? '0' : ''}${s}`;
  }

  let footerWaveSeekFrac = null;
  function initFooterWaveformBar() {
    const canvas = document.getElementById('pb-wave-canvas');
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const waveBuf = new Uint8Array(256);
    let raf = 0;
    let running = true;

    const sampleProgress = () => {
      if (footerWaveSeekFrac !== null) return Math.max(0, Math.min(1, footerWaveSeekFrac));
      const dur = activeAudio.duration && Number.isFinite(activeAudio.duration) ? activeAudio.duration : 0;
      return dur > 0 ? Math.max(0, Math.min(1, activeAudio.currentTime / dur)) : 0;
    };

    const draw = () => {
      if (!running) return;
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const w = canvas.clientWidth;
      const h = canvas.clientHeight;
      if (w > 0 && h > 0) {
        if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
          canvas.width = Math.max(1, Math.round(w * dpr));
          canvas.height = Math.max(1, Math.round(h * dpr));
        }
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, w, h);

        const styles = getComputedStyle(document.documentElement);
        const accent = styles.getPropertyValue('--accent').trim() || '#00ff88';
        const isLight = document.documentElement.getAttribute('data-color-mode') === 'light';
        const playing = !activeAudio.paused && !activeAudio.ended;
        const frac = sampleProgress();
        const activeX = frac * w;
        const now = performance.now();
        let hasLiveWave = false;
        if (playing && analyser) {
          try {
            analyser.getByteTimeDomainData(waveBuf);
            hasLiveWave = true;
          } catch (_) { hasLiveWave = false; }
        }

        const n = 120;
        const maxAmp = h * 0.36;
        const sampleY = (i) => {
          const norm = i / n;
          const env = Math.sin(norm * Math.PI);
          let v = 0;
          if (hasLiveWave) {
            const idx = Math.floor(norm * (waveBuf.length - 1));
            v = ((waveBuf[idx] - 128) / 128) * 1.45;
          } else if (playing) {
            v = (Math.sin(norm * 26 - now / 360) * 0.58 + Math.sin(norm * 54 + now / 250) * 0.24) * (0.28 + 0.72 * env);
          } else {
            v = Math.sin(norm * 20 + now / 900) * 0.22 * env;
          }
          return h * 0.5 + Math.max(-1, Math.min(1, v)) * maxAmp;
        };

        // 1. Unplayed subtle guide oscilloscope line
        ctx.beginPath();
        ctx.lineWidth = 1.4;
        ctx.strokeStyle = isLight ? 'rgba(11, 19, 36, 0.20)' : 'rgba(255, 255, 255, 0.20)';
        ctx.shadowBlur = 0;
        let startedUnplayed = false;
        for (let i = 0; i <= n; i++) {
          const x = (i / n) * w;
          if (x < activeX) continue;
          const y = sampleY(i);
          if (!startedUnplayed) { ctx.moveTo(x, y); startedUnplayed = true; }
          else ctx.lineTo(x, y);
        }
        ctx.stroke();

        // 2. Electric glowing played oscilloscope line (PlayerDock.tsx style)
        if (activeX > 1) {
          ctx.beginPath();
          ctx.lineWidth = 1.9;
          ctx.lineCap = 'round';
          ctx.lineJoin = 'round';
          ctx.strokeStyle = accent;
          ctx.shadowColor = accent;
          ctx.shadowBlur = 8;
          for (let i = 0; i <= n; i++) {
            const x = (i / n) * w;
            if (x > activeX) {
              const clampedI = frac * n;
              ctx.lineTo(activeX, sampleY(clampedI));
              break;
            }
            const y = sampleY(i);
            if (i === 0) ctx.moveTo(x, y);
            else ctx.lineTo(x, y);
          }
          ctx.stroke();
        }

        // 3. Glowing playhead dot on the wave curve
        const dotX = Math.max(4, Math.min(w - 4, activeX));
        const dotY = sampleY(frac * n);
        ctx.beginPath();
        ctx.arc(dotX, dotY, playing ? 3.8 : 3.2, 0, Math.PI * 2);
        ctx.fillStyle = accent;
        ctx.shadowColor = accent;
        ctx.shadowBlur = 10;
        ctx.fill();
        ctx.shadowBlur = 0;
      }
      if (!reduce) raf = requestAnimationFrame(draw);
    };

    document.addEventListener('visibilitychange', () => {
      if (document.hidden) { running = false; cancelAnimationFrame(raf); }
      else if (!reduce) { running = true; raf = requestAnimationFrame(draw); }
    });
    if (reduce) draw();
    else raf = requestAnimationFrame(draw);
  }

  function initAudioControls() {
    let isSeekingNp = false;
    const toggle = () => {
      if (audioCtx && audioCtx.state === 'suspended') audioCtx.resume().catch(() => {});
      if (!currentTrack && queue.length) { playTrack(queue[0], queue); return; }
      if (currentTrack && !activeAudio.currentSrc) { playTrack(currentTrack, queue); return; }
      if (activeAudio.paused) activeAudio.play().catch(() => {}); else activeAudio.pause();
    };
    document.getElementById('pb-play-btn')?.addEventListener('click', (e) => { e.stopPropagation(); toggle(); });
    document.getElementById('np-play-btn')?.addEventListener('click', toggle);
    document.getElementById('pb-next-btn')?.addEventListener('click', (e) => { e.stopPropagation(); playNext(); });
    document.getElementById('np-next-btn')?.addEventListener('click', playNext);
    document.getElementById('np-prev-btn')?.addEventListener('click', playPrev);
    document.getElementById('pb-fav-btn')?.addEventListener('click', (e) => {
      e.stopPropagation();
      const target = currentTrack || queue[0];
      if (target) toggleFavorite(target);
    });
    document.getElementById('np-fav-btn')?.addEventListener('click', () => {
      const target = currentTrack || queue[0];
      if (target) toggleFavorite(target);
    });
    document.getElementById('pb-dl-btn')?.addEventListener('click', (e) => {
      e.stopPropagation();
      const target = currentTrack || queue[0];
      if (target) downloadTrackToDevice(target);
    });
    const pbBar = document.getElementById('mobile-playback-bar');
    const pbStyleSelect = document.getElementById('pb-style-select');
    if (pbBar) {
      const glassModes = ['theme', 'transparent', 'black'];
      const applyPbGlass = (mode) => {
        pbBar.classList.remove('glass-transparent', 'glass-black', 'glass-theme', 'glass-clear', 'glass-solid');
        pbBar.classList.add(`glass-${mode}`);
        if (pbStyleSelect) pbStyleSelect.value = mode;
      };
      const rawGlass = localStorage.getItem('muxis_pb_glass_mode') || 'theme';
      let glassMode = rawGlass === 'clear' ? 'transparent' : (rawGlass === 'solid' ? 'black' : (rawGlass === 'frost' ? 'theme' : rawGlass));
      if (!glassModes.includes(glassMode)) glassMode = 'theme';
      applyPbGlass(glassMode);
      pbStyleSelect?.addEventListener('change', (e) => {
        const nextMode = glassModes.includes(e.target.value) ? e.target.value : 'theme';
        localStorage.setItem('muxis_pb_glass_mode', nextMode);
        applyPbGlass(nextMode);
      });
    }
    const npVolRange = document.getElementById('np-vol-range');
    const npMuteBtn = document.getElementById('np-mute-btn');
    const npVolPct = document.getElementById('np-vol-pct');
    let savedVol = Math.max(0, Math.min(1, Number(localStorage.getItem('muxis_pwa_vol') ?? '1') || 1));
    let isMutedVol = false;
    const syncVolumeUi = () => {
      const eff = isMutedVol ? 0 : savedVol;
      const pctStr = `${Math.round(eff * 100)}%`;
      localAudio.volume = eff;
      streamAudio.volume = eff;
      if (npVolRange) {
        npVolRange.value = String(Math.round(eff * 100));
        npVolRange.style.setProperty('--vol-pct', pctStr);
      }
      if (npVolPct) npVolPct.textContent = pctStr;
      if (npMuteBtn) npMuteBtn.classList.toggle('toggle-on', isMutedVol || eff === 0);
    };
    syncVolumeUi();
    npVolRange?.addEventListener('input', (e) => {
      savedVol = Math.max(0, Math.min(1, Number(e.target.value) / 100));
      isMutedVol = savedVol === 0;
      localStorage.setItem('muxis_pwa_vol', String(savedVol));
      syncVolumeUi();
    });
    npMuteBtn?.addEventListener('click', () => {
      isMutedVol = !isMutedVol;
      if (!isMutedVol && savedVol === 0) savedVol = 0.7;
      syncVolumeUi();
    });
    document.getElementById('np-dl-btn').addEventListener('click', () => { if (currentTrack) downloadTrackToDevice(currentTrack); });
    document.getElementById('np-add-pl-btn').addEventListener('click', () => { if (currentTrack) openPlaylistPicker(currentTrack); });

    const syncTransportModeIcons = () => {
      const shuf = document.getElementById('np-shuffle-btn');
      const rep = document.getElementById('np-repeat-btn');
      if (shuf) {
        shuf.innerHTML = SVG_SHUFFLE;
        shuf.classList.toggle('toggle-on', isShuffle);
        shuf.setAttribute('aria-pressed', String(isShuffle));
      }
      if (rep) {
        rep.innerHTML = repeatMode === 'one' ? SVG_REPEAT_ONE : SVG_REPEAT;
        rep.classList.toggle('toggle-on', repeatMode !== 'off');
        rep.title = `Repeat: ${repeatMode}`;
      }
    };
    syncTransportModeIcons();
    document.getElementById('np-shuffle-btn').addEventListener('click', () => {
      isShuffle = !isShuffle;
      if (isShuffle && queue.length) {
        const curIdx = currentTrack ? Math.max(0, queue.findIndex((t) => t.id === currentTrack.id)) : 0;
        rebuildShuffleOrder(curIdx);
        preloadUpcomingTracks();
      } else {
        shuffleOrder = [];
        shuffleCursor = 0;
      }
      syncTransportModeIcons();
      showToast(isShuffle ? 'Shuffle On' : 'Shuffle Off');
    });
    document.getElementById('np-repeat-btn').addEventListener('click', () => {
      repeatMode = repeatMode === 'all' ? 'one' : (repeatMode === 'one' ? 'off' : 'all');
      syncTransportModeIcons();
      showToast(`Repeat: ${repeatMode}`);
    });

    [localAudio, streamAudio].forEach((el) => {
      el.addEventListener('play', () => { if (el === activeAudio) { userExplicitlyPaused = false; clearStallWatchdog(); updatePlayButtons(true); kickVuMeters(); } });
      el.addEventListener('pause', () => { if (el === activeAudio) { clearStallWatchdog(); updatePlayButtons(false); kickVuMeters(); } });
      el.addEventListener('ended', () => { if (el === activeAudio) playNext(false); });
      el.addEventListener('waiting', () => { if (el === activeAudio) armStallWatchdog(); });
      el.addEventListener('stalled', () => { if (el === activeAudio) armStallWatchdog(); });
      el.addEventListener('playing', () => { if (el === activeAudio) { consecutiveStreamErrors = 0; clearStallWatchdog(); } });
      el.addEventListener('error', () => {
        if (el !== activeAudio || userExplicitlyPaused || !currentTrack) return;
        clearStallWatchdog();
        if (consecutiveStreamErrors < 3 && queue.length > 1 && Date.now() - lastAutoAdvanceAt > 1200) {
          consecutiveStreamErrors++;
          lastAutoAdvanceAt = Date.now();
          showToast('Stream interrupted — playing next track...');
          setTimeout(() => { if (!userExplicitlyPaused) playNext(false); }, 900);
        }
      });
      el.addEventListener('timeupdate', () => {
        if (el !== activeAudio) return;
        const pct = el.duration && Number.isFinite(el.duration) ? (el.currentTime / el.duration) * 100 : 0;
        const pctStr = `${pct.toFixed(1)}%`;
        const fillEl = document.getElementById('mini-progress-fill');
        const thumbEl = document.getElementById('mini-progress-thumb');
        const zoneEl = document.getElementById('pb-seek-zone');
        if (!zoneEl?.classList.contains('seeking')) {
          if (fillEl) fillEl.style.width = pctStr;
          if (thumbEl) thumbEl.style.left = pctStr;
          if (zoneEl) zoneEl.setAttribute('aria-valuenow', String(Math.round(pct)));
        }
        const pbTimeEl = document.getElementById('pb-time-readout');
        if (pbTimeEl) pbTimeEl.textContent = `${fmtTime(el.currentTime)} / ${fmtTime(el.duration)}`;
        const seekEl = document.getElementById('np-seek-range');
        if (seekEl && !isSeekingNp) {
          seekEl.value = String(Math.round(pct * 10));
          seekEl.style.setProperty('--seek-pct', pctStr);
        }
        document.getElementById('np-cur-time').textContent = fmtTime(el.currentTime);
        document.getElementById('np-tot-time').textContent = fmtTime(el.duration);
        if ('mediaSession' in navigator && navigator.mediaSession.setPositionState && el.duration && Number.isFinite(el.duration)) {
          try { navigator.mediaSession.setPositionState({ duration: el.duration, playbackRate: el.playbackRate || 1, position: Math.min(el.duration, el.currentTime) }); } catch (_) {}
        }
        syncActiveLyricLine(el.currentTime);
      });
    });

    // Lock-screen & network reconnect keep-alive (never pauses unless user asked)
    window.addEventListener('online', () => {
      if (currentTrack && !userExplicitlyPaused && activeAudio && activeAudio.paused && activeAudio.src) {
        activeAudio.play().catch(() => {});
        preloadUpcomingTracks();
      }
    });
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'visible' && currentTrack && !userExplicitlyPaused && activeAudio && activeAudio.paused && activeAudio.src) {
        activeAudio.play().catch(() => {});
      }
    });

    // Persistent Mini-Player Seekable Progress Bar + 09 Velocity Tilt Tooltip
    const pbSeekZone = document.getElementById('pb-seek-zone');
    const pbSeekFill = document.getElementById('mini-progress-fill');
    const pbSeekThumb = document.getElementById('mini-progress-thumb');
    const pbSeekTip = document.getElementById('pb-seek-tooltip');
    if (pbSeekZone) {
      let draggingMini = false;
      let lastClientX = 0;
      const computeFrac = (clientX) => {
        const r = pbSeekZone.getBoundingClientRect();
        return Math.max(0, Math.min(1, (clientX - r.left) / Math.max(1, r.width)));
      };
      const applyMiniVisual = (frac, tiltDeg = 0) => {
        footerWaveSeekFrac = frac;
        const pct = `${(frac * 100).toFixed(1)}%`;
        if (pbSeekFill) pbSeekFill.style.width = pct;
        if (pbSeekThumb) pbSeekThumb.style.left = pct;
        if (pbSeekTip) {
          pbSeekTip.style.left = pct;
          pbSeekTip.style.transform = `translateX(-50%) scale(1) rotate(${tiltDeg.toFixed(1)}deg)`;
          const dur = activeAudio.duration && Number.isFinite(activeAudio.duration) ? activeAudio.duration : 0;
          pbSeekTip.textContent = dur > 0 ? `${fmtTime(frac * dur)} / ${fmtTime(dur)}` : fmtTime(0);
        }
      };
      const commitMiniSeek = (frac) => {
        if (activeAudio.duration && Number.isFinite(activeAudio.duration)) {
          activeAudio.currentTime = frac * activeAudio.duration;
        }
      };
      pbSeekZone.addEventListener('pointerdown', (e) => {
        e.stopPropagation();
        draggingMini = true;
        lastClientX = e.clientX;
        pbSeekZone.classList.add('seeking');
        try { pbSeekZone.setPointerCapture(e.pointerId); } catch (_) {}
        const frac = computeFrac(e.clientX);
        applyMiniVisual(frac, 0);
        commitMiniSeek(frac);
      });
      pbSeekZone.addEventListener('pointermove', (e) => {
        if (!draggingMini) return;
        e.stopPropagation();
        const vx = Math.max(-18, Math.min(18, (e.clientX - lastClientX) * 0.7));
        lastClientX = e.clientX;
        const frac = computeFrac(e.clientX);
        applyMiniVisual(frac, -vx);
      });
      const endMiniDrag = (e) => {
        if (!draggingMini) return;
        draggingMini = false;
        e?.stopPropagation?.();
        const frac = computeFrac(e?.clientX ?? lastClientX);
        commitMiniSeek(frac);
        footerWaveSeekFrac = null;
        pbSeekZone.classList.remove('seeking');
      };
      pbSeekZone.addEventListener('pointerup', endMiniDrag);
      pbSeekZone.addEventListener('pointercancel', endMiniDrag);
      pbSeekZone.addEventListener('touchstart', (e) => { e.stopPropagation(); }, { passive: true });
      pbSeekZone.addEventListener('click', (e) => { e.stopPropagation(); });
      pbSeekZone.addEventListener('keydown', (e) => {
        if (!activeAudio.duration || !Number.isFinite(activeAudio.duration)) return;
        if (e.key === 'ArrowRight') { activeAudio.currentTime = Math.min(activeAudio.duration, activeAudio.currentTime + 5); }
        else if (e.key === 'ArrowLeft') { activeAudio.currentTime = Math.max(0, activeAudio.currentTime - 5); }
      });
    }

    const npSeekEl = document.getElementById('np-seek-range');
    if (npSeekEl) {
      const startSeek = () => { isSeekingNp = true; };
      const finishSeek = () => { isSeekingNp = false; };
      npSeekEl.addEventListener('pointerdown', startSeek);
      npSeekEl.addEventListener('touchstart', startSeek, { passive: true });
      npSeekEl.addEventListener('input', (e) => {
        isSeekingNp = true;
        const frac = Number(e.target.value) / 1000;
        npSeekEl.style.setProperty('--seek-pct', `${(frac * 100).toFixed(1)}%`);
        if (activeAudio.duration && Number.isFinite(activeAudio.duration)) {
          const nextTime = frac * activeAudio.duration;
          activeAudio.currentTime = nextTime;
          document.getElementById('np-cur-time').textContent = fmtTime(nextTime);
        }
      });
      npSeekEl.addEventListener('change', (e) => {
        if (activeAudio.duration && Number.isFinite(activeAudio.duration)) {
          activeAudio.currentTime = (Number(e.target.value) / 1000) * activeAudio.duration;
        }
        isSeekingNp = false;
      });
      npSeekEl.addEventListener('pointerup', finishSeek);
      npSeekEl.addEventListener('pointercancel', finishSeek);
    }

    document.getElementById('home-spotlight-play').addEventListener('click', () => {
      const source = getSpotlightPool();
      if (source.length) playTrack(source[0], source);
    });
    document.getElementById('home-import-btn').addEventListener('click', () => document.getElementById('local-file-input').click());
    document.getElementById('lib-import-btn').addEventListener('click', () => document.getElementById('local-file-input').click());
    document.getElementById('lib-folder-btn').addEventListener('click', () => document.getElementById('local-folder-input').click());
    document.getElementById('local-file-input').addEventListener('change', (e) => { handleFileImport(e.target.files); e.target.value = ''; });
    document.getElementById('local-folder-input').addEventListener('change', (e) => { handleFileImport(e.target.files); e.target.value = ''; });
  }

  // =========================================================================
  // LYRICS (Synced LRC Parser + Live Scroll)
  // =========================================================================
  async function fetchSyncedLyricsForTrack(track) {
    const box = document.getElementById('np-lyrics-scroll');
    syncedLyrics = []; activeLyricIdx = -1;
    box.innerHTML = '<p class="lyrics-empty">Searching synchronized lyrics...</p>';
    try {
      const qs = new URLSearchParams({ title: track.title || '', artist: track.artist || '' });
      const res = await fetch(`${WORKER_URL}/api/stream/lyrics?${qs.toString()}`);
      if (!res.ok) throw new Error();
      const d = await res.json();
      if (d.syncedLyrics) {
        syncedLyrics = parseLrc(d.syncedLyrics);
        renderLyricsLines(true);
        if (typeof window._syncNpLayoutMode === 'function') window._syncNpLayoutMode();
        return;
      }
      if (d.plainLyrics) {
        syncedLyrics = d.plainLyrics.split(/\r?\n/).filter(Boolean).map((text) => ({ timeSec: -1, text }));
        renderLyricsLines(false);
        if (typeof window._syncNpLayoutMode === 'function') window._syncNpLayoutMode();
        return;
      }
    } catch {}
    box.innerHTML = '<p class="lyrics-empty">No synced lyrics found for this track.</p>';
    if (typeof window._syncNpLayoutMode === 'function') window._syncNpLayoutMode();
  }

  function parseLrc(lrc) {
    const out = [];
    const rx = /^\[(\d{2}):(\d{2})\.(\d{2,3})\](.*)$/;
    lrc.split(/\r?\n/).forEach((raw) => {
      const m = raw.trim().match(rx);
      if (!m) return;
      const sec = parseInt(m[1], 10) * 60 + parseInt(m[2], 10) + parseInt(m[3].padEnd(3, '0').slice(0, 3), 10) / 1000;
      const text = m[4].replace(/<[^>]*>/g, '').trim() || '♪';
      out.push({ timeSec: sec, text });
    });
    return out.sort((a, b) => a.timeSec - b.timeSec);
  }

  function renderLyricsLines(isSynced) {
    const box = document.getElementById('np-lyrics-scroll');
    box.innerHTML = '';
    syncedLyrics.forEach((line, idx) => {
      const p = document.createElement('p');
      p.className = 'lyric-line';
      p.textContent = line.text;
      p.dataset.idx = String(idx);
      if (isSynced && line.timeSec >= 0) {
        p.addEventListener('click', () => { activeAudio.currentTime = line.timeSec; if (activeAudio.paused) activeAudio.play().catch(() => {}); });
      }
      box.appendChild(p);
    });
  }

  function syncActiveLyricLine(curSec) {
    if (!syncedLyrics.length || syncedLyrics[0].timeSec < 0) return;
    let nextIdx = -1;
    for (let i = 0; i < syncedLyrics.length; i++) {
      if (curSec >= syncedLyrics[i].timeSec) nextIdx = i; else break;
    }
    if (nextIdx === activeLyricIdx) return;
    activeLyricIdx = nextIdx;
    const nodes = document.querySelectorAll('#np-lyrics-scroll .lyric-line');
    nodes.forEach((el, i) => {
      const act = i === nextIdx;
      el.classList.toggle('active', act);
      if (act) el.scrollIntoView({ behavior: 'smooth', block: 'center' });
    });
  }

  // =========================================================================
  // ANALOG STUDIO CONSOLE (DUAL L/R VU + DSP ANALYZER + KNOBS + FADERS + A/B + UNDO)
  // =========================================================================
  const vuSmooth = [0.0, 0.0];
  let vuLoopRunning = false;

  function dbToVuNorm(db) {
    return Math.max(0, Math.min(1, (db + 42.0) / 45.0)); // -42 dB .. +3 dB
  }

  function computeChannelRmsAndPeak(analyserNode, buf) {
    if (!analyserNode || !buf) return { rmsDb: -60.0, peakDb: -60.0 };
    analyserNode.getFloatTimeDomainData(buf);
    let sumSq = 0;
    let peak = 0;
    for (let i = 0; i < buf.length; i++) {
      const s = buf[i];
      sumSq += s * s;
      const a = Math.abs(s);
      if (a > peak) peak = a;
    }
    const rms = Math.sqrt(sumSq / Math.max(1, buf.length));
    const rmsDb = rms > 1e-5 ? 20 * Math.log10(rms) : -60.0;
    const peakDb = peak > 1e-5 ? 20 * Math.log10(peak) : -60.0;
    return {
      rmsDb: Math.max(-60, Math.min(3, rmsDb)),
      peakDb: Math.max(-60, Math.min(3, peakDb)),
    };
  }

  function estimateHeadroomDb() {
    const maxBand = eqGains.reduce((m, v) => Math.max(m, v), 0);
    return (eqEnabled ? maxBand : 0) + (eqEnabled ? preampDb : 0) + masterGainDb + bassBoost * 4.5 + trebleBoost * 4.5;
  }

  function updateClipAndStatusBadges() {
    const statusPill = document.getElementById('studio-status-pill');
    const statusLbl = document.getElementById('studio-status-label');
    const playing = activeAudio && !activeAudio.paused && !!activeAudio.src;
    const isLiveDsp = Boolean(playing && activeAudio === localAudio && audioCtx);
    if (statusPill) statusPill.classList.toggle('bypassed', !eqEnabled);
    if (statusLbl) {
      statusLbl.textContent = !eqEnabled
        ? 'BYPASSED'
        : (isLiveDsp ? 'LIVE PCM' : (playing ? 'STREAM ONLY' : 'DSP READY'));
    }

    const pwrBtn = document.getElementById('eq-bypass-btn');
    const pwrLbl = document.getElementById('eq-power-label');
    if (pwrBtn) {
      pwrBtn.classList.toggle('active', eqEnabled);
      pwrBtn.setAttribute('aria-pressed', String(eqEnabled));
    }
    if (pwrLbl) pwrLbl.textContent = eqEnabled ? 'DSP ON' : 'BYPASS';

    const headroomHot = eqEnabled && estimateHeadroomDb() >= 11.5;
    const clipBtn = document.getElementById('clip-warning-badge');
    if (clipBtn) clipBtn.hidden = !(clipLatched || headroomHot);

    const inEl = document.getElementById('input-gain-readout');
    if (inEl) {
      inEl.textContent = isLiveDsp ? `IN ${liveInputDb.toFixed(1)} dB` : 'IN --';
    }

    const lRead = document.getElementById('vu-readout-left');
    const rRead = document.getElementById('vu-readout-right');
    const lLed = document.getElementById('vu-clip-left');
    const rLed = document.getElementById('vu-clip-right');
    if (lRead) lRead.textContent = isLiveDsp ? `${liveLeftDb.toFixed(1)} dB` : 'IDLE';
    if (rRead) rRead.textContent = isLiveDsp ? `${liveRightDb.toFixed(1)} dB` : 'IDLE';
    if (lLed) lLed.classList.toggle('hot', isLiveDsp && clipLeftHot);
    if (rLed) rLed.classList.toggle('hot', isLiveDsp && clipRightHot);

    const fftBadge = document.getElementById('analyzer-fft-badge');
    if (fftBadge) {
      fftBadge.classList.toggle('live', isLiveDsp);
      fftBadge.textContent = isLiveDsp
        ? 'LIVE FFT'
        : (playing ? 'CORS STREAM IDLE' : 'EQ CURVE');
    }

    const eqChip = document.getElementById('np-eq-status-pill');
    if (eqChip) {
      eqChip.textContent = eqEnabled ? String(activePresetName || 'CUSTOM').toUpperCase() : 'DIRECT';
    }
  }

  function drawSingleVuDial(canvasId, level, label, peakClip) {
    const canvas = document.getElementById(canvasId);
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = rect.width, h = rect.height;
    const tw = Math.round(w * dpr), th = Math.round(h * dpr);
    if (canvas.width !== tw || canvas.height !== th) { canvas.width = tw; canvas.height = th; }
    const ctx = canvas.getContext('2d');
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    // Warm analog backlit face
    const bg = ctx.createRadialGradient(w * 0.5, h * 0.62, 2, w * 0.5, h * 0.55, Math.max(w, h) * 0.78);
    if (eqEnabled) {
      bg.addColorStop(0, '#ffeec7');
      bg.addColorStop(0.58, '#f3c677');
      bg.addColorStop(1, '#ba7c35');
    } else {
      bg.addColorStop(0, '#473e34');
      bg.addColorStop(0.6, '#302922');
      bg.addColorStop(1, '#1d1814');
    }
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, w, h);

    const vig = ctx.createLinearGradient(0, 0, 0, h);
    vig.addColorStop(0, 'rgba(0,0,0,0.34)');
    vig.addColorStop(0.3, 'rgba(0,0,0,0)');
    vig.addColorStop(1, 'rgba(0,0,0,0.28)');
    ctx.fillStyle = vig;
    ctx.fillRect(0, 0, w, h);

    const px = w * 0.5, py = h * 1.14;
    const arcR = h * 0.86;
    const minRad = -Math.PI * 0.5 - 0.68;
    const maxRad = -Math.PI * 0.5 + 0.68;
    const span = maxRad - minRad;
    const yellowStart = 0.58;
    const redStart = 0.78;

    ctx.lineCap = 'round';
    // Green zone (-42 .. -7 dB)
    ctx.beginPath();
    ctx.arc(px, py, arcR, minRad, minRad + span * yellowStart);
    ctx.strokeStyle = eqEnabled ? '#15803d' : '#5e5245';
    ctx.lineWidth = 2.6;
    ctx.stroke();

    // Yellow zone (-7 .. 0 dB)
    ctx.beginPath();
    ctx.arc(px, py, arcR, minRad + span * yellowStart, minRad + span * redStart);
    ctx.strokeStyle = eqEnabled ? '#d97706' : '#5e5245';
    ctx.lineWidth = 2.8;
    ctx.stroke();

    // Red overload zone (0 .. +3 dB)
    ctx.beginPath();
    ctx.arc(px, py, arcR, minRad + span * redStart, maxRad);
    ctx.strokeStyle = eqEnabled ? '#dc2626' : '#7b3b3b';
    ctx.lineWidth = 3.6;
    ctx.stroke();

    const dbLabels = [
      { f: 0.08, t: '-20' }, { f: 0.32, t: '-10' }, { f: 0.52, t: '-5' },
      { f: 0.68, t: '-3' }, { f: 0.80, t: '0' }, { f: 0.94, t: '+3' }
    ];
    for (let i = 0; i <= 15; i++) {
      const f = i / 15;
      const a = minRad + f * span;
      const isMajor = i % 3 === 0;
      const tickCol = f >= redStart ? '#dc2626' : (f >= yellowStart ? '#b45309' : '#241a12');
      ctx.beginPath();
      ctx.moveTo(px + Math.cos(a) * (arcR - (isMajor ? 7.5 : 4.5)), py + Math.sin(a) * (arcR - (isMajor ? 7.5 : 4.5)));
      ctx.lineTo(px + Math.cos(a) * (arcR + 1.5), py + Math.sin(a) * (arcR + 1.5));
      ctx.strokeStyle = eqEnabled ? tickCol : '#6b5d4f';
      ctx.lineWidth = isMajor ? 1.5 : 0.9;
      ctx.stroke();
    }

    ctx.font = `800 ${Math.max(7, Math.round(h * 0.082))}px monospace`;
    ctx.textAlign = 'center';
    dbLabels.forEach((m) => {
      const a = minRad + m.f * span;
      ctx.fillStyle = m.f >= redStart ? (eqEnabled ? '#b91c1c' : '#7b3b3b') : (eqEnabled ? 'rgba(38,24,12,0.85)' : 'rgba(132,117,102,0.75)');
      ctx.fillText(m.t, px + Math.cos(a) * (arcR - 14), py + Math.sin(a) * (arcR - 14));
    });

    ctx.font = `900 ${Math.max(8, Math.round(h * 0.1))}px monospace`;
    ctx.fillStyle = eqEnabled ? 'rgba(59, 40, 22, 0.84)' : 'rgba(132, 117, 102, 0.8)';
    ctx.fillText(label, w * 0.5, h * 0.68);

    // Peak LED dot in top-right bezel corner
    ctx.beginPath();
    ctx.arc(w - 11, 11, 3.6, 0, Math.PI * 2);
    ctx.fillStyle = peakClip ? '#ef4444' : 'rgba(60, 42, 24, 0.3)';
    ctx.fill();

    // Physical needle shadow + crimson needle
    const clamped = Math.max(0, Math.min(1, level));
    const na = minRad + clamped * span;
    const tx = px + Math.cos(na) * (arcR + 4);
    const ty = py + Math.sin(na) * (arcR + 4);
    ctx.beginPath(); ctx.moveTo(px + 1.5, py + 1.5); ctx.lineTo(tx + 1.5, ty + 1.5);
    ctx.strokeStyle = 'rgba(0,0,0,0.28)'; ctx.lineWidth = 2; ctx.stroke();

    ctx.beginPath(); ctx.moveTo(px, py); ctx.lineTo(tx, ty);
    ctx.strokeStyle = eqEnabled ? '#b91c1c' : '#6f564a'; ctx.lineWidth = 2; ctx.stroke();

    ctx.beginPath(); ctx.arc(w * 0.5, h * 1.05, h * 0.21, 0, Math.PI * 2);
    ctx.fillStyle = '#15100c'; ctx.fill();
  }

  const fftSmooth = new Float32Array(36);

  function biquadMagDb(type, f0, q, gainDb, hz, sr) {
    if (Math.abs(gainDb) < 0.01) return 0;
    const w0 = (2 * Math.PI * f0) / sr;
    const cosW0 = Math.cos(w0), sinW0 = Math.sin(w0);
    const A = Math.pow(10, gainDb / 40);
    let b0 = 1, b1 = 0, b2 = 0, a0 = 1, a1 = 0, a2 = 0;
    if (type === 'peaking') {
      const alpha = sinW0 / (2 * q);
      b0 = 1 + alpha * A; b1 = -2 * cosW0; b2 = 1 - alpha * A;
      a0 = 1 + alpha / A; a1 = -2 * cosW0; a2 = 1 - alpha / A;
    } else if (type === 'lowshelf') {
      const alpha = sinW0 / Math.SQRT2;
      const twoSqrtA = 2 * Math.sqrt(A) * alpha;
      b0 = A * ((A + 1) - (A - 1) * cosW0 + twoSqrtA);
      b1 = 2 * A * ((A - 1) - (A + 1) * cosW0);
      b2 = A * ((A + 1) - (A - 1) * cosW0 - twoSqrtA);
      a0 = (A + 1) + (A - 1) * cosW0 + twoSqrtA;
      a1 = -2 * ((A - 1) + (A + 1) * cosW0);
      a2 = (A + 1) + (A - 1) * cosW0 - twoSqrtA;
    } else if (type === 'highshelf') {
      const alpha = sinW0 / Math.SQRT2;
      const twoSqrtA = 2 * Math.sqrt(A) * alpha;
      b0 = A * ((A + 1) + (A - 1) * cosW0 + twoSqrtA);
      b1 = -2 * A * ((A - 1) + (A + 1) * cosW0);
      b2 = A * ((A + 1) + (A - 1) * cosW0 - twoSqrtA);
      a0 = (A + 1) - (A - 1) * cosW0 + twoSqrtA;
      a1 = 2 * ((A - 1) - (A + 1) * cosW0);
      a2 = (A + 1) - (A - 1) * cosW0 - twoSqrtA;
    }
    const w = (2 * Math.PI * hz) / sr;
    const c1 = Math.cos(w), s1 = Math.sin(w), c2 = Math.cos(2 * w), s2 = Math.sin(2 * w);
    const nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2);
    const dr = a0 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2);
    const magSq = (nr * nr + ni * ni) / Math.max(1e-12, dr * dr + di * di);
    return 10 * Math.log10(Math.max(1e-8, magSq));
  }

  function evalBandResponseDb(bandGains, preamp, bass, treble, logFreq, withDrive = true) {
    const fMin = Math.log2(32);
    const fMax = Math.log2(16000);
    const hz = Math.pow(2, fMin + logFreq * (fMax - fMin));
    const sr = audioCtx?.sampleRate || 48000;
    let total = withDrive ? preamp * 0.25 : 0;
    for (let i = 0; i < bandGains.length; i++) {
      const fType = i === 0 ? 'lowshelf' : (i === bandGains.length - 1 ? 'highshelf' : 'peaking');
      total += biquadMagDb(fType, EQ_BANDS[i], 1.25, bandGains[i] || 0, hz, sr);
    }
    if (withDrive) {
      total += biquadMagDb('lowshelf', 80, 0.707, bass * 9, hz, sr);
      total += biquadMagDb('highshelf', 10000, 0.707, treble * 9, hz, sr);
    }
    return Math.max(-12, Math.min(12, total));
  }

  function traceSmoothSpline(ctx, pts) {
    if (!pts.length) return;
    ctx.beginPath();
    ctx.moveTo(pts[0].x, pts[0].y);
    for (let i = 0; i < pts.length - 1; i++) {
      const mx = (pts[i].x + pts[i + 1].x) * 0.5;
      const my = (pts[i].y + pts[i + 1].y) * 0.5;
      ctx.quadraticCurveTo(pts[i].x, pts[i].y, mx, my);
    }
    ctx.lineTo(pts[pts.length - 1].x, pts[pts.length - 1].y);
  }

  function drawResponseAnalyzer() {
    const canvas = document.getElementById('eq-curve-canvas');
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const dpr = Math.min(window.devicePixelRatio || 1, 2);
    const w = rect.width, h = rect.height;
    const tw = Math.round(w * dpr), th = Math.round(h * dpr);
    if (canvas.width !== tw || canvas.height !== th) { canvas.width = tw; canvas.height = th; }
    const ctx = canvas.getContext('2d');
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    ctx.fillStyle = '#090604';
    ctx.fillRect(0, 0, w, h);

    const padL = 26, padR = 8, padT = 8, padB = 16;
    const plotW = Math.max(20, w - padL - padR);
    const plotH = Math.max(20, h - padT - padB);
    const gainToY = (db) => padT + ((12 - db) / 24) * plotH;

    // Horizontal dB grid (+12, +6, 0, -6, -12)
    ctx.font = '700 8px monospace';
    ctx.textAlign = 'right';
    [12, 6, 0, -6, -12].forEach((db) => {
      const y = gainToY(db);
      ctx.beginPath(); ctx.moveTo(padL, y); ctx.lineTo(w - padR, y);
      ctx.strokeStyle = db === 0 ? 'rgba(245, 158, 11, 0.34)' : 'rgba(107, 72, 41, 0.24)';
      ctx.lineWidth = db === 0 ? 1.1 : 0.7;
      ctx.stroke();
      ctx.fillStyle = 'rgba(179, 156, 132, 0.72)';
      ctx.fillText(`${db > 0 ? '+' : ''}${db}`, padL - 4, y + 3);
    });

    // Vertical log-frequency grid
    ctx.textAlign = 'center';
    EQ_BANDS.forEach((hz, idx) => {
      const t = (Math.log2(hz) - Math.log2(32)) / (Math.log2(16000) - Math.log2(32));
      const x = padL + t * plotW;
      ctx.beginPath(); ctx.moveTo(x, padT); ctx.lineTo(x, h - padB);
      ctx.strokeStyle = 'rgba(107, 72, 41, 0.22)';
      ctx.lineWidth = 0.7;
      ctx.stroke();
      ctx.fillStyle = 'rgba(179, 156, 132, 0.72)';
      ctx.fillText(EQ_LABELS[idx].replace('Hz', ''), x, h - 4);
    });

    // Live audio log-frequency mapped FFT spectrum layer matching sound output (32Hz..16kHz)
    const playing = activeAudio && !activeAudio.paused && !!activeAudio.src;
    if (playing && activeAudio === localAudio && analyser && fftBinsBuf && audioCtx) {
      analyser.getByteFrequencyData(fftBinsBuf);
      const binCount = fftSmooth.length;
      const nyquist = audioCtx.sampleRate * 0.5;
      const bw = plotW / binCount;
      for (let i = 0; i < binCount; i++) {
        const fLo = Math.pow(2, Math.log2(32) + (i / binCount) * (Math.log2(16000) - Math.log2(32)));
        const fHi = Math.pow(2, Math.log2(32) + ((i + 1) / binCount) * (Math.log2(16000) - Math.log2(32)));
        const bLo = Math.max(0, Math.floor((fLo / nyquist) * fftBinsBuf.length));
        const bHi = Math.min(fftBinsBuf.length - 1, Math.max(bLo, Math.ceil((fHi / nyquist) * fftBinsBuf.length)));
        let peakVal = 0;
        for (let b = bLo; b <= bHi; b++) {
          if (fftBinsBuf[b] > peakVal) peakVal = fftBinsBuf[b];
        }
        const target = peakVal / 255;
        fftSmooth[i] += (target - fftSmooth[i]) * (target >= fftSmooth[i] ? 0.50 : 0.18);
        const barH = Math.max(1, fftSmooth[i] * plotH);
        const bx = padL + i * bw;
        ctx.fillStyle = fftSmooth[i] > 0.76 ? 'rgba(245, 158, 11, 0.40)' : 'rgba(217, 138, 60, 0.24)';
        ctx.fillRect(bx + 0.6, h - padB - barH, Math.max(1.2, bw - 1.6), barH);
      }
    }

    // Optional A/B comparison dotted reference curve
    const otherSnap = activeAbSlot === 'A' ? slotBSnapshot : slotASnapshot;
    if (otherSnap && Array.isArray(otherSnap.eqGains)) {
      ctx.save();
      ctx.setLineDash([4, 3]);
      const refPts = [];
      for (let s = 0; s <= 72; s++) {
        const t = s / 72;
        const db = evalBandResponseDb(otherSnap.eqGains, otherSnap.preampDb || 0, otherSnap.bassBoost || 0, otherSnap.trebleBoost || 0, t, false);
        refPts.push({ x: padL + t * plotW, y: gainToY(db) });
      }
      traceSmoothSpline(ctx, refPts);
      ctx.strokeStyle = 'rgba(179, 156, 132, 0.55)';
      ctx.lineWidth = 1.2;
      ctx.stroke();
      ctx.restore();
    }

    // Active EQ Frequency-Response Spline (accurate cascaded Web Audio Biquad curve)
    const activeGains = eqEnabled ? eqGains : EQ_PRESETS.Flat;
    const pts = [];
    for (let s = 0; s <= 96; s++) {
      const t = s / 96;
      const db = evalBandResponseDb(activeGains, eqEnabled ? preampDb : 0, eqEnabled ? bassBoost : 0, eqEnabled ? trebleBoost : 0, t, true);
      pts.push({ x: padL + t * plotW, y: gainToY(db) });
    }
    traceSmoothSpline(ctx, pts);
    ctx.strokeStyle = eqEnabled ? '#ffbc58' : '#6b5d4f';
    ctx.lineWidth = 2.2;
    ctx.stroke();

    // Subtle warm under-curve shading
    ctx.lineTo(pts[pts.length - 1].x, gainToY(0));
    ctx.lineTo(pts[0].x, gainToY(0));
    ctx.closePath();
    ctx.fillStyle = eqEnabled ? 'rgba(245, 158, 11, 0.14)' : 'rgba(107, 93, 79, 0.08)';
    ctx.fill();
  }

  function renderVuMeters() {
    const backdrop = document.getElementById('studio-sheet-backdrop');
    const studioOpen = backdrop && backdrop.classList.contains('open');
    const cabinet = backdrop?.querySelector('.studio-vintage-cabinet');
    const minimized = cabinet?.classList.contains('minimized');
    const playing = activeAudio && !activeAudio.paused && !activeAudio.ended;
    const isLiveDsp = Boolean(eqEnabled && playing && activeAudio === localAudio && audioCtx && analyserL && analyserR);

    let targetL = 0.0;
    let targetR = 0.0;
    if (isLiveDsp) {
      const inM = computeChannelRmsAndPeak(preAnalyser, preTimeBuf);
      const lM = computeChannelRmsAndPeak(analyserL, leftTimeBuf);
      const rM = computeChannelRmsAndPeak(analyserR, rightTimeBuf);
      liveInputDb = inM.rmsDb;
      liveLeftDb = lM.rmsDb;
      liveRightDb = rM.rmsDb;
      clipLeftHot = lM.peakDb >= -0.3;
      clipRightHot = rM.peakDb >= -0.3;
      if (clipLeftHot || clipRightHot) clipLatched = true;
      targetL = dbToVuNorm(lM.rmsDb);
      targetR = dbToVuNorm(rM.rmsDb);
    } else {
      liveInputDb = -60.0;
      liveLeftDb = -60.0;
      liveRightDb = -60.0;
      clipLeftHot = false;
      clipRightHot = false;
    }

    let maxDelta = 0;
    const targets = [targetL, targetR];
    for (let i = 0; i < 2; i++) {
      const prev = vuSmooth[i];
      const coeff = isLiveDsp ? (targets[i] >= prev ? 0.32 : 0.12) : 0.18;
      const next = prev + (targets[i] - prev) * coeff;
      vuSmooth[i] = next < 0.002 && targets[i] === 0 ? 0 : next;
      maxDelta = Math.max(maxDelta, Math.abs(targets[i] - vuSmooth[i]));
    }

    drawSingleVuDial('vu-meter-left', vuSmooth[0], 'LEFT VU', clipLeftHot && isLiveDsp);
    drawSingleVuDial('vu-meter-right', vuSmooth[1], 'RIGHT VU', clipRightHot && isLiveDsp);
    updateClipAndStatusBadges();
    if (isLiveDsp || maxDelta > 0.004) drawResponseAnalyzer();

    if (studioOpen && !minimized && !document.hidden && (isLiveDsp || maxDelta > 0.004)) {
      vuLoopRunning = true;
      requestAnimationFrame(renderVuMeters);
    } else {
      vuLoopRunning = false;
    }
  }

  function kickVuMeters() {
    if (!vuLoopRunning) {
      vuLoopRunning = true;
      requestAnimationFrame(renderVuMeters);
    }
  }

  function setStudioDragLock(locked) {
    const sheet = document.querySelector('#studio-sheet-backdrop .bottom-sheet');
    const rack = document.getElementById('eq-sliders-container');
    if (sheet) sheet.classList.toggle('mech-dragging', locked);
    if (rack) rack.classList.toggle('mech-dragging', locked);
  }

  function renderMechanicalKnobs() {
    const deck = document.getElementById('mech-knob-deck');
    if (!deck) return;
    const specs = [
      { id: 'bass', label: 'Sub-Bass', tip: 'Warm low-frequency shelf boost around 80 Hz', min: 0, max: 1, def: 0.35, get: () => bassBoost, set: (v) => { bassBoost = Math.round(v * 100) / 100; }, fmt: (v) => `${Math.round(v * 100)}%`, accent: '#f59e0b', bipolar: false, disabledByBypass: true, eqHistory: true },
      { id: 'treble', label: 'Treble Air', tip: 'High-frequency brilliance & harmonic air shelf (10 kHz)', min: 0, max: 1, def: 0.25, get: () => trebleBoost, set: (v) => { trebleBoost = Math.round(v * 100) / 100; }, fmt: (v) => `${Math.round(v * 100)}%`, accent: '#f59e0b', bipolar: false, disabledByBypass: true, eqHistory: true },
      { id: 'spatial', label: 'Spatial', tip: 'Mid-Side stereo width & acoustic stage depth', min: 0, max: 1, def: 0.30, get: () => spatialBoost, set: (v) => { spatialBoost = Math.round(v * 100) / 100; }, fmt: (v) => `${Math.round(v * 100)}%`, accent: '#f59e0b', bipolar: false, disabledByBypass: true, eqHistory: true },
      { id: 'preamp', label: 'Pre-Amp', tip: 'Analog input drive / pre-EQ gain (-12 to +12 dB)', min: -12, max: 12, def: 0, get: () => preampDb, set: (v) => { preampDb = Math.abs(v) < 0.2 ? 0 : Math.round(v * 10) / 10; }, fmt: (v) => `${v >= 0 ? '+' : ''}${v.toFixed(1)} dB`, accent: '#f59e0b', bipolar: true, disabledByBypass: true, eqHistory: true },
      { id: 'speed', label: 'Speed', tip: 'Playback tempo multiplier (0.50x to 2.00x)', min: 0.5, max: 2.0, def: 1.0, get: () => playbackSpeed, set: (v) => { playbackSpeed = Math.abs(v - 1.0) < 0.02 ? 1.0 : Math.round(v * 20) / 20; }, fmt: (v) => `${v.toFixed(2)}x`, accent: '#f59e0b', bipolar: false, disabledByBypass: false, eqHistory: false },
      { id: 'pitch', label: 'Pitch', tip: pitchWorkletReady ? 'Independent AudioWorklet pitch shift (-12 to +12 semitones)' : 'Pitch transposition (-12 to +12 semitones)', min: -12, max: 12, def: 0, get: () => pitchSemitones, set: (v) => { pitchSemitones = Math.abs(v) < 0.18 ? 0 : Math.round(v * 10) / 10; }, fmt: (v) => `${v >= 0 ? '+' : ''}${v.toFixed(1)} st`, accent: '#f59e0b', bipolar: true, disabledByBypass: false, eqHistory: false },
    ];

    const polarPt = (deg, r) => {
      const a = deg * Math.PI / 180;
      return `${(40 + Math.cos(a) * r).toFixed(2)} ${(40 + Math.sin(a) * r).toFixed(2)}`;
    };
    const describeArc = (d0, d1, r) => {
      if (Math.abs(d1 - d0) < 0.5) return '';
      const a0 = Math.min(d0, d1), a1 = Math.max(d0, d1);
      const large = (a1 - a0) > 180 ? 1 : 0;
      return `M ${polarPt(a0, r)} A ${r} ${r} 0 ${large} 1 ${polarPt(a1, r)}`;
    };

    deck.innerHTML = '';
    specs.forEach((sp) => {
      const cell = document.createElement('div');
      cell.className = 'mech-knob-cell';
      cell.tabIndex = 0;
      cell.title = `${sp.label}: ${sp.tip}. Drag around dial, scroll wheel, or double-click to reset.`;
      cell.setAttribute('role', 'slider');
      cell.setAttribute('aria-label', sp.label);
      cell.setAttribute('aria-valuemin', String(sp.min));
      cell.setAttribute('aria-valuemax', String(sp.max));
      const lbl = document.createElement('span'); lbl.className = 'mech-knob-label'; lbl.textContent = sp.label;
      const svgNS = 'http://www.w3.org/2000/svg';
      const svg = document.createElementNS(svgNS, 'svg');
      svg.setAttribute('viewBox', '0 0 80 80');
      svg.classList.add('mech-knob-svg');
      const readout = document.createElement('span'); readout.className = 'mech-knob-readout';

      const defs = document.createElementNS(svgNS, 'defs');
      defs.innerHTML = `
        <linearGradient id="knobGrad-${sp.id}" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stop-color="#88909c"/><stop offset="28%" stop-color="#292d34"/>
          <stop offset="52%" stop-color="#6e7682"/><stop offset="76%" stop-color="#1b1f25"/><stop offset="100%" stop-color="#5a616c"/>
        </linearGradient>
        <linearGradient id="knobShine-${sp.id}" x1="0" y1="1" x2="1" y2="0">
          <stop offset="0%" stop-color="rgba(255,255,255,0.03)"/><stop offset="50%" stop-color="rgba(255,255,255,0.22)"/><stop offset="100%" stop-color="rgba(0,0,0,0.35)"/>
        </linearGradient>`;
      svg.appendChild(defs);

      const trackBg = document.createElementNS(svgNS, 'path');
      trackBg.setAttribute('d', describeArc(135, 405, 34.5));
      trackBg.setAttribute('fill', 'none'); trackBg.setAttribute('stroke', '#281d14');
      trackBg.setAttribute('stroke-width', '3.2'); trackBg.setAttribute('stroke-linecap', 'round');
      svg.appendChild(trackBg);

      const activeArc = document.createElementNS(svgNS, 'path');
      activeArc.setAttribute('fill', 'none'); activeArc.setAttribute('stroke-width', '3.5'); activeArc.setAttribute('stroke-linecap', 'round');
      svg.appendChild(activeArc);

      const ticksGroup = document.createElementNS(svgNS, 'g');
      const tickNodes = [];
      for (let i = 0; i < 19; i++) {
        const f = i / 18;
        const a = (135 + f * 270) * Math.PI / 180;
        const isMajor = i % 9 === 0;
        const r1 = 29.0, r2 = isMajor ? 32.8 : 31.6;
        const ln = document.createElementNS(svgNS, 'line');
        ln.setAttribute('x1', (40 + Math.cos(a) * r1).toFixed(1));
        ln.setAttribute('y1', (40 + Math.sin(a) * r1).toFixed(1));
        ln.setAttribute('x2', (40 + Math.cos(a) * r2).toFixed(1));
        ln.setAttribute('y2', (40 + Math.sin(a) * r2).toFixed(1));
        ln.setAttribute('stroke-width', isMajor ? '2.0' : '1.2');
        ln.setAttribute('stroke-linecap', 'round');
        ticksGroup.appendChild(ln);
        tickNodes.push({ ln, f });
      }
      svg.appendChild(ticksGroup);

      const skirt = document.createElementNS(svgNS, 'circle');
      skirt.setAttribute('cx', '40'); skirt.setAttribute('cy', '40'); skirt.setAttribute('r', '26.5');
      skirt.setAttribute('fill', '#141519'); skirt.setAttribute('stroke', '#4d4136'); skirt.setAttribute('stroke-width', '1.4');
      svg.appendChild(skirt);

      // Entire fluted metallic rotor rotates smoothly around (40, 40)
      const rotor = document.createElementNS(svgNS, 'g');
      const cap = document.createElementNS(svgNS, 'circle');
      cap.setAttribute('cx', '40'); cap.setAttribute('cy', '40'); cap.setAttribute('r', '22.5');
      cap.setAttribute('fill', `url(#knobGrad-${sp.id})`); cap.setAttribute('stroke', 'rgba(255,255,255,0.3)'); cap.setAttribute('stroke-width', '1');
      const capOverlay = document.createElementNS(svgNS, 'circle');
      capOverlay.setAttribute('cx', '40'); capOverlay.setAttribute('cy', '40'); capOverlay.setAttribute('r', '22.5');
      capOverlay.setAttribute('fill', `url(#knobShine-${sp.id})`);
      rotor.append(cap, capOverlay);

      for (let k = 0; k < 16; k++) {
        const ka = (k / 16) * Math.PI * 2;
        const fl = document.createElementNS(svgNS, 'line');
        fl.setAttribute('x1', (40 + Math.cos(ka) * 19.2).toFixed(1));
        fl.setAttribute('y1', (40 + Math.sin(ka) * 19.2).toFixed(1));
        fl.setAttribute('x2', (40 + Math.cos(ka) * 26.0).toFixed(1));
        fl.setAttribute('y2', (40 + Math.sin(ka) * 26.0).toFixed(1));
        fl.setAttribute('stroke', k % 2 === 0 ? 'rgba(0,0,0,0.58)' : 'rgba(255,255,255,0.18)');
        fl.setAttribute('stroke-width', '1.3');
        rotor.appendChild(fl);
      }

      const ptrLine = document.createElementNS(svgNS, 'line');
      ptrLine.setAttribute('x1', '40'); ptrLine.setAttribute('y1', '34'); ptrLine.setAttribute('x2', '40'); ptrLine.setAttribute('y2', '20');
      ptrLine.setAttribute('stroke-width', '2.8'); ptrLine.setAttribute('stroke-linecap', 'round');
      const ptrTip = document.createElementNS(svgNS, 'circle');
      ptrTip.setAttribute('cx', '40'); ptrTip.setAttribute('cy', '20'); ptrTip.setAttribute('r', '2.2');
      rotor.append(ptrLine, ptrTip);
      svg.appendChild(rotor);

      let dragging = false, activePointerId = null, lastX = 0, lastY = 0, rawVal = sp.get(), movedDist = 0, lastTapAt = 0;

      function updateVisual(displayOverride) {
        const active = !sp.disabledByBypass || eqEnabled;
        cell.classList.toggle('disabled', !active);
        const val = sp.get();
        const dialVal = (typeof displayOverride === 'number') ? displayOverride : val;
        const norm = Math.max(0, Math.min(1, (dialVal - sp.min) / (sp.max - sp.min)));
        const col = active ? sp.accent : '#6b5d4f';
        cell.setAttribute('aria-valuenow', String(val));
        readout.textContent = sp.fmt(val);
        readout.style.color = active ? (dragging ? '#ffbc58' : '#d6ae7e') : '#6b5d4f';
        const dStart = sp.bipolar ? (135 + Math.min(0.5, norm) * 270) : 135;
        const dEnd = sp.bipolar ? (135 + Math.max(0.5, norm) * 270) : (135 + norm * 270);
        activeArc.setAttribute('d', active ? describeArc(dStart, dEnd, 34.5) : '');
        activeArc.setAttribute('stroke', col);
        ptrLine.setAttribute('stroke', col);
        ptrTip.setAttribute('fill', active ? '#fff4dc' : col);
        const rotDeg = -135 + norm * 270;
        rotor.setAttribute('transform', `rotate(${rotDeg.toFixed(2)} 40 40)`);
        tickNodes.forEach(({ ln, f }) => {
          const lit = active && (sp.bipolar
            ? ((norm >= 0.5 && f >= 0.5 && f <= norm + 0.03) || (norm < 0.5 && f <= 0.5 && f >= norm - 0.03))
            : (f <= norm + 0.03));
          ln.setAttribute('stroke', lit ? sp.accent : '#473729');
        });
      }

      updateVisual();

      const stopDrag = (e, canceled) => {
        if (!dragging || (e && e.pointerId !== activePointerId)) return;
        dragging = false;
        activePointerId = null;
        cell.classList.remove('grabbing');
        setStudioDragLock(false);
        try { if (e) cell.releasePointerCapture(e.pointerId); } catch (_) {}
        if (!canceled && movedDist < 6) {
          const now = Date.now();
          if (now - lastTapAt < 340) {
            if (sp.eqHistory) pushUndoSnapshot(makeDspSnapshot());
            sp.set(sp.def); rawVal = sp.get();
            updateVisual(); applyDspParameters(); kickVuMeters(); syncStudioActionButtons();
            lastTapAt = 0;
            return;
          }
          lastTapAt = now;
        }
        if (sp.eqHistory) endEqGesture(); else saveStudioPersistence();
        updateVisual();
      };

      cell.addEventListener('pointerdown', (e) => {
        if (sp.disabledByBypass && !eqEnabled) return;
        if (e.pointerType === 'mouse' && e.button !== 0) return;
        e.preventDefault();
        e.stopPropagation();
        if (sp.eqHistory) beginEqGesture();
        dragging = true;
        activePointerId = e.pointerId;
        lastX = e.clientX;
        lastY = e.clientY;
        rawVal = sp.get();
        movedDist = 0;
        cell.classList.add('grabbing');
        setStudioDragLock(true);
        try { cell.setPointerCapture(e.pointerId); } catch (_) {}
      });

      cell.addEventListener('pointermove', (e) => {
        if (!dragging || e.pointerId !== activePointerId) return;
        e.preventDefault();
        e.stopPropagation();
        const rect = svg.getBoundingClientRect();
        const cx = rect.left + rect.width * 0.5;
        const cy = rect.top + rect.height * 0.5;
        const prevRelX = lastX - cx, prevRelY = lastY - cy;
        const currRelX = e.clientX - cx, currRelY = e.clientY - cy;
        const rPrev = Math.hypot(prevRelX, prevRelY);
        const rCurr = Math.hypot(currRelX, currRelY);
        movedDist += Math.hypot(e.clientX - lastX, e.clientY - lastY);
        lastX = e.clientX;
        lastY = e.clientY;

        let deltaNorm = 0;
        if (rPrev >= 9 && rCurr >= 9) {
          let dTheta = Math.atan2(currRelY, currRelX) - Math.atan2(prevRelY, prevRelX);
          if (dTheta > Math.PI) dTheta -= Math.PI * 2;
          if (dTheta < -Math.PI) dTheta += Math.PI * 2;
          deltaNorm = dTheta / (Math.PI * 1.5);
        } else {
          const dx = currRelX - prevRelX;
          const dy = currRelY - prevRelY;
          deltaNorm = (-dy + dx * 0.72) / 135;
        }

        rawVal = Math.max(sp.min, Math.min(sp.max, rawVal + deltaNorm * (sp.max - sp.min)));
        sp.set(rawVal);
        updateVisual(rawVal);
        applyDspParameters();
        kickVuMeters();
      });

      cell.addEventListener('pointerup', (e) => stopDrag(e, false));
      cell.addEventListener('pointercancel', (e) => stopDrag(e, true));
      cell.addEventListener('lostpointercapture', () => {
        if (dragging) {
          dragging = false; activePointerId = null;
          cell.classList.remove('grabbing'); setStudioDragLock(false);
          if (sp.eqHistory) endEqGesture(); else saveStudioPersistence();
          updateVisual();
        }
      });

      cell.addEventListener('dblclick', (e) => {
        if (sp.disabledByBypass && !eqEnabled) return;
        e.preventDefault();
        if (sp.eqHistory) pushUndoSnapshot(makeDspSnapshot());
        sp.set(sp.def); rawVal = sp.get();
        updateVisual(); applyDspParameters(); kickVuMeters(); syncStudioActionButtons();
      });

      cell.addEventListener('wheel', (e) => {
        if (sp.disabledByBypass && !eqEnabled) return;
        e.preventDefault();
        e.stopPropagation();
        if (sp.eqHistory) pushUndoSnapshot(makeDspSnapshot());
        const step = (sp.max - sp.min) * (e.deltaY > 0 ? -0.04 : 0.04);
        rawVal = Math.max(sp.min, Math.min(sp.max, sp.get() + step));
        sp.set(rawVal);
        updateVisual(); applyDspParameters(); kickVuMeters(); syncStudioActionButtons();
      }, { passive: false });

      cell.addEventListener('keydown', (e) => {
        if (sp.disabledByBypass && !eqEnabled) return;
        const span = sp.max - sp.min;
        let next = null;
        if (e.key === 'ArrowUp' || e.key === 'ArrowRight') next = Math.min(sp.max, sp.get() + span * 0.05);
        else if (e.key === 'ArrowDown' || e.key === 'ArrowLeft') next = Math.max(sp.min, sp.get() - span * 0.05);
        else if (e.key === 'Home') next = sp.def;
        if (next === null) return;
        e.preventDefault();
        if (sp.eqHistory) pushUndoSnapshot(makeDspSnapshot());
        rawVal = next; sp.set(next); updateVisual(); applyDspParameters(); kickVuMeters(); syncStudioActionButtons();
      });

      cell.append(lbl, svg, readout);
      deck.appendChild(cell);
    });
  }

  function renderEqFaders() {
    const container = document.getElementById('eq-sliders-container');
    if (!container) return;
    container.innerHTML = '';

    EQ_LABELS.forEach((lbl, i) => {
      const col = document.createElement('div');
      col.className = 'eq-band-col' + (eqEnabled ? '' : ' disabled');

      const valEl = document.createElement('span');
      valEl.className = 'eq-db';

      const track = document.createElement('div');
      track.className = 'mech-fader-track';
      track.tabIndex = 0;
      track.title = `${lbl} band: drag vertically, scroll wheel, or double-click/Home to reset to 0 dB`;
      track.setAttribute('role', 'slider');
      track.setAttribute('aria-label', `${lbl} Equalizer Band`);
      track.setAttribute('aria-valuemin', '-12');
      track.setAttribute('aria-valuemax', '12');

      const ruler = document.createElement('div'); ruler.className = 'mech-fader-ruler';
      const zeroLine = document.createElement('div'); zeroLine.className = 'mech-fader-zero';
      const slot = document.createElement('div'); slot.className = 'mech-fader-slot';
      const fill = document.createElement('div'); fill.className = 'mech-fader-fill';
      const cap = document.createElement('div'); cap.className = 'mech-fader-cap';
      track.append(ruler, zeroLine, slot, fill, cap);

      const hz = document.createElement('span'); hz.className = 'eq-hz'; hz.textContent = lbl;
      col.append(valEl, track, hz);
      container.appendChild(col);

      function syncFaderVisual() {
        const g = eqGains[i];
        const norm = (Math.max(-12, Math.min(12, g)) + 12) / 24;
        const inset = 13;
        const trackH = track.clientHeight || 132;
        const usable = Math.max(24, trackH - inset * 2);
        const capY = (trackH - inset) - norm * usable;
        const botY = trackH - inset;

        col.classList.toggle('disabled', !eqEnabled);
        valEl.textContent = `${g >= 0 ? '+' : ''}${g.toFixed(1)}`;
        valEl.style.color = !eqEnabled ? '#5d5045' : (Math.abs(g) >= 0.3 ? '#ffbc58' : '#b39c84');
        track.setAttribute('aria-valuenow', String(g));

        cap.style.top = `${capY.toFixed(1)}px`;
        if (eqEnabled) {
          fill.style.display = 'block';
          fill.style.top = `${capY.toFixed(1)}px`;
          fill.style.height = `${Math.max(2, botY - capY).toFixed(1)}px`;
        } else {
          fill.style.display = 'none';
        }
      }

      syncFaderVisual();

      function yToGain(clientY) {
        const rect = track.getBoundingClientRect();
        const inset = 13;
        const usable = Math.max(24, rect.height - inset * 2);
        const norm = Math.max(0, Math.min(1, 1 - ((clientY - rect.top - inset) / usable)));
        const raw = norm * 24 - 12;
        return Math.abs(raw) < 0.28 ? 0 : Math.round(raw * 2) / 2;
      }

      function applyBandGain(g, markCustom = true) {
        eqGains[i] = Math.max(-12, Math.min(12, g));
        if (markCustom && activePresetName !== 'Custom') {
          activePresetName = 'Custom';
          const lblEl = document.getElementById('fx-presets-label');
          if (lblEl) lblEl.textContent = 'Custom';
        }
        syncFaderVisual();
        applyDspParameters();
        kickVuMeters();
      }

      let mode = null;
      let activePid = null, downX = 0, downY = 0, lastScrollX = 0, lastTapAt = 0;

      const finish = (e) => {
        if (!mode || (e && e.pointerId !== activePid)) return;
        const endedMode = mode;
        mode = null;
        activePid = null;
        col.classList.remove('grabbing');
        setStudioDragLock(false);
        try { if (e) track.releasePointerCapture(e.pointerId); } catch (_) {}
        if (endedMode === 'pending' && e) {
          const now = Date.now();
          pushUndoSnapshot(makeDspSnapshot());
          if (now - lastTapAt < 340) {
            applyBandGain(0);
            lastTapAt = 0;
          } else {
            applyBandGain(yToGain(e.clientY));
            lastTapAt = now;
          }
          syncStudioActionButtons();
        } else if (endedMode === 'fader') {
          endEqGesture();
        }
      };

      track.addEventListener('pointerdown', (e) => {
        if (e.pointerType === 'mouse' && e.button !== 0) return;
        e.preventDefault();
        e.stopPropagation();
        activePid = e.pointerId;
        downX = e.clientX;
        downY = e.clientY;
        lastScrollX = e.clientX;
        try { track.setPointerCapture(e.pointerId); } catch (_) {}

        if (e.pointerType === 'mouse') {
          if (!eqEnabled) return;
          beginEqGesture();
          mode = 'fader';
          col.classList.add('grabbing');
          setStudioDragLock(true);
          applyBandGain(yToGain(e.clientY));
        } else {
          mode = 'pending';
        }
      });

      track.addEventListener('pointermove', (e) => {
        if (!mode || e.pointerId !== activePid) return;
        e.preventDefault();
        e.stopPropagation();
        const dxTotal = e.clientX - downX;
        const dyTotal = e.clientY - downY;

        if (mode === 'pending') {
          if (Math.hypot(dxTotal, dyTotal) < 5) return;
          if (Math.abs(dxTotal) > Math.abs(dyTotal) * 1.35 && container.scrollWidth > container.clientWidth + 4) {
            mode = 'scroll';
          } else {
            if (!eqEnabled) { finish(e); return; }
            beginEqGesture();
            mode = 'fader';
            col.classList.add('grabbing');
            setStudioDragLock(true);
          }
        }

        if (mode === 'scroll') {
          container.scrollLeft -= (e.clientX - lastScrollX);
          lastScrollX = e.clientX;
        } else if (mode === 'fader') {
          applyBandGain(yToGain(e.clientY));
        }
      });

      track.addEventListener('pointerup', finish);
      track.addEventListener('pointercancel', finish);
      track.addEventListener('lostpointercapture', () => {
        if (mode) {
          if (mode === 'fader') endEqGesture();
          mode = null; activePid = null; col.classList.remove('grabbing'); setStudioDragLock(false);
        }
      });

      track.addEventListener('dblclick', (e) => {
        if (!eqEnabled) return;
        e.preventDefault();
        pushUndoSnapshot(makeDspSnapshot());
        applyBandGain(0);
        syncStudioActionButtons();
      });

      track.addEventListener('wheel', (e) => {
        if (!eqEnabled) return;
        e.preventDefault();
        e.stopPropagation();
        pushUndoSnapshot(makeDspSnapshot());
        applyBandGain(eqGains[i] + (e.deltaY > 0 ? -0.5 : 0.5));
        syncStudioActionButtons();
      }, { passive: false });

      track.addEventListener('keydown', (e) => {
        if (!eqEnabled) return;
        let next = null;
        if (e.key === 'ArrowUp' || e.key === 'ArrowRight') next = eqGains[i] + 0.5;
        else if (e.key === 'ArrowDown' || e.key === 'ArrowLeft') next = eqGains[i] - 0.5;
        else if (e.key === 'Home') next = 0;
        if (next === null) return;
        e.preventDefault();
        pushUndoSnapshot(makeDspSnapshot());
        applyBandGain(next);
        syncStudioActionButtons();
      });
    });
  }

  function renderPresetMenu(focusCustomInput = false, renameTarget = null) {
    const menu = document.getElementById('studio-preset-menu');
    const lbl = document.getElementById('fx-presets-label');
    if (lbl) lbl.textContent = activePresetName;
    if (!menu) return;
    menu.innerHTML = '';

    // Inline Save / Rename custom preset bar (zero native prompt() dependency)
    const saveWrap = document.createElement('div');
    saveWrap.style.cssText = 'display:flex;gap:5px;padding-bottom:6px;border-bottom:1px solid rgba(107,72,41,0.4);';
    const inp = document.createElement('input');
    inp.id = 'custom-preset-name-input';
    inp.type = 'text';
    inp.className = 'search-input';
    inp.style.cssText = 'flex:1;padding:6px 8px;font-size:11px;min-width:0;';
    inp.placeholder = renameTarget ? 'Rename preset...' : 'Save as custom name...';
    inp.value = renameTarget ? renameTarget.name : '';
    const saveBtn = document.createElement('button');
    saveBtn.type = 'button';
    saveBtn.className = 'mech-mini-btn active';
    saveBtn.textContent = renameTarget ? 'Rename' : 'Save';
    saveBtn.onclick = (e) => {
      e.stopPropagation();
      const name = inp.value.trim();
      if (!name) return;
      if (renameTarget) {
        const wasActive = activePresetName === renameTarget.name;
        renameTarget.name = name;
        if (wasActive) activePresetName = name;
        showToast(`Renamed preset to "${name}"`);
      } else {
        const entry = {
          id: `cp-${Date.now()}`,
          name,
          snapshot: makeDspSnapshot(),
        };
        entry.snapshot.activePresetName = name;
        customPresets.push(entry);
        activePresetName = name;
        showToast(`Saved custom preset "${name}"`);
      }
      saveStudioPersistence();
      renderPresetMenu();
    };
    saveWrap.append(inp, saveBtn);
    const closeMenuBtn = document.createElement('button');
    closeMenuBtn.type = 'button';
    closeMenuBtn.className = 'studio-preset-icon-btn';
    closeMenuBtn.title = 'Close preset menu';
    closeMenuBtn.setAttribute('aria-label', 'Close preset menu');
    closeMenuBtn.textContent = '×';
    closeMenuBtn.onclick = (e) => { e.stopPropagation(); menu.hidden = true; };
    saveWrap.appendChild(closeMenuBtn);
    menu.appendChild(saveWrap);

    const hdr1 = document.createElement('div');
    hdr1.className = 'studio-preset-section-lbl';
    hdr1.textContent = 'SOUND BANK (9 PRESETS)';
    menu.appendChild(hdr1);

    Object.keys(EQ_PRESETS).forEach((name) => {
      const item = document.createElement('button');
      item.type = 'button';
      item.className = 'studio-preset-opt' + (activePresetName === name ? ' active' : '');
      item.innerHTML = `<span>${name}</span><span>${activePresetName === name ? '●' : ''}</span>`;
      item.onclick = () => {
        pushUndoSnapshot(makeDspSnapshot());
        activePresetName = name;
        eqGains = [...EQ_PRESETS[name]];
        menu.hidden = true;
        syncStudioUiAll(); applyDspParameters(); kickVuMeters();
        if (authToken) pushCloudSync({ settings: { dark_preset: activeThemeId, eq_preset: name } });
      };
      menu.appendChild(item);
    });

    if (customPresets.length) {
      const hdr2 = document.createElement('div');
      hdr2.className = 'studio-preset-section-lbl';
      hdr2.textContent = 'USER CUSTOM PRESETS';
      menu.appendChild(hdr2);

      customPresets.forEach((cp) => {
        const row = document.createElement('div');
        row.className = 'studio-preset-row';
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'studio-preset-opt' + (activePresetName === cp.name ? ' active' : '');
        btn.innerHTML = `<span>${cp.name}</span><span>${activePresetName === cp.name ? '●' : ''}</span>`;
        btn.onclick = () => {
          menu.hidden = true;
          applyDspSnapshot(cp.snapshot || { activePresetName: cp.name, eqGains: cp.gains || EQ_PRESETS.Custom }, true);
          kickVuMeters();
        };
        const ren = document.createElement('button');
        ren.type = 'button';
        ren.className = 'studio-preset-icon-btn';
        ren.title = 'Rename custom preset';
        ren.textContent = '✎';
        ren.onclick = (e) => { e.stopPropagation(); renderPresetMenu(true, cp); };
        const del = document.createElement('button');
        del.type = 'button';
        del.className = 'studio-preset-icon-btn danger';
        del.title = 'Delete custom preset';
        del.textContent = '✕';
        del.onclick = (e) => {
          e.stopPropagation();
          customPresets = customPresets.filter((x) => x.id !== cp.id);
          if (activePresetName === cp.name) activePresetName = 'Custom';
          saveStudioPersistence();
          renderPresetMenu();
        };
        row.append(btn, ren, del);
        menu.appendChild(row);
      });
    }

    if (focusCustomInput) setTimeout(() => inp.focus(), 20);
  }

  function syncStudioActionButtons() {
    const aBtn = document.getElementById('ab-slot-a');
    const bBtn = document.getElementById('ab-slot-b');
    const copyBtn = document.getElementById('ab-copy-btn');
    const undoBtn = document.getElementById('eq-undo-btn');
    const redoBtn = document.getElementById('eq-redo-btn');
    if (aBtn) aBtn.classList.toggle('active', activeAbSlot === 'A');
    if (bBtn) bBtn.classList.toggle('active', activeAbSlot === 'B');
    if (copyBtn) copyBtn.textContent = activeAbSlot === 'A' ? 'A→B' : 'B→A';
    if (undoBtn) undoBtn.disabled = eqUndoStack.length === 0;
    if (redoBtn) redoBtn.disabled = eqRedoStack.length === 0;

    document.getElementById('fx-slowed-btn')?.classList.toggle('active', isSlowedReverb);
    document.getElementById('fx-reverb-btn')?.classList.toggle('active', isReverb);
    document.getElementById('fx-karaoke-btn')?.classList.toggle('active', isKaraoke);
    document.getElementById('fx-presets-btn')?.classList.toggle('active', activePresetName !== 'Flat');
    const lbl = document.getElementById('fx-presets-label');
    if (lbl) lbl.textContent = activePresetName;
  }

  function syncAdvancedCapabilities() {
    const capWrap = document.getElementById('adv-capabilities-list');
    const engEl = document.getElementById('adv-engine-label');
    if (engEl) engEl.textContent = pitchWorkletReady ? 'Web Audio PCM + AudioWorklet Pitch' : 'Web Audio PCM Graph';
    if (!capWrap) return;
    const rows = [
      ['10-Band EQ + Shelves', 'REAL DSP', true],
      ['Pre-Amp & Master Out', 'REAL DSP', true],
      ['Spatial M/S Width', 'REAL DSP', true],
      ['Convolution Reverb', 'REAL DSP', true],
      ['Karaoke M/S Cut', 'REAL DSP', true],
      ['Independent Pitch', pitchWorkletReady ? 'WORKLET' : 'COUPLED', pitchWorkletReady],
      ['Stereo L/R VU + FFT', 'REAL PCM', true],
    ];
    capWrap.innerHTML = rows.map(([name, badge, ok]) =>
      `<div class="adv-cap-row"><span class="adv-cap-badge${ok ? '' : ' warn'}">${badge}</span><span>${name}</span></div>`
    ).join('');
  }

  function syncAdvancedSliders() {
    const bind = (id, valId, value, fmt) => {
      const inp = document.getElementById(id);
      const out = document.getElementById(valId);
      if (inp) inp.value = String(value);
      if (out) out.textContent = fmt(value);
    };
    bind('adv-master-gain', 'adv-master-gain-val', masterGainDb, (v) => `${v >= 0 ? '+' : ''}${v.toFixed(1)} dB`);
    bind('adv-reverb-mix', 'adv-reverb-mix-val', reverbMix, (v) => `${Math.round(v * 100)}%`);
    bind('adv-room-size', 'adv-room-size-val', reverbRoomSize, (v) => `${Math.round(v * 100)}%`);
    bind('adv-reverb-decay', 'adv-reverb-decay-val', reverbDecay, (v) => `${v.toFixed(1)}s`);
    bind('adv-slowed-depth', 'adv-slowed-depth-val', slowedDepth, (v) => `${Math.round(v * 100)}%`);
    bind('adv-vocal-depth', 'adv-vocal-depth-val', vocalAttenuation, (v) => `${Math.round(v * 100)}%`);
    syncAdvancedCapabilities();
  }

  function syncStudioUiAll() {
    renderEqFaders();
    renderMechanicalKnobs();
    renderPresetMenu();
    syncStudioActionButtons();
    syncAdvancedSliders();
    drawResponseAnalyzer();
    updateClipAndStatusBadges();
  }

  let studioInitialized = false;
  function initEqStudio() {
    syncStudioUiAll();
    kickVuMeters();
    if (studioInitialized) return;
    studioInitialized = true;

    const pwrBtn = document.getElementById('eq-bypass-btn');
    if (pwrBtn) {
      pwrBtn.onclick = () => {
        eqEnabled = !eqEnabled;
        syncStudioUiAll(); applyDspParameters(); kickVuMeters();
      };
    }

    document.getElementById('clip-warning-badge')?.addEventListener('click', () => {
      clipLatched = false;
      clipLeftHot = false;
      clipRightHot = false;
      updateClipAndStatusBadges();
    });

    const presetsBtn = document.getElementById('fx-presets-btn');
    const presetMenu = document.getElementById('studio-preset-menu');
    const saveCustomBtn = document.getElementById('eq-save-custom-btn');
    if (presetsBtn && presetMenu) {
      presetsBtn.onclick = (e) => {
        e.stopPropagation();
        if (presetMenu.hidden) { renderPresetMenu(false); presetMenu.hidden = false; }
        else { presetMenu.hidden = true; }
      };
      if (saveCustomBtn) {
        saveCustomBtn.onclick = (e) => {
          e.stopPropagation();
          presetMenu.hidden = false;
          renderPresetMenu(true);
        };
      }
      document.addEventListener('click', (e) => {
        if (!presetMenu.hidden && !presetMenu.contains(e.target) && e.target !== presetsBtn && e.target !== saveCustomBtn) {
          presetMenu.hidden = true;
        }
      });
      document.addEventListener('keydown', (e) => {
        if (e.key === 'Escape' && !presetMenu.hidden) {
          presetMenu.hidden = true;
        }
      });
    }

    const switchAbSlot = (slot) => {
      if (slot === activeAbSlot) return;
      const current = makeDspSnapshot();
      if (activeAbSlot === 'A') {
        slotASnapshot = current;
        activeAbSlot = 'B';
        applyDspSnapshot(slotBSnapshot || current, false);
      } else {
        slotBSnapshot = current;
        activeAbSlot = 'A';
        applyDspSnapshot(slotASnapshot || current, false);
      }
      saveStudioPersistence();
    };
    document.getElementById('ab-slot-a')?.addEventListener('click', () => switchAbSlot('A'));
    document.getElementById('ab-slot-b')?.addEventListener('click', () => switchAbSlot('B'));
    document.getElementById('ab-copy-btn')?.addEventListener('click', () => {
      const snap = makeDspSnapshot();
      if (activeAbSlot === 'A') slotBSnapshot = JSON.parse(JSON.stringify(snap));
      else slotASnapshot = JSON.parse(JSON.stringify(snap));
      drawResponseAnalyzer();
      saveStudioPersistence();
      showToast(`Copied slot ${activeAbSlot} into ${activeAbSlot === 'A' ? 'B' : 'A'}`);
    });

    document.getElementById('eq-undo-btn')?.addEventListener('click', () => {
      if (!eqUndoStack.length) return;
      eqRedoStack.push(makeDspSnapshot());
      const prev = eqUndoStack.pop();
      applyDspSnapshot(prev, false);
    });
    document.getElementById('eq-redo-btn')?.addEventListener('click', () => {
      if (!eqRedoStack.length) return;
      eqUndoStack.push(makeDspSnapshot());
      const next = eqRedoStack.pop();
      applyDspSnapshot(next, false);
    });

    document.getElementById('eq-zero-btn')?.addEventListener('click', () => {
      pushUndoSnapshot(makeDspSnapshot());
      activePresetName = 'Flat';
      eqGains = [...EQ_PRESETS.Flat];
      syncStudioUiAll(); applyDspParameters(); kickVuMeters();
    });

    const advBtn = document.getElementById('eq-advanced-btn');
    const advDrawer = document.getElementById('studio-advanced-drawer');
    if (advBtn && advDrawer) {
      advBtn.onclick = () => {
        const nextOpen = advDrawer.hidden;
        advDrawer.hidden = !nextOpen;
        advBtn.classList.toggle('active', nextOpen);
        advBtn.setAttribute('aria-expanded', String(nextOpen));
      };
    }

    const bindAdvRange = (id, valId, assignFn, fmt) => {
      const inp = document.getElementById(id);
      if (!inp) return;
      inp.addEventListener('input', () => {
        const v = Number(inp.value);
        assignFn(v);
        const out = document.getElementById(valId);
        if (out) out.textContent = fmt(v);
        applyDspParameters(); kickVuMeters();
      });
    };
    bindAdvRange('adv-master-gain', 'adv-master-gain-val', (v) => { masterGainDb = v; }, (v) => `${v >= 0 ? '+' : ''}${v.toFixed(1)} dB`);
    bindAdvRange('adv-reverb-mix', 'adv-reverb-mix-val', (v) => { reverbMix = v; }, (v) => `${Math.round(v * 100)}%`);
    bindAdvRange('adv-room-size', 'adv-room-size-val', (v) => { reverbRoomSize = v; }, (v) => `${Math.round(v * 100)}%`);
    bindAdvRange('adv-reverb-decay', 'adv-reverb-decay-val', (v) => { reverbDecay = v; }, (v) => `${v.toFixed(1)}s`);
    bindAdvRange('adv-slowed-depth', 'adv-slowed-depth-val', (v) => { slowedDepth = v; }, (v) => `${Math.round(v * 100)}%`);
    bindAdvRange('adv-vocal-depth', 'adv-vocal-depth-val', (v) => { vocalAttenuation = v; }, (v) => `${Math.round(v * 100)}%`);

    document.getElementById('fx-slowed-btn')?.addEventListener('click', () => {
      isSlowedReverb = !isSlowedReverb;
      if (isSlowedReverb) {
        if (!isReverb) isReverb = true;
      }
      syncStudioUiAll(); applyDspParameters(); kickVuMeters();
    });
    document.getElementById('fx-reverb-btn')?.addEventListener('click', () => {
      isReverb = !isReverb;
      syncStudioUiAll(); applyDspParameters(); kickVuMeters();
    });
    document.getElementById('fx-karaoke-btn')?.addEventListener('click', () => {
      isKaraoke = !isKaraoke;
      syncStudioUiAll(); applyDspParameters(); kickVuMeters();
    });
    document.getElementById('fx-reset-all-btn')?.addEventListener('click', () => {
      pushUndoSnapshot(makeDspSnapshot());
      isSlowedReverb = false; isKaraoke = false; isReverb = false;
      playbackSpeed = 1.0; pitchSemitones = 0.0;
      bassBoost = 0.0; trebleBoost = 0.0; spatialBoost = 0.30; preampDb = 0.0; masterGainDb = 0.0;
      reverbMix = 0.35; reverbDecay = 2.5; reverbRoomSize = 0.62; slowedDepth = 0.65; vocalAttenuation = 0.85;
      activePresetName = 'Flat'; eqGains = [...EQ_PRESETS.Flat];
      clipLatched = false;
      if (presetMenu) presetMenu.hidden = true;
      syncStudioUiAll(); applyDspParameters(); kickVuMeters();
    });
  }

  function initSpectrumLoop() {
    const canvas = document.getElementById('np-spectrum-canvas');
    if (!canvas) return;
    const barCount = 48;
    const freqData = new Uint8Array(64);
    const levels = new Float32Array(barCount).fill(0.08);
    let tick = 0;
    function frame() {
      const rect = canvas.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0 && !document.hidden) {
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        const targetW = Math.round(rect.width * dpr);
        const targetH = Math.round(rect.height * dpr);
        if (canvas.width !== targetW || canvas.height !== targetH) {
          canvas.width = targetW; canvas.height = targetH;
        }
        const ctx = canvas.getContext('2d');
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, rect.width, rect.height);
        const playing = !activeAudio.paused && !!activeAudio.src;
        const useFft = playing && analyser && activeAudio === localAudio;
        if (useFft) {
          analyser.getByteFrequencyData(freqData);
          if (typeof window.__muxisSetStageEnergy === 'function') {
            let bassSum = 0;
            const n = Math.min(8, freqData.length);
            for (let k = 0; k < n; k++) bassSum += freqData[k];
            window.__muxisSetStageEnergy((bassSum / (n * 255)) * 0.85);
          }
        } else if (playing && typeof window.__muxisSetStageEnergy === 'function') {
          window.__muxisSetStageEnergy(0.28 + 0.14 * Math.sin(tick * 0.09));
        }
        const t = THEMES[activeThemeId] || THEMES.obsidian_aurora;
        const cx = rect.width * 0.5;
        const cy = rect.height * 0.5;
        const artR = Math.min(cx, cy) * 0.60;
        const innerR = artR + 5;
        const maxLen = Math.min(cx, cy) - innerR - 5;
        tick++;

        ctx.beginPath();
        ctx.arc(cx, cy, innerR - 2, 0, Math.PI * 2);
        ctx.strokeStyle = playing ? t.accent : 'rgba(255,255,255,0.16)';
        ctx.globalAlpha = playing ? 0.45 : 0.25;
        ctx.lineWidth = 1.4;
        ctx.stroke();
        ctx.globalAlpha = 1;

        for (let i = 0; i < barCount; i++) {
          const symRatio = 1 - Math.abs(2 * (i / barCount) - 1);
          const bin = Math.min(barCount - 1, Math.round((1 - symRatio) * (barCount - 1)));
          const target = useFft
            ? Math.max(0.08, freqData[bin % freqData.length] / 255)
            : (playing ? 0.22 + 0.65 * Math.abs(Math.sin(tick * 0.08 + bin * 0.34) * Math.cos(tick * 0.04 - bin * 0.18)) : 0.08);
          levels[bin] += (target - levels[bin]) * 0.26;
          const angle = -Math.PI / 2 + (i / barCount) * Math.PI * 2;
          const len = Math.max(4, levels[bin] * maxLen);
          const x1 = cx + Math.cos(angle) * innerR;
          const y1 = cy + Math.sin(angle) * innerR;
          const x2 = cx + Math.cos(angle) * (innerR + len);
          const y2 = cy + Math.sin(angle) * (innerR + len);
          ctx.beginPath();
          ctx.moveTo(x1, y1);
          ctx.lineTo(x2, y2);
          ctx.strokeStyle = symRatio < 0.34 ? t.accent : (symRatio < 0.68 ? t.secondary : t.tertiary);
          ctx.lineWidth = 3.2;
          ctx.lineCap = 'round';
          ctx.globalAlpha = playing ? 0.92 : 0.45;
          ctx.stroke();
        }
        ctx.globalAlpha = 1;
      }
      requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
  }

  // =========================================================================
  // PLAYLISTS, ALBUMS, ARTISTS & RENDERERS
  // =========================================================================
  function createPlaylist(title, initialTrack) {
    const existing = playlists.find((p) => p.title.toLowerCase() === title.toLowerCase());
    if (existing) {
      if (initialTrack && !existing.tracks.some((t) => (t.track_uri || t.url || t.id) === (initialTrack.track_uri || initialTrack.url || initialTrack.id))) {
        existing.tracks.push(normalizeTrackDto(initialTrack));
      }
    } else {
      playlists.unshift({ title, tracks: initialTrack ? [normalizeTrackDto(initialTrack)] : [] });
    }
    saveJson('muxis_pwa_playlists', playlists);
    renderLibraryArea();
    if (authToken) pushAllStateToCloud();
    showToast(`Saved to playlist "${title}"`);
  }

  function openPlaylistPicker(track) {
    pendingAddTrack = track;
    const sheet = document.getElementById('playlist-picker-backdrop');
    const list = document.getElementById('picker-playlists-list');
    list.innerHTML = '';
    if (!playlists.length) {
      list.innerHTML = '<div style="font-size:13px;color:var(--text-muted);padding:10px;">Create your first playlist above.</div>';
    } else {
      playlists.forEach((pl) => {
        const row = document.createElement('div'); row.className = 'track-row liquid-card';
        row.innerHTML = `<div class="track-art"><span style="color:var(--accent);">&#9776;</span></div><div class="track-info"><strong></strong><span></span></div>`;
        row.querySelector('strong').textContent = pl.title;
        row.querySelector('span').textContent = `${pl.tracks.length} tracks`;
        row.addEventListener('click', () => { createPlaylist(pl.title, track); sheet.classList.remove('open'); });
        list.appendChild(row);
      });
    }
    sheet.classList.add('open');
  }

  function toPortableTrackUri(t) {
    const raw = String(t?.track_uri || t?.id || '').trim();
    if (/^(yt|sc|sp|isrc|cc|public):/i.test(raw)) return raw;
    if (raw.startsWith('yt-')) return `yt:${raw.slice(3)}`;
    if (raw.startsWith('sc-')) return `sc:${raw.slice(3)}`;
    if (raw.startsWith('sp-')) return `sp:${raw.slice(3)}`;
    if (t?.url && /^https?:\/\//i.test(t.url)) return t.url;
    if (t?.streamUrl && /^https?:\/\//i.test(t.streamUrl)) return t.streamUrl;
    return raw;
  }

  function hydrateCloudTrack(rf, fallbackBadge = 'SYNCED') {
    const raw = String(rf?.track_uri || '').trim();
    let id = raw;
    let source = 'local';
    if (/^yt[:-]/i.test(raw)) { id = `yt-${raw.replace(/^yt[:-]/i, '')}`; source = 'youtube'; }
    else if (/^sc[:-]/i.test(raw)) { id = `sc-${raw.replace(/^sc[:-]/i, '')}`; source = 'soundcloud'; }
    else if (/^sp[:-]/i.test(raw) || raw.startsWith('isrc:')) { id = raw.startsWith('isrc:') ? raw : `sp-${raw.replace(/^sp[:-]/i, '')}`; source = 'spotify'; }
    else if (raw) { id = `cloud-${raw}`; }
    return {
      id, track_uri: raw, source,
      title: rf.title || raw, artist: rf.artist || 'MUXIS', album: rf.album || '',
      artwork: rf.artwork_url || rf.artwork || '',
      url: raw.startsWith('http') ? raw : '',
      badge: source === 'youtube' ? 'YT' : (source === 'spotify' ? 'SPOTIFY' : (source === 'soundcloud' ? 'SC' : fallbackBadge))
    };
  }

  function normalizeTrackDto(t) {
    const uri = toPortableTrackUri(t);
    return { id: t.id, track_uri: uri, source: t.source || '', title: t.title, artist: t.artist || 'MUXIS', album: t.album || '', artwork: t.artwork || t.artworkUrl || '', url: t.url || t.streamUrl || '', badge: t.badge || t.audioFormat || 'TRACK' };
  }

  function buildArtworkTile(artUrl, fallbackChar = '&#9835;') {
    const artDiv = document.createElement('div'); artDiv.className = 'sq-art';
    if (artUrl) {
      const img = document.createElement('img');
      img.src = artUrl; img.alt = ''; img.width = 126; img.height = 126;
      img.style.cssText = 'width:100%;height:100%;object-fit:cover;';
      img.onerror = () => { artDiv.innerHTML = `<span>${fallbackChar}</span>`; };
      artDiv.appendChild(img);
    } else {
      artDiv.innerHTML = `<span>${fallbackChar}</span>`;
    }
    return artDiv;
  }

  function renderCarousel(elId, list) {
    const wrap = document.getElementById(elId); wrap.innerHTML = '';
    list.forEach((tr) => {
      const c = document.createElement('div'); c.className = 'muxis-sq-card liquid-card';
      const st = document.createElement('strong'); st.textContent = tr.title;
      const sm = document.createElement('small'); sm.textContent = tr.artist || '';
      c.append(buildArtworkTile(tr.artwork || tr.artworkUrl), st, sm);
      c.addEventListener('click', () => playTrack(tr, list));
      wrap.appendChild(c);
    });
  }

  function renderPlaylistCardCarousel(wrap, playlists, platformKey, fallbackBadge) {
    wrap.innerHTML = '';
    playlists.forEach((pl) => {
      const c = document.createElement('div'); c.className = 'muxis-sq-card liquid-card';
      const artUrl = pl.artworkUrl || pl.tracks?.[0]?.artworkUrl || pl.tracks?.[0]?.artwork || '';
      const st = document.createElement('strong'); st.textContent = pl.title || 'Playlist';
      const cnt = pl.trackCount || (pl.tracks || []).length;
      const sm = document.createElement('small'); sm.textContent = cnt ? `${cnt} tracks` : (pl.description || fallbackBadge || 'Playlist');
      c.append(buildArtworkTile(artUrl, fallbackBadge || '&#9835;'), st, sm);
      c.addEventListener('click', () => {
        activePlatformKey = platformKey;
        activePlatformSubTab = 'playlists';
        platformSearchResults = null;
        switchTab('platform');
        openAndHydrateHubPlaylist(pl);
      });
      wrap.appendChild(c);
    });
  }

  function renderTrackRows(container, list, playlistContextTitle = null) {
    container.innerHTML = '';
    if (!list.length) {
      const empty = document.createElement('div');
      empty.style.cssText = 'padding:18px;text-align:center;color:var(--text-muted);font-size:13px;border:1px dashed var(--border);border-radius:14px;';
      empty.textContent = 'No tracks yet.'; container.appendChild(empty); return;
    }
    list.forEach((t) => {
      const row = document.createElement('div');
      row.className = 'track-row liquid-card' + (currentTrack && currentTrack.id === t.id ? ' playing' : '');
      row.dataset.trackId = t.id;
      const art = document.createElement('div'); art.className = 'track-art';
      const imgSrc = t.artwork || t.artworkUrl;
      if (imgSrc) {
        const img = document.createElement('img'); img.src = imgSrc; img.alt = ''; img.width = 42; img.height = 42;
        img.onerror = () => { art.innerHTML = '<span style="color:var(--accent);font-weight:900;">&#9835;</span>'; };
        art.appendChild(img);
      } else { art.innerHTML = '<span style="color:var(--accent);font-weight:900;">&#9835;</span>'; }
      const info = document.createElement('div'); info.className = 'track-info';
      const title = document.createElement('strong'); title.textContent = t.title;
      const artLine = document.createElement('span'); artLine.textContent = t.artist || 'MUXIS';
      info.append(title, artLine);
      const pill = document.createElement('span'); pill.className = 'fmt-pill'; pill.textContent = t.badge || t.audioFormat || 'AUDIO';
      const nextBtn = document.createElement('button'); nextBtn.type = 'button'; nextBtn.className = 'pb-icon-btn'; nextBtn.innerHTML = '&#8627;';
      nextBtn.title = 'Play Next in Queue'; nextBtn.addEventListener('click', (e) => { e.stopPropagation(); enqueueTrack(t, true); });
      const addPlBtn = document.createElement('button'); addPlBtn.type = 'button'; addPlBtn.className = 'pb-icon-btn'; addPlBtn.innerHTML = '&#43;';
      addPlBtn.title = 'Add to Playlist'; addPlBtn.addEventListener('click', (e) => { e.stopPropagation(); openPlaylistPicker(t); });
      const fav = document.createElement('button'); fav.type = 'button'; fav.className = 'pb-icon-btn liquid-heart-btn' + (isFavorite(t.id) ? ' fav' : '');
      fav.innerHTML = buildLiquidHeartSvg(`row_${String(t.id || Math.random()).replace(/[^a-zA-Z0-9_-]/g, '')}`);
      fav.setAttribute('aria-pressed', String(isFavorite(t.id)));
      fav.addEventListener('click', (e) => {
        e.stopPropagation();
        toggleFavorite(t, fav);
      });
      if (!isRadioTrack(t)) {
        const dlBtn = document.createElement('button');
        dlBtn.type = 'button';
        const busy = activeDownloads.has(t.id);
        const saved = Boolean(findOfflineBlobTrack(t));
        dlBtn.className = 'pb-icon-btn' + (saved && !busy ? ' downloaded' : '');
        dlBtn.dataset.dlId = t.id;
        dlBtn.innerHTML = dlIconSvg(busy ? 'downloading' : (saved ? 'done' : 'idle'));
        dlBtn.title = busy ? 'Downloading to device...' : (saved ? 'Saved on device (tap to save copy)' : 'Download to Device');
        dlBtn.addEventListener('click', (e) => { e.stopPropagation(); downloadTrackToDevice(t); });
        row.append(art, info, pill, dlBtn, nextBtn, addPlBtn, fav);
      } else {
        row.append(art, info, pill, nextBtn, addPlBtn, fav);
      }
      if (playlistContextTitle) {
        const rm = document.createElement('button'); rm.type = 'button'; rm.className = 'pb-icon-btn'; rm.textContent = '×';
        rm.addEventListener('click', (e) => {
          e.stopPropagation();
          const pl = playlists.find((p) => p.title === playlistContextTitle);
          if (pl) { pl.tracks = pl.tracks.filter((x) => x.id !== t.id); saveJson('muxis_pwa_playlists', playlists); renderLibraryArea(); if (authToken) pushAllStateToCloud(); }
        });
        row.appendChild(rm);
      }
      row.addEventListener('click', () => {
        if (container.id === 'search-results-list' && !isRadioTrack(t)) playTrackWithRadio(t);
        else playTrack(t, list);
      });
      container.appendChild(row);
    });
  }

  function renderLibraryArea() {
    const subActions = document.getElementById('library-sub-actions');
    const area = document.getElementById('library-content-area');
    subActions.style.display = 'none'; subActions.innerHTML = ''; area.innerHTML = '';
    updateLibrarySummary();

    const applyFilterSort = (tracks) => {
      let arr = tracks.filter((t) => !libSearch || `${t.title} ${t.artist} ${t.album}`.toLowerCase().includes(libSearch));
      if (libSort === 'title') arr.sort((a, b) => (a.title || '').localeCompare(b.title || ''));
      else if (libSort === 'artist') arr.sort((a, b) => (a.artist || '').localeCompare(b.artist || ''));
      return arr;
    };

    if (openPlaylistTitle) {
      const pl = playlists.find((p) => p.title === openPlaylistTitle);
      if (pl) {
        subActions.style.display = 'flex'; subActions.style.gap = '8px'; subActions.style.flexWrap = 'wrap';
        const backBtn = document.createElement('button'); backBtn.type = 'button'; backBtn.className = 'ghost-btn-sm'; backBtn.textContent = '← All Playlists';
        backBtn.onclick = () => { openPlaylistTitle = null; renderLibraryArea(); };
        const playAllBtn = document.createElement('button'); playAllBtn.type = 'button'; playAllBtn.className = 'prism-btn-sm'; playAllBtn.textContent = `▶ Play "${pl.title}"`;
        playAllBtn.onclick = () => { if (pl.tracks.length) playTrack(pl.tracks[0], pl.tracks); };
        const dlAllBtn = document.createElement('button'); dlAllBtn.type = 'button'; dlAllBtn.className = 'ghost-btn-sm'; dlAllBtn.textContent = '⬇ Download All';
        dlAllBtn.onclick = () => downloadPlaylistToDevice(pl.tracks, pl.title);
        const delBtn = document.createElement('button'); delBtn.type = 'button'; delBtn.className = 'ghost-btn-sm'; delBtn.style.color = '#fca5a5'; delBtn.textContent = 'Delete Playlist';
        delBtn.onclick = () => {
          const title = pl.title; playlists = playlists.filter((x) => x.title !== title); saveJson('muxis_pwa_playlists', playlists);
          if (authToken) pushCloudSync({ mutations: [{ entityType: 'playlist', action: 'delete', data: { title } }] });
          openPlaylistTitle = null; renderLibraryArea();
        };
        subActions.append(backBtn, playAllBtn, dlAllBtn, delBtn);
        renderTrackRows(area, applyFilterSort(pl.tracks), pl.title);
        return;
      }
    }

    if (openGroupFilter) {
      const combined = [...localTracks, ...favorites];
      const matches = combined.filter((t) => openGroupFilter.type === 'album' ? (t.album || 'Singles') === openGroupFilter.value : (t.artist || 'Unknown Artist') === openGroupFilter.value);
      subActions.style.display = 'flex'; subActions.innerHTML = `<button type="button" id="grp-back" class="ghost-btn-sm">&larr; Back to ${openGroupFilter.type}s</button>`;
      document.getElementById('grp-back').onclick = () => { openGroupFilter = null; renderLibraryArea(); };
      renderTrackRows(area, applyFilterSort(matches));
      return;
    }

    if (libFilter === 'playlists') {
      subActions.style.display = 'block';
      subActions.innerHTML = `<button type="button" id="new-pl-inline" class="prism-btn-sm">+ Create New Playlist</button>`;
      document.getElementById('new-pl-inline').onclick = () => openPlaylistPicker(null);
      if (!playlists.length) { area.innerHTML = '<div style="padding:18px;text-align:center;color:var(--text-muted);font-size:13px;">No playlists yet. Tap Create New Playlist!</div>'; return; }
      playlists.forEach((pl) => {
        const row = document.createElement('div'); row.className = 'track-row liquid-card';
        row.innerHTML = `<div class="track-art"><span style="color:var(--accent);">&#9776;</span></div><div class="track-info"><strong></strong><span></span></div><span class="fmt-pill">PLAYLIST</span>`;
        row.querySelector('strong').textContent = pl.title;
        row.querySelector('span').textContent = `${pl.tracks.length} tracks`;
        row.addEventListener('click', () => { openPlaylistTitle = pl.title; renderLibraryArea(); });
        area.appendChild(row);
      });
      return;
    }

    if (libFilter === 'albums' || libFilter === 'artists') {
      const map = new Map();
      [...localTracks, ...favorites].forEach((t) => {
        const k = libFilter === 'albums' ? (t.album || 'Singles & Unknown') : (t.artist || 'Unknown Artist');
        if (!map.has(k)) map.set(k, []);
        map.get(k).push(t);
      });
      if (!map.size) { area.innerHTML = '<div style="padding:18px;text-align:center;color:var(--text-muted);font-size:13px;">Import files or favorite tracks to browse.</div>'; return; }
      Array.from(map.entries()).forEach(([name, items]) => {
        const row = document.createElement('div'); row.className = 'track-row liquid-card';
        row.innerHTML = `<div class="track-art"><span style="color:var(--secondary);">&#9835;</span></div><div class="track-info"><strong></strong><span></span></div>`;
        row.querySelector('strong').textContent = name;
        row.querySelector('span').textContent = `${items.length} track(s)`;
        row.addEventListener('click', () => { openGroupFilter = { type: libFilter.slice(0, -1), value: name }; renderLibraryArea(); });
        area.appendChild(row);
      });
      return;
    }

    const base = libFilter === 'favorites' ? favorites : (libFilter === 'history' ? history : localTracks);
    renderTrackRows(area, applyFilterSort(base));
  }

  function renderNpQueue() {
    const cntEl = document.getElementById('np-queue-count-label');
    if (cntEl) cntEl.textContent = `${queue.length} ${queue.length === 1 ? 'track' : 'tracks'}`;
    const qChip = document.getElementById('np-queue-chip');
    if (qChip) {
      const curIdx = currentTrack ? queue.findIndex((t) => t.id === currentTrack.id) : (queue.length ? 0 : -1);
      qChip.textContent = queue.length > 0 ? `QUEUE ${Math.max(1, curIdx + 1)}/${queue.length}` : 'READY';
    }
    const listEl = document.getElementById('np-queue-list');
    if (!listEl) return;
    listEl.innerHTML = '';
    if (!queue.length) {
      listEl.innerHTML = '<div style="padding:22px;text-align:center;color:var(--text-muted);font-size:13px;border:1px dashed var(--border);border-radius:14px;">Queue is empty. Tap any track or + Play Next.</div>';
      return;
    }
    queue.forEach((t, idx) => {
      const isCur = Boolean(currentTrack && currentTrack.id === t.id);
      const row = document.createElement('div');
      row.className = 'queue-row' + (isCur ? ' playing' : '');
      row.dataset.trackId = t.id || '';

      const idxEl = document.createElement('span');
      idxEl.className = 'queue-idx';
      idxEl.textContent = isCur ? '▶' : String(idx + 1);

      const art = document.createElement('div');
      art.className = 'track-art';
      const imgSrc = t.artwork || t.artworkUrl;
      if (imgSrc) {
        const img = document.createElement('img');
        img.src = imgSrc; img.alt = ''; img.width = 42; img.height = 42;
        img.onerror = () => { art.innerHTML = '<span style="color:var(--accent);font-weight:900;">&#9835;</span>'; };
        art.appendChild(img);
      } else {
        art.innerHTML = '<span style="color:var(--accent);font-weight:900;">&#9835;</span>';
      }

      const info = document.createElement('div');
      info.className = 'track-info';
      const title = document.createElement('strong');
      title.textContent = t.title || 'Untitled';
      const sub = document.createElement('span');
      sub.textContent = t.artist || 'MUXIS';
      info.append(title, sub);

      const acts = document.createElement('div');
      acts.className = 'queue-row-actions';
      if (idx > 0) {
        const upBtn = document.createElement('button');
        upBtn.type = 'button'; upBtn.className = 'pb-icon-btn'; upBtn.title = 'Move Up'; upBtn.innerHTML = '&#8593;';
        upBtn.addEventListener('click', (e) => {
          e.stopPropagation();
          [queue[idx - 1], queue[idx]] = [queue[idx], queue[idx - 1]];
          renderNpQueue();
        });
        acts.appendChild(upBtn);
      }
      if (idx < queue.length - 1) {
        const dnBtn = document.createElement('button');
        dnBtn.type = 'button'; dnBtn.className = 'pb-icon-btn'; dnBtn.title = 'Move Down'; dnBtn.innerHTML = '&#8595;';
        dnBtn.addEventListener('click', (e) => {
          e.stopPropagation();
          [queue[idx + 1], queue[idx]] = [queue[idx], queue[idx + 1]];
          renderNpQueue();
        });
        acts.appendChild(dnBtn);
      }
      const rmBtn = document.createElement('button');
      rmBtn.type = 'button'; rmBtn.className = 'pb-icon-btn'; rmBtn.title = 'Remove from Queue'; rmBtn.textContent = '×';
      rmBtn.addEventListener('click', (e) => {
        e.stopPropagation();
        queue.splice(idx, 1);
        renderNpQueue();
      });
      acts.appendChild(rmBtn);

      row.append(idxEl, art, info, acts);
      row.addEventListener('click', () => playTrack(t, queue));
      listEl.appendChild(row);
    });
  }

  function highlightCurrentTrack() {
    document.querySelectorAll('.track-row').forEach((r) => r.classList.toggle('playing', currentTrack && r.dataset.trackId === currentTrack.id));
  }

  function renderHomeRecent() { renderTrackRows(document.getElementById('home-recent-list'), history.slice(0, 6)); }
  function updateLibrarySummary() { document.getElementById('lib-summary-line').textContent = `${localTracks.length} Local Tracks · ${playlists.length} Playlists · ${favorites.length} Favs`; }
  function isFavorite(id) { return favorites.some((f) => f.id === id || f.track_uri === id); }
  function buildLiquidHeartSvg(clipSuffix) {
    const cid = `lh_${clipSuffix}`;
    return `<svg class="liquid-heart-svg" viewBox="0 0 24 24" aria-hidden="true">
      <defs>
        <clipPath id="${cid}">
          <path d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"/>
        </clipPath>
      </defs>
      <g clip-path="url(#${cid})">
        <rect class="liquid-heart-fill-rect" x="0" y="0" width="24" height="24" fill="var(--highlight, #ff4d8d)"/>
      </g>
      <path d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round"/>
    </svg>`;
  }

  function updateFavButtonState(popTarget = null) {
    const fav = currentTrack && isFavorite(currentTrack.id);
    ['pb-fav-btn', 'np-fav-btn'].forEach((id) => {
      const btn = document.getElementById(id);
      if (!btn) return;
      if (!btn.querySelector('.liquid-heart-svg')) {
        btn.innerHTML = buildLiquidHeartSvg(id);
      }
      btn.classList.toggle('fav', Boolean(fav));
      btn.setAttribute('aria-pressed', String(Boolean(fav)));
      if (fav && popTarget === btn) {
        btn.classList.remove('is-liquid-pop');
        void btn.offsetWidth;
        btn.classList.add('is-liquid-pop');
        setTimeout(() => btn.classList.remove('is-liquid-pop'), 500);
      }
    });
  }

  function updateDownloadButtonState() {
    const pbBtn = document.getElementById('pb-dl-btn');
    const npBtn = document.getElementById('np-dl-btn');
    const radio = isRadioTrack(currentTrack);
    [pbBtn, npBtn].forEach((btn) => {
      if (!btn) return;
      if (!currentTrack || radio) {
        btn.style.display = 'none';
      } else {
        btn.style.display = 'grid';
        const busy = activeDownloads.has(currentTrack.id);
        const saved = Boolean(findOfflineBlobTrack(currentTrack));
        btn.classList.toggle('downloaded', saved && !busy);
        btn.innerHTML = dlIconSvg(busy ? 'downloading' : (saved ? 'done' : 'idle'));
        btn.title = busy ? 'Downloading to device...' : (saved ? 'Saved on device (tap to save copy)' : 'Download to Device');
      }
    });
  }

  function toggleFavorite(track, originBtn = null) {
    const uri = toPortableTrackUri(track);
    const idx = favorites.findIndex((f) => f.id === track.id || f.track_uri === uri);
    let added = false;
    if (idx >= 0) {
      favorites.splice(idx, 1);
      if (authToken) pushCloudSync({ mutations: [{ entityType: 'favorite', action: 'delete', data: { track_uri: uri } }] });
    } else {
      added = true;
      favorites.unshift(Object.assign(normalizeTrackDto(track), { track_uri: uri, badge: 'FAV' }));
      if (authToken) pushCloudSync({ favorites: [{ track_uri: uri, title: track.title, artist: track.artist || 'MUXIS', album: track.album || '' }] });
    }
    if (originBtn) {
      originBtn.classList.toggle('fav', added);
      originBtn.setAttribute('aria-pressed', String(added));
      if (added) {
        originBtn.classList.remove('is-liquid-pop');
        void originBtn.offsetWidth;
        originBtn.classList.add('is-liquid-pop');
      }
    }
    saveJson('muxis_pwa_favorites', favorites);
    updateFavButtonState(added ? (originBtn || document.getElementById('pb-fav-btn')) : null);
    renderLibraryArea();
    renderHomeRecent();
  }

  function getSpotlightPool() {
    const seen = new Set();
    const score = new Map();
    const byId = new Map();
    const consider = (tr, bonus = 0) => {
      if (!tr || !tr.title) return;
      const key = tr.id || `${tr.title}:${tr.artist || ''}`;
      if (!byId.has(key)) byId.set(key, tr);
      const cnt = playCounts[key] || playCounts[tr.id] || 0;
      const prev = score.get(key) || 0;
      score.set(key, Math.max(prev, cnt * 10 + bonus));
    };

    history.forEach((tr, idx) => consider(tr, Math.max(1, 20 - idx)));
    favorites.forEach((tr) => consider(tr, 8));
    ['youtube', 'spotify', 'soundcloud'].forEach((k) => {
      const d = platformLinks[k];
      if (!d?.isConnected) return;
      (d.recommendedTracks || []).forEach((tr) => consider(tr, 4));
      (d.likedTracks || []).forEach((tr) => consider(tr, 3));
    });
    trendingTracks.forEach((tr) => consider(tr, 2));
    FEATURED_TRACKS.forEach((tr) => consider(tr, 1));

    const ranked = [...byId.entries()]
      .sort((a, b) => (score.get(b[0]) || 0) - (score.get(a[0]) || 0))
      .map((e) => e[1]);
    for (const tr of ranked) {
      if (tr && !seen.has(tr.id)) seen.add(tr.id);
    }
    return ranked.slice(0, 8);
  }

  function renderHomeSmartSpotlight() {
    const titleEl = document.getElementById('spot-lead-title');
    const metaEl = document.getElementById('spot-lead-meta');
    const artEl = document.getElementById('spot-lead-art');
    const playBtn = document.getElementById('home-spotlight-play');
    const quickWrap = document.getElementById('spot-quick-wrap');
    const quickLbl = document.getElementById('spot-quick-label');
    const quickGrid = document.getElementById('spot-quick-grid');
    if (!titleEl || !metaEl || !artEl || !playBtn) return;

    const pool = getSpotlightPool();
    const lead = pool[0] || FEATURED_TRACKS[0];
    const hasPersonal = history.length > 0 || favorites.length > 0;
    const plays = lead ? (playCounts[lead.id] || 0) : 0;

    if (lead) {
      titleEl.textContent = lead.title || 'Featured Music';
      metaEl.textContent = hasPersonal && plays > 0
        ? `${lead.artist || 'MUXIS'} · ${plays} play${plays === 1 ? '' : 's'} · Ready in 1 tap`
        : `${lead.artist || 'Featured Artist'}${lead.album ? ` · ${lead.album}` : ''}`;
      artEl.onerror = () => { artEl.src = '../assets/muxis_app_icon.png'; };
      artEl.src = lead.artwork || lead.artworkUrl || '../assets/muxis_app_icon.png';
      artEl.parentElement.onclick = () => playTrack(lead, pool);
    }
    playBtn.innerHTML = hasPersonal ? '&#9654; Play Most Listened' : '&#9654; Play Featured';

    if (quickWrap && quickGrid && quickLbl) {
      const picks = pool.slice(1, 5);
      if (picks.length) {
        quickWrap.style.display = 'block';
        quickLbl.textContent = hasPersonal ? 'FREQUENTLY PLAYED & TOP PICKS' : 'TODAY\'S FEATURED PICKS';
        quickGrid.innerHTML = '';
        picks.forEach((tr) => {
          const tile = document.createElement('button');
          tile.type = 'button';
          tile.className = 'spot-pick-tile';
          const img = document.createElement('img');
          img.alt = '';
          img.width = 34; img.height = 34;
          img.src = tr.artwork || tr.artworkUrl || '../assets/muxis_mark_square.png';
          img.onerror = () => { img.src = '../assets/muxis_mark_square.png'; };
          const meta = document.createElement('div');
          meta.className = 'spot-pick-meta';
          const st = document.createElement('strong'); st.textContent = tr.title || 'Track';
          const sm = document.createElement('span'); sm.textContent = tr.artist || 'MUXIS';
          meta.append(st, sm);
          tile.append(img, meta);
          tile.addEventListener('click', () => playTrack(tr, pool));
          quickGrid.appendChild(tile);
        });
      } else {
        quickWrap.style.display = 'none';
      }
    }
  }

  function recordHistory(track) {
    const uri = track.url || track.streamUrl || track.id;
    if (track.id) {
      playCounts[track.id] = (playCounts[track.id] || 0) + 1;
      saveJson('muxis_pwa_play_counts', playCounts);
    }
    history = [Object.assign(normalizeTrackDto(track), { badge: 'PLAYED' }), ...history.filter((h) => h.id !== track.id)].slice(0, 30);
    saveJson('muxis_pwa_history', history); renderHomeRecent(); renderHomeSmartSpotlight();
    if (authToken) pushCloudSync({ history: [{ track_uri: uri, title: track.title, artist: track.artist || 'MUXIS', played_at: new Date().toISOString() }] });
  }

  // =========================================================================
  // TRENDING STREAMS, RADIO & SEARCH
  // =========================================================================
  function isPlayableStreamItem(t) {
    if (!t || !t.title) return false;
    return Boolean(t.streamUrl || t.url || (t.id && /^(yt|sc|sp|aud)-/i.test(String(t.id))));
  }

  function mapStreamItem(t) {
    return Object.assign({}, t, {
      url: t.streamUrl || t.url || '',
      artwork: t.artwork || t.artworkUrl || '',
      badge: t.badge || t.audioFormat || (t.source ? String(t.source).toUpperCase() : 'STREAM')
    });
  }

  async function loadTrendingStreams() {
    try {
      const [ytRes, scRes] = await Promise.allSettled([
        fetch(`${WORKER_URL}/api/stream/yt/home`),
        fetch(`${WORKER_URL}/api/stream/soundcloud/search?q=${encodeURIComponent('trending pop electronic hits')}`)
      ]);
      const ytList = ytRes.status === 'fulfilled' && ytRes.value.ok
        ? ((await ytRes.value.json()).tracks || []).filter(isPlayableStreamItem).map(mapStreamItem)
        : [];
      const scList = scRes.status === 'fulfilled' && scRes.value.ok
        ? ((await scRes.value.json()).tracks || []).filter(isPlayableStreamItem).map(mapStreamItem)
        : [];

      const merged = [];
      const seen = new Set();
      const maxLen = Math.max(ytList.length, scList.length);
      for (let i = 0; i < maxLen; i++) {
        for (const cand of [ytList[i], scList[i]]) {
          if (cand && cand.id && !seen.has(cand.id)) {
            seen.add(cand.id);
            merged.push(cand);
          }
        }
      }
      trendingTracks = merged.length ? merged : [];
      renderCarousel('home-trending-carousel', (trendingTracks.length ? trendingTracks : FEATURED_TRACKS).slice(0, 14));
      renderHomeSpotlightCarousel();
      renderHomeSmartSpotlight();
    } catch {
      if (!trendingTracks.length) renderCarousel('home-trending-carousel', FEATURED_TRACKS);
      renderHomeSpotlightCarousel();
      renderHomeSmartSpotlight();
    }
  }

  async function fetchRadioStations(query) {
    const path = query
      ? `/json/stations/search?name=${encodeURIComponent(query)}&limit=16&hidebroken=true&order=votes&reverse=true`
      : `/json/stations/topvote/24`;
    for (const mirror of RADIO_MIRRORS) {
      try {
        const res = await fetch(`${mirror}${path}`, { signal: AbortSignal.timeout(4500) });
        if (!res.ok) continue;
        const rows = await res.json();
        return rows
          .filter((s) => s.url_resolved && s.url_resolved.startsWith('https://'))
          .map((s) => ({
            id: `radio-${s.stationuuid}`,
            title: (s.name || 'FM Radio').trim(),
            artist: `${s.country || 'Global'} · ${s.bitrate || 128}kbps`,
            badge: 'FM LIVE',
            artwork: s.favicon && s.favicon.startsWith('https://') ? s.favicon : '',
            url: s.url_resolved
          }));
      } catch (_) {}
    }
    return [];
  }

  async function loadRadioStations(query, targetId) {
    const el = document.getElementById(targetId);
    if (!el) return;
    el.innerHTML = '<div style="padding:18px;color:var(--text-muted);font-size:13px;">Loading live FM stations...</div>';
    const stations = await fetchRadioStations(query);
    radioStations = stations;
    if (stations.length) {
      renderTrackRows(el, stations);
    } else {
      el.innerHTML = '<div style="padding:18px;color:var(--text-muted);font-size:13px;">Radio unavailable right now.</div>';
    }
  }

  function renderStoredSearchResults() {
    const listEl = document.getElementById('search-results-list');
    const metaEl = document.getElementById('search-results-meta');
    const clearBtn = document.getElementById('global-search-clear');
    if (clearBtn) clearBtn.style.display = lastSearchQuery ? 'inline-flex' : 'none';
    if (!listEl) return;
    if (!lastSearchQuery && !lastSearchResults.length) {
      if (metaEl) metaEl.textContent = 'Showing live trending suggestions';
      renderTrackRows(listEl, trendingTracks.length ? trendingTracks.slice(0, 12) : FEATURED_TRACKS);
      return;
    }
    const filtered = lastSearchResults.filter((t) => {
      if (lastSearchSourceFilter === 'all') return true;
      if (lastSearchSourceFilter === 'youtube') return String(t.id || '').startsWith('yt-') || t.source === 'youtube';
      if (lastSearchSourceFilter === 'soundcloud') return String(t.id || '').startsWith('sc-') || t.source === 'soundcloud';
      if (lastSearchSourceFilter === 'radio') return isRadioTrack(t);
      if (lastSearchSourceFilter === 'local') return t.source === 'local' || (!String(t.id || '').startsWith('yt-') && !String(t.id || '').startsWith('sc-') && !isRadioTrack(t));
      return true;
    });
    if (metaEl) metaEl.textContent = `${filtered.length} result(s) kept open for "${lastSearchQuery}"`;
    if (!filtered.length) {
      listEl.innerHTML = '<div style="padding:18px;color:var(--text-muted);font-size:13px;">No matching tracks or stations found in this source filter.</div>';
      return;
    }
    renderTrackRows(listEl, filtered);
  }

  async function runGlobalSearch() {
    const inp = document.getElementById('global-search-input');
    const q = inp ? inp.value.trim() : '';
    const listEl = document.getElementById('search-results-list');
    lastSearchQuery = q;
    if (!q) {
      lastSearchResults = [];
      renderStoredSearchResults();
      return;
    }
    listEl.innerHTML = '<div style="padding:18px;color:var(--text-muted);font-size:13px;">Searching YouTube Music, SoundCloud, radio, playlists &amp; library...</div>';

    const ql = q.toLowerCase();
    const playlistTracks = playlists.flatMap((p) => p.tracks || []);
    const localHits = [...localTracks, ...favorites, ...playlistTracks, ...FEATURED_TRACKS].filter((t) =>
      `${t.title || ''} ${t.artist || ''} ${t.album || ''}`.toLowerCase().includes(ql)
    );
    const [ytSearchRes, scSearchRes, radioRes] = await Promise.allSettled([
      fetch(`${WORKER_URL}/api/stream/yt/search?q=${encodeURIComponent(q)}`),
      fetch(`${WORKER_URL}/api/stream/soundcloud/search?q=${encodeURIComponent(q)}`),
      fetchRadioStations(q)
    ]);

    const ytHits = ytSearchRes.status === 'fulfilled' && ytSearchRes.value.ok
      ? ((await ytSearchRes.value.json()).tracks || []).filter(isPlayableStreamItem).map(mapStreamItem)
      : [];
    const scHits = scSearchRes.status === 'fulfilled' && scSearchRes.value.ok
      ? ((await scSearchRes.value.json()).tracks || []).filter(isPlayableStreamItem).map(mapStreamItem)
      : [];
    const stationHits = radioRes.status === 'fulfilled' ? radioRes.value : [];

    const streamHits = [];
    const seenIds = new Set();
    const maxLen = Math.max(ytHits.length, scHits.length);
    for (let i = 0; i < maxLen; i++) {
      for (const item of [ytHits[i], scHits[i]]) {
        if (item && item.id && !seenIds.has(item.id)) {
          seenIds.add(item.id);
          streamHits.push(item);
        }
      }
    }
    const merged = [];
    const uniq = new Set();
    for (const item of [...localHits, ...streamHits, ...stationHits]) {
      if (!item) continue;
      const k = item.id || `${item.title}:${item.artist || ''}`;
      if (!uniq.has(k)) { uniq.add(k); merged.push(item); }
    }
    lastSearchResults = merged;
    renderStoredSearchResults();
  }

  // =========================================================================
  // SLEEP TIMER, ACCOUNT ACTIONS & CLOUD SYNC
  // =========================================================================
  function setSleepTimer(minutes) {
    if (sleepInterval) { clearInterval(sleepInterval); sleepInterval = null; }
    const badge = document.getElementById('sleep-timer-badge');
    if (!minutes) { badge.textContent = ''; return; }
    sleepDeadline = Date.now() + minutes * 60 * 1000;
    showToast(`Sleep timer set for ${minutes} min`);
    sleepInterval = setInterval(() => {
      const rem = sleepDeadline - Date.now();
      if (rem <= 0) {
        clearInterval(sleepInterval); sleepInterval = null; badge.textContent = '';
        localAudio.pause(); streamAudio.pause(); updatePlayButtons(false);
        showToast('Sleep timer paused playback');
      } else {
        badge.textContent = `Sleep ${Math.ceil(rem / 60000)}m`;
      }
    }, 5000);
  }

  async function regenerateRecoveryKey() {
    if (!authToken) return;
    try {
      const res = await fetch(`${WORKER_URL}/api/auth/regenerate-recovery`, {
        method: 'POST', headers: { Authorization: `Bearer ${authToken}` }
      });
      const d = await res.json();
      if (d.recovery_key) {
        const box = document.getElementById('recovery-key-display');
        box.textContent = `Recovery Key (save safely): ${d.recovery_key}`;
        box.style.display = 'block';
      }
    } catch {}
  }

  async function deleteCloudAccount() {
    if (!authToken || !window.confirm('Permanently delete your MUXIS Cloud account and all cloud-synced playlists and favorites?')) return;
    try {
      const res = await fetch(`${WORKER_URL}/api/auth/account`, { method: 'DELETE', headers: { Authorization: `Bearer ${authToken}` } });
      if (res.ok) { showToast('Cloud account deleted'); signOutAll(); }
    } catch {}
  }

  function renderExplorePersonalized() {
    const artWrap = document.getElementById('explore-artists-wrap');
    const artEl = document.getElementById('explore-top-artists');
    const plWrap = document.getElementById('explore-playlists-wrap');
    const plEl = document.getElementById('explore-top-playlists');
    const fyWrap = document.getElementById('explore-for-you-wrap');
    const fyEl = document.getElementById('explore-for-you');
    if (!artEl || !plEl || !fyEl) return;

    const spRec = [...(platformLinks.spotify?.recommendedTracks || []), ...(platformLinks.spotify?.likedTracks || [])];
    const ytRec = [...(platformLinks.youtube?.recommendedTracks || []), ...(platformLinks.youtube?.likedTracks || [])];
    const forYou = [];
    const seenFy = new Set();
    const fallbackPool = trendingTracks.length ? trendingTracks : FEATURED_TRACKS;
    const maxLen = Math.max(spRec.length, ytRec.length, fallbackPool.length);
    for (let i = 0; i < maxLen && forYou.length < 16; i++) {
      for (const src of [spRec, ytRec, fallbackPool]) {
        const t = src[i];
        if (t && t.id && !seenFy.has(t.id)) { seenFy.add(t.id); forYou.push(t); }
      }
    }
    if (fyWrap) fyWrap.style.display = forYou.length ? 'block' : 'none';
    fyEl.innerHTML = '';
    forYou.slice(0, 12).forEach((tr) => {
      const c = document.createElement('div'); c.className = 'muxis-sq-card liquid-card';
      const st = document.createElement('strong'); st.textContent = tr.title;
      const sm = document.createElement('small'); sm.textContent = tr.artist || '';
      c.append(buildArtworkTile(tr.artwork || tr.artworkUrl), st, sm);
      c.addEventListener('click', () => playTrackWithRadio(tr));
      fyEl.appendChild(c);
    });

    const artistMap = new Map();
    forYou.forEach((tr) => {
      const name = String(tr.artist || '').replace(/[,&/].*$/, '').trim();
      if (!name || /^muxis|unknown artist$/i.test(name)) return;
      const cur = artistMap.get(name) || { name, count: 0, art: tr.artwork || tr.artworkUrl || '', src: tr.source || (String(tr.id || '').startsWith('sp-') ? 'spotify' : 'youtube') };
      cur.count++;
      if (!cur.art && (tr.artwork || tr.artworkUrl)) cur.art = tr.artwork || tr.artworkUrl;
      artistMap.set(name, cur);
    });
    const top10Artists = [...artistMap.values()].sort((a, b) => b.count - a.count).slice(0, 10);
    if (artWrap) artWrap.style.display = top10Artists.length ? 'block' : 'none';
    artEl.innerHTML = '';
    top10Artists.forEach((a, idx) => {
      const btn = document.createElement('button'); btn.type = 'button'; btn.className = 'artist-tile';
      const wrap = document.createElement('div'); wrap.className = 'artist-avatar-wrap';
      if (a.art) {
        const img = document.createElement('img'); img.src = a.art; img.alt = a.name;
        img.onerror = () => { wrap.innerHTML = '<span>&#9835;</span>'; };
        wrap.appendChild(img);
      } else { wrap.innerHTML = '<span>&#9835;</span>'; }
      const badge = document.createElement('span'); badge.className = 'artist-rank-badge'; badge.textContent = `#${idx + 1}`;
      wrap.appendChild(badge);
      const nm = document.createElement('strong'); nm.textContent = a.name;
      const src = document.createElement('small'); src.textContent = a.src === 'spotify' ? 'SPOTIFY' : (a.src === 'soundcloud' ? 'SC' : 'YT MUSIC');
      btn.append(wrap, nm, src);
      btn.addEventListener('click', async () => {
        showToast(`Starting ${a.name} radio...`);
        try {
          const r = await fetch(`${WORKER_URL}/api/stream/yt/search?q=${encodeURIComponent(`${a.name} top hits`)}`);
          if (r.ok) {
            const list = ((await r.json()).tracks || []).filter(isPlayableStreamItem).map(mapStreamItem);
            if (list.length) playTrackWithRadio(list[0]);
          }
        } catch (_) {}
      });
      artEl.appendChild(btn);
    });

    const mergedPls = [];
    const seenPl = new Set();
    const spPls = platformLinks.spotify?.playlists || [];
    const ytPls = platformLinks.youtube?.playlists || [];
    const maxPl = Math.max(spPls.length, ytPls.length);
    for (let i = 0; i < maxPl && mergedPls.length < 10; i++) {
      for (const [arr, key, badge] of [[spPls, 'spotify', 'S'], [ytPls, 'youtube', 'YT']]) {
        const pl = arr[i];
        if (pl && !seenPl.has(String(pl.title || '').toLowerCase())) {
          seenPl.add(String(pl.title || '').toLowerCase());
          mergedPls.push({ pl, key, badge });
        }
      }
    }
    if (plWrap) plWrap.style.display = mergedPls.length ? 'block' : 'none';
    plEl.innerHTML = '';
    mergedPls.forEach(({ pl, key, badge }) => {
      const c = document.createElement('div'); c.className = 'muxis-sq-card liquid-card';
      const artUrl = pl.artworkUrl || pl.tracks?.[0]?.artworkUrl || pl.tracks?.[0]?.artwork || '';
      const st = document.createElement('strong'); st.textContent = pl.title || 'Playlist';
      const cnt = pl.trackCount || (pl.tracks || []).length;
      const sm = document.createElement('small'); sm.textContent = cnt ? `${cnt} tracks` : badge;
      c.append(buildArtworkTile(artUrl, badge), st, sm);
      c.addEventListener('click', () => {
        activePlatformKey = key;
        activePlatformSubTab = 'playlists';
        platformSearchResults = null;
        switchTab('platform');
        openAndHydrateHubPlaylist(pl);
      });
      plEl.appendChild(c);
    });
  }

  async function pullCloudSync() {
    if (!authToken) return;
    try {
      const res = await fetch(`${WORKER_URL}/api/sync/pull`, { headers: { Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' } });
      if (res.status === 403) {
        const err = await res.json().catch(() => ({}));
        if (err.code === 'PWA_APPROVAL_REQUIRED') showGatePending(err.approval_status || 'pending', null, authUser?.email);
        return;
      }
      if (!res.ok) return;
      const d = await res.json();
      if (Array.isArray(d.favorites)) {
        d.favorites.forEach((rf) => {
          const hydrated = hydrateCloudTrack(rf, 'SYNCED');
          if (!favorites.some((f) => f.track_uri === rf.track_uri || f.id === hydrated.id)) {
            favorites.push(hydrated);
          }
        });
        saveJson('muxis_pwa_favorites', favorites);
      }
      if (Array.isArray(d.playlists)) {
        d.playlists.forEach((rpl) => {
          if (!playlists.some((p) => p.title === rpl.title)) {
            playlists.push({
              title: rpl.title,
              tracks: (rpl.tracks || []).map((t) => hydrateCloudTrack(t, 'SYNCED'))
            });
          }
        });
        saveJson('muxis_pwa_playlists', playlists);
      }
      if (d.settings?.dark_preset && THEMES[d.settings.dark_preset]) initTheme(d.settings.dark_preset);
      if (d.settings?.eq_preset && EQ_PRESETS[d.settings.eq_preset]) {
        activePresetName = d.settings.eq_preset; eqGains = [...EQ_PRESETS[activePresetName]]; initEqStudio();
      }
    } catch (_) {}
  }

  async function pushAllStateToCloud() {
    return pushCloudSync({
      playlists: playlists.map((pl) => ({ title: pl.title, tracks: pl.tracks.map(normalizeTrackDto) })),
      favorites: favorites.map(normalizeTrackDto),
      settings: { dark_preset: activeThemeId, eq_preset: activePresetName }
    });
  }

  async function pushCloudSync(payload) {
    if (!authToken) return;
    try {
      const fpInfo = window.MuxisTelemetry ? await window.MuxisTelemetry.getFingerprint().catch(() => null) : null;
      await fetch(`${WORKER_URL}/api/sync/push`, {
        method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify(Object.assign({
          device: {
            name: /iPhone|iPad/i.test(navigator.userAgent) ? 'iPhone PWA' : 'Web PWA',
            platform: 'pwa',
            client_version: '1.2.47',
            fingerprint_id: fpInfo?.visitorId || localStorage.getItem('muxis_fp_visitor_id') || localStorage.getItem('muxis_visitor_cid') || ''
          }
        }, payload))
      });
    } catch (_) {}
  }

  // =========================================================================
  // STREAMING PLATFORM CONNECTIONS & PLATFORM STREAM HUBS (YT / SPOTIFY / SC)
  // =========================================================================
  async function enqueuePlaylist(pl, playNext = false) {
    if (!pl) return;
    let list = pl.tracks || [];
    if (!list.length && pl.id) {
      showToast(`Loading "${pl.title}"...`);
      try {
        const res = await fetch(
          `${WORKER_URL}/api/stream/links/playlist-tracks?platform=${encodeURIComponent(activePlatformKey)}&playlistId=${encodeURIComponent(pl.id)}&playlistTitle=${encodeURIComponent(pl.title || '')}`,
          { headers: { Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' } }
        );
        if (res.ok) {
          const d = await res.json();
          list = d.tracks || [];
          if (list.length) {
            pl.tracks = list;
            pl.trackCount = Math.max(pl.trackCount || 0, list.length);
            saveJson('muxis_pwa_platform_links', platformLinks);
          }
        }
      } catch (_) {}
    }
    if (!list.length) {
      showToast(`Could not load tracks for "${pl.title}".`);
      return;
    }
    const existingIds = new Set(queue.map((t) => t.id));
    const unique = list.filter((t) => t?.id && !existingIds.has(t.id));
    if (!unique.length) {
      showToast(`All tracks from "${pl.title}" are already queued.`);
      return;
    }
    if (!queue.length) {
      queue = [...unique];
      renderNpQueue();
      showToast(`Queued ${unique.length} tracks from "${pl.title}"`);
      return;
    }
    const nextQueue = [...queue];
    if (playNext && currentTrack) {
      const idx = nextQueue.findIndex((t) => t.id === currentTrack.id);
      nextQueue.splice(idx >= 0 ? idx + 1 : 0, 0, ...unique);
    } else {
      nextQueue.push(...unique);
    }
    queue = nextQueue;
    renderNpQueue();
    showToast(`${playNext ? 'Up next' : 'Queued'}: ${unique.length} tracks from "${pl.title}"`);
  }

  function enqueueTrack(track, playNext = true) {
    if (!track) return;
    if (!queue.length) {
      playTrack(track, [track]);
      return;
    }
    const clean = queue.filter((t) => t.id !== track.id);
    if (playNext && currentTrack) {
      const idx = clean.findIndex((t) => t.id === currentTrack.id);
      clean.splice(idx >= 0 ? idx + 1 : 0, 0, track);
    } else {
      clean.push(track);
    }
    queue = clean;
    renderNpQueue();
    showToast(playNext ? `Up next: ${track.title}` : `Queued: ${track.title}`);
  }

  function captureOAuthReturns() {
    try {
      const qs = new URLSearchParams(window.location.search);
      const spSrvStatus = qs.get('sp_oauth');
      const code = qs.get('code');
      const oauthErr = qs.get('error');
      const state = qs.get('state') || '';
      if (spSrvStatus && state.startsWith('sp_oauth_')) {
        localStorage.setItem('muxis_sp_srv_return_status', spSrvStatus);
        localStorage.setItem('muxis_sp_srv_state', state);
        qs.delete('sp_oauth'); qs.delete('state');
        const cleanQs = qs.toString();
        window.history.replaceState({}, '', `${window.location.pathname}${cleanQs ? '?' + cleanQs : ''}${window.location.hash}`);
        return;
      }
      if ((code || oauthErr) && (state.startsWith('sp_pkce_') || state.startsWith('sc_pkce_'))) {
        localStorage.setItem('muxis_oauth_return_platform', state.startsWith('sp_pkce_') ? 'spotify' : 'soundcloud');
        if (code) localStorage.setItem('muxis_oauth_return_code', code);
        if (oauthErr) localStorage.setItem('muxis_oauth_return_err', oauthErr);
        qs.delete('code'); qs.delete('error'); qs.delete('state');
        const cleanQs = qs.toString();
        window.history.replaceState({}, '', `${window.location.pathname}${cleanQs ? '?' + cleanQs : ''}${window.location.hash}`);
      }
    } catch (_) {}
  }

  async function completePendingOAuth() {
    const ytState = localStorage.getItem('muxis_yt_pending_state');
    const ytSecret = localStorage.getItem('muxis_yt_pending_secret');
    const ytTs = Number(localStorage.getItem('muxis_yt_pending_ts') || '0');
    if (ytState && ytSecret && authToken) {
      if (ytTs && Date.now() - ytTs > 5 * 60 * 1000) {
        localStorage.removeItem('muxis_yt_pending_state');
        localStorage.removeItem('muxis_yt_pending_secret');
        localStorage.removeItem('muxis_yt_pending_ts');
      } else {
        try {
          const poll = await fetch(`${WORKER_URL}/api/auth/google/poll`, {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ state: ytState, poll_secret: ytSecret })
          });
          const pData = await poll.json().catch(() => ({}));
          if (pData.status === 'complete' || pData.status === 'error' || pData.status === 'expired') {
            localStorage.removeItem('muxis_yt_pending_state');
            localStorage.removeItem('muxis_yt_pending_secret');
            localStorage.removeItem('muxis_yt_pending_ts');
            if (pData.status === 'complete') {
              await finishGoogleYouTubeConnect(pData);
              return;
            }
          }
        } catch (_) {}
      }
    }

    const srvState = localStorage.getItem('muxis_sp_srv_state');
    const srvSecret = localStorage.getItem('muxis_sp_srv_poll_secret');
    const srvStatus = localStorage.getItem('muxis_sp_srv_return_status');
    if (srvState && srvSecret && srvStatus && authToken) {
      localStorage.removeItem('muxis_sp_srv_state');
      localStorage.removeItem('muxis_sp_srv_poll_secret');
      localStorage.removeItem('muxis_sp_srv_return_status');
      showToast('Completing Spotify sign-in...');
      try {
        const res = await fetch(`${WORKER_URL}/api/auth/spotify/poll`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
          body: JSON.stringify({ state: srvState, poll_secret: srvSecret })
        });
        const d = await res.json().catch(() => ({}));
        if (res.ok && d.status === 'complete' && d.connection) {
          platformLinks.spotify = d.connection;
          saveJson('muxis_pwa_platform_links', platformLinks);
          renderStreamingPlatformUI();
          openPlatformHub('spotify');
          showToast('Spotify signed in cleanly!');
        } else {
          showToast(d.error || 'Spotify sign-in was cancelled or expired.');
        }
      } catch (_) {
        showToast('Network error finishing Spotify sign-in.');
      }
      return;
    }

    const plat = localStorage.getItem('muxis_oauth_return_platform');
    const code = localStorage.getItem('muxis_oauth_return_code');
    const oauthErr = localStorage.getItem('muxis_oauth_return_err');
    const verifier = localStorage.getItem('muxis_pkce_verifier');
    const clientId = localStorage.getItem('muxis_pkce_cid');
    const redirectUri = localStorage.getItem('muxis_pkce_redir');
    if (!plat || !authToken) return;
    localStorage.removeItem('muxis_oauth_return_platform');
    localStorage.removeItem('muxis_oauth_return_code');
    localStorage.removeItem('muxis_oauth_return_err');
    localStorage.removeItem('muxis_pkce_verifier');
    localStorage.removeItem('muxis_pkce_cid');
    localStorage.removeItem('muxis_pkce_redir');

    if (oauthErr) {
      showToast(`${PLATFORM_META[plat]?.name || plat} sign-in cancelled (${oauthErr}).`);
      return;
    }
    if (!code || !verifier || !clientId) return;

    showToast(`Completing ${PLATFORM_META[plat].name} sign-in...`);
    try {
      const res = await fetch(`${WORKER_URL}/api/stream/links/connect`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify({ platform: plat, mode: 'oauth_pkce', clientId, oauthCode: code, codeVerifier: verifier, redirectUri })
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok && d.connection) {
        platformLinks[plat] = d.connection;
        saveJson('muxis_pwa_platform_links', platformLinks);
        renderStreamingPlatformUI();
        openPlatformHub(plat);
        showToast(`${PLATFORM_META[plat].name} signed in cleanly!`);
      } else {
        showToast(d.error || `${PLATFORM_META[plat].name} sign-in failed.`);
      }
    } catch (_) {
      showToast('Network error finishing sign-in.');
    }
  }

  async function loadPlatformLinks() {
    if (!authToken) { renderStreamingPlatformUI(); return; }
    try {
      const [linksRes, cfgRes] = await Promise.all([
        fetch(`${WORKER_URL}/api/stream/links`, { headers: { Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' } }),
        fetch(`${WORKER_URL}/api/stream/links/oauth-config`, { headers: { Authorization: `Bearer ${authToken}` } }).catch(() => null)
      ]);
      if (linksRes.status === 401 || linksRes.status === 404) {
        signOutAll();
        return;
      }
      if (linksRes.ok) {
        const d = await linksRes.json();
        if (d.links) {
          platformLinks = d.links;
          saveJson('muxis_pwa_platform_links', platformLinks);
        }
      }
      if (cfgRes?.ok) {
        const c = await cfgRes.json();
        oauthConfig = { spotifyClientId: c.spotifyClientId || '', soundcloudClientId: c.soundcloudClientId || '' };
      }
    } catch (_) {}
    renderStreamingPlatformUI();
  }

  function renderStreamingPlatformUI() {
    renderTopPlatformPills();
    renderHeroPlatformChips();
    renderHomeSmartSpotlight();
    renderHomeSpotlightCarousel();
    renderHomePlatformSections();
    renderSettingsStreamingList();
    if (document.getElementById('tab-platform').classList.contains('active')) renderPlatformHub();
  }

  function renderTopPlatformPills() {
    const wrap = document.getElementById('top-platform-pills');
    if (!wrap) return;
    wrap.innerHTML = '';
    const isHubOpen = document.getElementById('tab-platform')?.classList.contains('active');
    ['youtube', 'spotify', 'soundcloud'].forEach((key) => {
      const meta = PLATFORM_META[key];
      const conn = platformLinks[key] || { isConnected: false };
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = `platform-pill ${meta.cls}${conn.isConnected ? ' linked' : ''}${isHubOpen && activePlatformKey === key ? ' active' : ''}`;
      btn.innerHTML = `<span class="platform-pill-dot"></span><span>${meta.shortLabel}</span>`;
      btn.title = conn.isConnected ? `${meta.name} (${conn.displayName || 'Connected'})` : `Connect ${meta.name}`;
      btn.addEventListener('click', () => openPlatformHub(key));
      wrap.appendChild(btn);
    });
  }

  function renderHeroPlatformChips() {
    const wrap = document.getElementById('hero-platform-chips');
    if (!wrap) return;
    const connected = ['youtube', 'spotify', 'soundcloud'].filter((k) => platformLinks[k]?.isConnected);
    const hasPersonal = history.length > 0 || favorites.length > 0;
    let html = `<span class="hero-chip">${hasPersonal ? 'MOST LISTENED' : 'FEATURED SPOTLIGHT'}</span>`;
    html += `<span class="hero-chip cyan">${connected.length ? `${connected.length} STREAM${connected.length === 1 ? '' : 'S'} LINKED` : 'AD-FREE AUDIO'}</span>`;
    connected.forEach((k) => {
      const m = PLATFORM_META[k];
      html += `<span class="hero-chip ${m.cls}">${m.liveLabel}</span>`;
    });
    wrap.innerHTML = html;
  }

  function renderHomePlatformSections() {
    const section = document.getElementById('home-connect-section');
    const heading = document.getElementById('home-connect-heading');
    const grid = document.getElementById('home-connect-grid');
    const hubsWrap = document.getElementById('home-linked-hubs');
    if (!section || !grid || !hubsWrap) return;

    const unlinked = ['youtube', 'spotify', 'soundcloud'].filter((k) => !platformLinks[k]?.isConnected);
    if (!unlinked.length) {
      section.style.display = 'none';
    } else {
      section.style.display = 'block';
      heading.textContent = unlinked.length < 3 ? 'Link Another Platform' : 'Connect Streaming Platforms';
      grid.innerHTML = '';
      unlinked.forEach((k) => {
        const m = PLATFORM_META[k];
        const card = document.createElement('div');
        card.className = `platform-card liquid-card ${m.cls}`;
        card.innerHTML = `<div class="platform-badge-circle ${m.cls}">${m.badge}</div><div class="platform-card-info"><strong>${m.name}</strong><span>${m.desc}</span></div><button type="button" class="prism-btn-sm">Connect</button>`;
        card.querySelector('button').addEventListener('click', (e) => { e.stopPropagation(); openPlatformConnectModal(k); });
        card.addEventListener('click', () => openPlatformConnectModal(k));
        grid.appendChild(card);
      });
    }

    hubsWrap.innerHTML = '';
    ['youtube', 'spotify', 'soundcloud'].forEach((k) => {
      const data = platformLinks[k];
      if (!data?.isConnected) return;
      const m = PLATFORM_META[k];
      const pls = data.playlists || [];
      const liked = data.likedTracks || [];
      const rec = data.recommendedTracks || [];
      const block = document.createElement('div');
      block.className = 'platform-home-block';
      block.innerHTML = `<div class="sec-head"><div><h2>${m.name} Stream Hub</h2><span class="sec-sub"></span></div><button type="button" class="link-action">Open Hub &rarr;</button></div>`;
      block.querySelector('.sec-sub').textContent = `${data.displayName || 'Connected'} • ${pls.length} Playlists • ${liked.length} Liked`;
      block.querySelector('.link-action').addEventListener('click', () => openPlatformHub(k));

      if (pls.length) {
        const sh = document.createElement('div'); sh.className = 'hub-subhead';
        sh.innerHTML = `<h3>Playlists &amp; Featured Albums</h3><span>${pls.length}</span>`;
        const plCar = document.createElement('div'); plCar.className = 'cards-carousel';
        block.append(sh, plCar);
        renderPlaylistCardCarousel(plCar, pls.slice(0, 12), k, m.badge);
      }

      if (rec.length) {
        const cid = `home-hub-carousel-${k}-rec`;
        const sh = document.createElement('div'); sh.className = 'hub-subhead';
        sh.innerHTML = `<h3>Featured Songs &amp; Picks</h3><span>${rec.length}</span>`;
        const car = document.createElement('div'); car.id = cid; car.className = 'cards-carousel';
        block.append(sh, car);
        hubsWrap.appendChild(block);
        renderCarousel(cid, rec.slice(0, 12));
      } else {
        hubsWrap.appendChild(block);
      }

      if (liked.length) {
        const cid = `home-hub-carousel-${k}-liked`;
        const sh = document.createElement('div'); sh.className = 'hub-subhead';
        sh.innerHTML = `<h3>Liked Songs</h3><button type="button" class="link-action">See All &rarr;</button>`;
        sh.querySelector('button').addEventListener('click', () => {
          activePlatformKey = k; activePlatformSubTab = 'liked'; platformSearchResults = null;
          switchTab('platform'); renderPlatformHub();
        });
        const car = document.createElement('div'); car.id = cid; car.className = 'cards-carousel';
        block.append(sh, car);
        renderCarousel(cid, liked.slice(0, 12));
      }

      if (!pls.length && !rec.length && !liked.length) {
        const syncRow = document.createElement('div');
        syncRow.className = 'settings-card liquid-card';
        syncRow.style.cssText = 'display:flex;align-items:center;justify-content:space-between;gap:10px;padding:12px 14px;';
        syncRow.innerHTML = `<span class="sec-sub">No ${m.name} library items synced yet.</span><button type="button" class="prism-btn-sm">&#8635; Sync Now</button>`;
        syncRow.querySelector('button').addEventListener('click', () => syncPlatformHub(k));
        block.appendChild(syncRow);
      }
    });
  }

  function renderSettingsStreamingList() {
    const wrap = document.getElementById('settings-streaming-list');
    if (!wrap) return;
    wrap.innerHTML = '';
    ['youtube', 'spotify', 'soundcloud'].forEach((k) => {
      const m = PLATFORM_META[k];
      const conn = platformLinks[k] || { isConnected: false };
      const row = document.createElement('div');
      row.className = `platform-card liquid-card ${m.cls}${conn.isConnected ? ' settings-row-card' : ''}`;
      row.innerHTML = `<div class="platform-badge-circle ${m.cls}">${m.badge}</div><div class="platform-card-info"><strong>${m.name}</strong><span></span></div><div class="platform-hub-actions"></div>`;
      row.querySelector('.platform-card-info span').textContent = conn.isConnected
        ? `${conn.displayName || 'Connected'} · ${(conn.playlists || []).length} sets · ${conn.planBadge || 'Synced'}`
        : 'Not connected yet';
      const acts = row.querySelector('.platform-hub-actions');
      if (conn.isConnected) {
        const openB = document.createElement('button'); openB.type = 'button'; openB.className = 'ghost-btn-sm'; openB.textContent = 'Hub';
        openB.addEventListener('click', () => openPlatformHub(k));
        const syncB = document.createElement('button'); syncB.type = 'button'; syncB.className = 'prism-btn-sm'; syncB.textContent = 'Sync';
        syncB.addEventListener('click', () => syncPlatformHub(k));
        const dcB = document.createElement('button'); dcB.type = 'button'; dcB.className = 'ghost-btn-sm'; dcB.textContent = 'Unlink';
        dcB.addEventListener('click', () => disconnectPlatformHub(k));
        acts.append(openB, syncB, dcB);
      } else {
        const connB = document.createElement('button'); connB.type = 'button'; connB.className = 'prism-btn-sm'; connB.textContent = 'Connect';
        connB.addEventListener('click', () => openPlatformConnectModal(k));
        acts.appendChild(connB);
      }
      wrap.appendChild(row);
    });
  }

  function openPlatformHub(key) {
    activePlatformKey = key;
    openHubPlaylistId = null;
    platformSearchResults = null;
    switchTab('platform');
    renderPlatformHub();
  }

  function renderPlatformHub() {
    const hero = document.getElementById('platform-hub-hero');
    const body = document.getElementById('platform-hub-body');
    if (!hero || !body) return;
    const m = PLATFORM_META[activePlatformKey];
    const data = platformLinks[activePlatformKey] || { isConnected: false };

    hero.className = `platform-hub-hero liquid-card ${m.cls}`;
    if (!data.isConnected) {
      hero.innerHTML = `<div class="platform-hub-top"><button id="hub-back-home" type="button" class="pb-icon-btn">&larr;</button><div class="platform-badge-circle ${m.cls}">${m.badge}</div><div class="platform-card-info"><strong>${m.name} Stream Hub</strong><span>Link your ${m.name} account or public playlists inside MUXIS.</span></div></div>`;
      hero.querySelector('#hub-back-home').addEventListener('click', () => switchTab('home'));
      body.innerHTML = `<div class="settings-card liquid-card" style="text-align:center;padding:28px 18px;"><div class="platform-badge-circle ${m.cls}" style="width:58px;height:58px;font-size:20px;margin:0 auto 14px;">${m.badge}</div><h2 style="font-size:20px;font-weight:900;margin-bottom:8px;">Connect ${m.name}</h2><p class="sec-sub" style="margin-bottom:18px;line-height:1.5;">${m.desc}. Playlists, liked tracks &amp; hub picks sync automatically to MUXIS Cloud.</p><button id="hub-connect-cta" type="button" class="prism-cta-btn" style="max-width:280px;">Connect ${m.name}</button></div>`;
      body.querySelector('#hub-connect-cta').addEventListener('click', () => openPlatformConnectModal(activePlatformKey));
      return;
    }

    const rawAvatar = data.avatarUrl && !String(data.avatarUrl).includes('default_avatar') ? String(data.avatarUrl) : '';
    const validAvatar = /^https?:\/\//i.test(rawAvatar) ? rawAvatar : '';
    hero.innerHTML = `<div class="platform-hub-top"><button id="hub-back-home" type="button" class="pb-icon-btn">&larr;</button><div class="platform-hub-avatar"></div><div class="platform-card-info"><div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap;"><strong></strong><span class="fmt-pill"></span></div><span class="hub-subline"></span></div></div><div class="platform-hub-actions"><button id="hub-sync-btn" type="button" class="prism-btn-sm">&#8635; Sync Now</button><button id="hub-relink-btn" type="button" class="ghost-btn-sm">Update Link</button><button id="hub-dc-btn" type="button" class="ghost-btn-sm" style="color:#fca5a5;">Disconnect</button></div>`;
    const avatarWrap = hero.querySelector('.platform-hub-avatar');
    const setFallbackAvatar = () => {
      avatarWrap.innerHTML = '';
      const fallbackDiv = document.createElement('div');
      fallbackDiv.className = `platform-badge-circle ${m.cls}`;
      fallbackDiv.style.cssText = 'width:100%;height:100%;border-radius:0;';
      fallbackDiv.textContent = m.badge;
      avatarWrap.appendChild(fallbackDiv);
    };
    if (validAvatar) {
      const avImg = document.createElement('img');
      avImg.src = validAvatar;
      avImg.alt = '';
      avImg.width = 54; avImg.height = 54;
      avImg.referrerPolicy = 'no-referrer';
      avImg.addEventListener('error', setFallbackAvatar);
      avatarWrap.appendChild(avImg);
    } else {
      setFallbackAvatar();
    }
    hero.querySelector('.platform-card-info strong').textContent = data.displayName || m.name;
    hero.querySelector('.platform-card-info .fmt-pill').textContent = data.planBadge || 'CONNECTED';
    hero.querySelector('.platform-card-info .hub-subline').textContent = `${m.name} \u2022 ${(data.playlists || []).length} Playlists \u2022 ${(data.likedTracks || []).length} Liked`;
    hero.querySelector('#hub-back-home').addEventListener('click', () => switchTab('home'));
    hero.querySelector('#hub-sync-btn').addEventListener('click', () => syncPlatformHub(activePlatformKey));
    hero.querySelector('#hub-relink-btn').addEventListener('click', () => openPlatformConnectModal(activePlatformKey));
    hero.querySelector('#hub-dc-btn').addEventListener('click', () => disconnectPlatformHub(activePlatformKey));

    body.innerHTML = `<div class="search-box"><input id="hub-search-input" type="search" class="search-input" placeholder="Search ${m.name}..."><button id="hub-search-btn" type="button" class="prism-btn-sm">Find</button></div><div class="segmented-tabs platform-subtabs"><button type="button" class="seg-btn${activePlatformSubTab === 'picks' ? ' active' : ''}" data-hub-tab="picks">Featured &amp; Picks</button><button type="button" class="seg-btn${activePlatformSubTab === 'playlists' ? ' active' : ''}" data-hub-tab="playlists">Playlists</button><button type="button" class="seg-btn${activePlatformSubTab === 'liked' ? ' active' : ''}" data-hub-tab="liked">Liked Songs</button></div><div id="hub-tab-content" class="track-stack"></div>`;

    const inp = body.querySelector('#hub-search-input');
    body.querySelector('#hub-search-btn').addEventListener('click', () => runPlatformSearch(activePlatformKey, inp.value));
    inp.addEventListener('keydown', (e) => { if (e.key === 'Enter') runPlatformSearch(activePlatformKey, inp.value); });
    body.querySelectorAll('[data-hub-tab]').forEach((b) => {
      b.addEventListener('click', () => {
        activePlatformSubTab = b.dataset.hubTab;
        openHubPlaylistId = null;
        platformSearchResults = null;
        renderPlatformHub();
      });
    });

    const content = body.querySelector('#hub-tab-content');

    if (Array.isArray(platformSearchResults)) {
      const clr = document.createElement('button'); clr.type = 'button'; clr.className = 'ghost-btn-sm'; clr.style.alignSelf = 'flex-start'; clr.textContent = 'Clear Search';
      clr.addEventListener('click', () => { platformSearchResults = null; renderPlatformHub(); });
      content.appendChild(clr);
      const resBox = document.createElement('div'); resBox.className = 'track-stack';
      renderTrackRows(resBox, platformSearchResults);
      content.appendChild(resBox);
      return;
    }

    if (activePlatformSubTab === 'playlists') {
      const pls = data.playlists || [];
      if (openHubPlaylistId) {
        const pl = pls.find((p) => p.id === openHubPlaylistId);
        if (pl) {
          const bar = document.createElement('div'); bar.style.cssText = 'display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:8px;flex-wrap:wrap;';
          bar.innerHTML = `<button type="button" class="ghost-btn-sm">&larr; Back</button><strong class="hub-playlist-title" style="flex:1;min-width:120px;font-size:15px;font-family:var(--font-music-name);overflow:hidden;text-overflow:ellipsis;white-space:nowrap;"></strong><div style="display:flex;gap:6px;flex-wrap:wrap;"><button type="button" class="ghost-btn-sm">+ Queue</button><button type="button" class="ghost-btn-sm">&#11015; Download</button><button type="button" class="prism-btn-sm">&#9654; Play All</button></div>`;
          bar.querySelector('strong').textContent = pl.title;
          const btns = bar.querySelectorAll('button');
          btns[0].addEventListener('click', () => { openHubPlaylistId = null; isHydratingHubPlaylist = false; renderPlatformHub(); });
          btns[1].addEventListener('click', () => enqueuePlaylist(pl, false));
          btns[2].addEventListener('click', () => { if (pl.tracks?.length) downloadPlaylistToDevice(pl.tracks, pl.title); });
          btns[3].addEventListener('click', () => { if (pl.tracks?.length) playTrack(pl.tracks[0], pl.tracks); });
          content.appendChild(bar);
          const listWrap = document.createElement('div'); listWrap.className = 'track-stack';
          if (isHydratingHubPlaylist && !(pl.tracks && pl.tracks.length)) {
            listWrap.innerHTML = `<div style="padding:24px;text-align:center;color:var(--text-muted);font-size:13px;">Loading tracks from ${m.name}...</div>`;
          } else {
            renderTrackRows(listWrap, pl.tracks || []);
          }
          content.appendChild(listWrap);
          return;
        }
      }

      if (activePlatformKey === 'youtube' && !['Google YouTube Linked', 'YT Music Synced', 'YOUTUBE SYNCED', 'YT Account Cookie'].includes(data.planBadge)) {
        const ytNote = document.createElement('div');
        ytNote.className = 'settings-card liquid-card';
        ytNote.style.cssText = 'padding:12px 14px;margin-bottom:10px;border:1px solid rgba(255,45,85,0.28);display:flex;flex-direction:column;gap:8px;';
        ytNote.innerHTML = `<div style="font-size:12.5px;line-height:1.45;color:var(--text-secondary);">Showing public YouTube Music mixes (<strong style="color:var(--text-primary);">${data.planBadge || 'YT Music Live'}</strong>). To pull your personal account playlists, authorize Google YouTube API below, sync from MUXIS Desktop/Android under the same Cloud email, or import a Cookie / Playlist URL.</div><div style="display:flex;gap:8px;flex-wrap:wrap;"><button id="hub-yt-api-btn" type="button" class="prism-btn-sm">Authorize Google YouTube API</button><button id="hub-yt-cookie-btn" type="button" class="ghost-btn-sm">Paste Cookie</button><button id="hub-yt-url-btn" type="button" class="ghost-btn-sm">Playlist URL</button></div>`;
        ytNote.querySelector('#hub-yt-api-btn')?.addEventListener('click', () => {
          openPlatformConnectModal('youtube', 'oauth_google');
          startGoogleYouTubeOAuth(true);
        });
        ytNote.querySelector('#hub-yt-cookie-btn')?.addEventListener('click', () => openPlatformConnectModal('youtube', 'cookie'));
        ytNote.querySelector('#hub-yt-url-btn')?.addEventListener('click', () => {
          const inpEl = document.getElementById('hub-import-pl-input');
          inpEl?.focus();
        });
        content.appendChild(ytNote);
      }

      const importRow = document.createElement('div');
      importRow.className = 'search-box';
      importRow.style.marginBottom = '10px';
      importRow.innerHTML = `<input id="hub-import-pl-input" type="url" class="search-input" placeholder="+ Import ${m.name} playlist URL..."><button id="hub-import-pl-btn" type="button" class="ghost-btn-sm">Import</button>`;
      importRow.querySelector('#hub-import-pl-btn').addEventListener('click', () => importHubPlaylistUrl(activePlatformKey, importRow.querySelector('#hub-import-pl-input').value));
      content.appendChild(importRow);

      if (!pls.length) {
        const emp = document.createElement('div');
        emp.style.cssText = 'padding:18px;text-align:center;color:var(--text-muted);font-size:13px;border:1px dashed var(--border);border-radius:14px;';
        emp.textContent = `No playlists synced yet. Paste a public ${m.name} playlist link above.`;
        content.appendChild(emp);
        return;
      }
      pls.forEach((pl) => {
        const row = document.createElement('div'); row.className = 'track-row liquid-card';
        const rawArtUrl = String(pl.artworkUrl || pl.tracks?.[0]?.artworkUrl || pl.tracks?.[0]?.artwork || '');
        const artUrl = /^https?:\/\//i.test(rawArtUrl) ? rawArtUrl : '';
        row.innerHTML = `<div class="track-art"></div><div class="track-info"><strong></strong><span></span></div><span class="fmt-pill">${pl.trackCount || (pl.tracks || []).length} TRACKS</span><button type="button" class="pb-icon-btn" title="Queue Playlist">+</button>`;
        const artContainer = row.querySelector('.track-art');
        if (artUrl) {
          const pImg = document.createElement('img'); pImg.src = artUrl; pImg.alt = ''; pImg.width = 42; pImg.height = 42; pImg.referrerPolicy = 'no-referrer';
          pImg.addEventListener('error', () => { artContainer.textContent = m.badge; });
          artContainer.appendChild(pImg);
        } else {
          artContainer.textContent = m.badge;
        }
        row.querySelector('strong').textContent = pl.title;
        row.querySelector('span').textContent = pl.description || m.name;
        row.querySelector('button').addEventListener('click', (e) => { e.stopPropagation(); enqueuePlaylist(pl, false); });
        row.addEventListener('click', () => openAndHydrateHubPlaylist(pl));
        content.appendChild(row);
      });
      return;
    }

    const pls = data.playlists || [];
    if (activePlatformSubTab === 'picks' && pls.length) {
      const sh = document.createElement('div'); sh.className = 'hub-subhead';
      sh.innerHTML = `<h3>Playlists &amp; Featured Albums</h3><button type="button" class="link-action">All ${pls.length} &rarr;</button>`;
      sh.querySelector('button').addEventListener('click', () => {
        activePlatformSubTab = 'playlists'; openHubPlaylistId = null; renderPlatformHub();
      });
      const car = document.createElement('div'); car.className = 'cards-carousel';
      content.append(sh, car);
      renderPlaylistCardCarousel(car, pls.slice(0, 12), activePlatformKey, m.badge);
    }

    const trackList = activePlatformSubTab === 'liked' ? (data.likedTracks || []) : ((data.recommendedTracks?.length ? data.recommendedTracks : data.likedTracks) || []);
    if (trackList.length) {
      const topActionRow = document.createElement('div');
      topActionRow.style.cssText = 'display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin:10px 0 4px;';
      topActionRow.innerHTML = `<span class="sec-sub">${activePlatformSubTab === 'picks' ? 'Featured Songs &middot; ' : ''}${trackList.length} playable tracks</span><div style="display:flex;gap:6px;"><button type="button" class="ghost-btn-sm">&#11015; Download All</button><button type="button" class="prism-btn-sm">&#9654; Play All</button></div>`;
      const topBtns = topActionRow.querySelectorAll('button');
      topBtns[0].addEventListener('click', () => downloadPlaylistToDevice(trackList, m.name));
      topBtns[1].addEventListener('click', () => playTrack(trackList[0], trackList));
      content.appendChild(topActionRow);
      const stackEl = document.createElement('div'); stackEl.className = 'track-stack';
      renderTrackRows(stackEl, trackList);
      content.appendChild(stackEl);
    } else if (activePlatformSubTab === 'liked' || !pls.length) {
      const emp = document.createElement('div');
      emp.className = 'settings-card liquid-card';
      emp.style.cssText = 'text-align:center;padding:22px 16px;';
      emp.innerHTML = `<strong style="display:block;font-size:14px;margin-bottom:6px;">${activePlatformSubTab === 'liked' ? 'No Liked Tracks Synced Yet' : 'No Featured Picks Cached Yet'}</strong><p class="sec-sub" style="margin-bottom:14px;">Tap Sync Now to pull fresh tracks from ${m.name}, or search above to stream anything live.</p><button type="button" class="prism-btn-sm">&#8635; Sync ${m.name} Picks</button>`;
      emp.querySelector('button').addEventListener('click', () => syncPlatformHub(activePlatformKey));
      content.appendChild(emp);
    }
  }

  async function importHubPlaylistUrl(key, rawUrl) {
    const u = (rawUrl || '').trim();
    if (!u) { showToast(`Paste a ${PLATFORM_META[key].name} playlist URL first.`); return; }
    showToast(`Importing ${PLATFORM_META[key].name} playlist...`);
    try {
      const res = await fetch(`${WORKER_URL}/api/stream/links/add-playlist`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify({ platform: key, url: u })
      });
      const d = await res.json();
      if (res.ok && d.connection) {
        platformLinks[key] = d.connection;
        saveJson('muxis_pwa_platform_links', platformLinks);
        renderStreamingPlatformUI();
        showToast(d.addedCount ? 'Playlist added to Hub!' : 'Playlist already synced.');
      } else {
        showToast(d.error || 'Could not import playlist URL.');
      }
    } catch (_) { showToast('Network error importing playlist.'); }
  }

  async function openAndHydrateHubPlaylist(pl) {
    openHubPlaylistId = pl.id;
    if (pl.tracks && pl.tracks.length) {
      isHydratingHubPlaylist = false;
      renderPlatformHub();
      return;
    }
    isHydratingHubPlaylist = true;
    renderPlatformHub();
    try {
      const res = await fetch(
        `${WORKER_URL}/api/stream/links/playlist-tracks?platform=${encodeURIComponent(activePlatformKey)}&playlistId=${encodeURIComponent(pl.id)}&playlistTitle=${encodeURIComponent(pl.title || '')}`,
        { headers: { Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' } }
      );
      if (res.ok) {
        const d = await res.json();
        pl.tracks = d.tracks || [];
        if (pl.tracks.length) {
          pl.trackCount = Math.max(pl.trackCount || 0, pl.tracks.length);
          saveJson('muxis_pwa_platform_links', platformLinks);
        } else {
          showToast('This playlist returned 0 public tracks.');
        }
      }
    } catch (_) {
      showToast('Failed to fetch playlist tracks.');
    } finally {
      isHydratingHubPlaylist = false;
      renderPlatformHub();
    }
  }

  async function runPlatformSearch(key, rawQ) {
    const q = (rawQ || '').trim();
    if (!q) { platformSearchResults = null; renderPlatformHub(); return; }
    showToast(`Searching ${PLATFORM_META[key].name}...`);
    try {
      const useAuthSearch = key === 'spotify' && authToken;
      const ep = key === 'soundcloud'
        ? `${WORKER_URL}/api/stream/soundcloud/search?q=${encodeURIComponent(q)}`
        : useAuthSearch
          ? `${WORKER_URL}/api/stream/links/search?platform=spotify&q=${encodeURIComponent(q)}`
          : key === 'spotify'
            ? `${WORKER_URL}/api/stream/spotify/bridge?q=${encodeURIComponent(q)}`
            : `${WORKER_URL}/api/stream/yt/search?q=${encodeURIComponent(q)}`;
      const hdrs = useAuthSearch ? { Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' } : {};
      const res = await fetch(ep, { headers: hdrs });
      if (res.ok) {
        const d = await res.json();
        platformSearchResults = d.tracks || [];
        renderPlatformHub();
      }
    } catch (_) { showToast('Platform search failed.'); }
  }

  function openPlatformConnectModal(key, initialMode = '') {
    activeConnectPlatform = key;
    activeConnectMode = initialMode || (key === 'youtube' ? 'oauth_google' : (key === 'spotify' ? (oauthConfig.spotifyClientId ? 'credentials' : 'bridge') : 'profile_url'));
    const sheet = document.getElementById('platform-connect-backdrop');
    const m = PLATFORM_META[key];
    const icon = document.getElementById('pc-badge-icon');
    icon.className = `platform-badge-circle ${m.cls}`;
    icon.textContent = m.badge;
    document.getElementById('pc-modal-title').textContent = `Sign In / Link ${m.name}`;
    document.getElementById('pc-modal-subtitle').textContent = m.desc;
    document.getElementById('pc-error-box').style.display = 'none';
    renderPlatformConnectModeForm();
    sheet.classList.add('open');
  }

  function renderPlatformConnectModeForm() {
    const key = activeConnectPlatform;
    const tabsWrap = document.getElementById('pc-mode-tabs');
    const helper = document.getElementById('pc-helper-text');
    const fields = document.getElementById('pc-form-fields');
    const submitBtn = document.getElementById('pc-submit-btn');
    const oauthBtn = document.getElementById('pc-oauth-btn');
    const errEl = document.getElementById('pc-error-box');
    errEl.style.display = 'none';

    const modes = key === 'soundcloud'
      ? [{ id: 'profile_url', label: 'Profile / Handle' }, { id: 'oauth_token', label: 'Sign In / Token' }]
      : key === 'youtube'
        ? [{ id: 'oauth_google', label: 'Google Sign-In' }, { id: 'profile_url', label: 'Playlist / Channel' }, { id: 'cookie', label: 'Cookie' }]
        : [{ id: 'credentials', label: 'Spotify Sign-In' }, { id: 'bridge', label: 'Instant Bridge' }, { id: 'profile_url', label: 'Playlist Link' }];

    if (!modes.some((x) => x.id === activeConnectMode)) activeConnectMode = modes[0].id;
    tabsWrap.style.gridTemplateColumns = `repeat(${modes.length}, 1fr)`;
    tabsWrap.innerHTML = '';
    modes.forEach((mode) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = `seg-btn${activeConnectMode === mode.id ? ' active' : ''}`;
      b.textContent = mode.label;
      b.addEventListener('click', () => { activeConnectMode = mode.id; renderPlatformConnectModeForm(); });
      tabsWrap.appendChild(b);
    });

    oauthBtn.style.display = 'none';
    oauthBtn.className = 'prism-cta-btn';
    submitBtn.style.display = 'block';
    submitBtn.className = 'prism-cta-btn';
    submitBtn.textContent = 'Connect & Sync Hub';

    if (key === 'youtube' && activeConnectMode === 'oauth_google') {
      helper.textContent = 'Connect YT Music Hub or authorize your Google YouTube playlists (also auto-syncs any library linked on MUXIS Desktop / Android).';
      fields.innerHTML = `<button id="pc-yt-instant-btn" type="button" class="prism-cta-btn" style="margin-bottom:8px;">Connect YouTube Music (Instant Hub)</button><button id="pc-yt-api-scope-btn" type="button" class="ghost-btn-sm" style="width:100%;justify-content:center;margin-bottom:8px;">Authorize YouTube Account Playlists (API)</button><p class="sec-sub" style="font-size:11.5px;margin-bottom:6px;text-align:center;">Or sign in with Google below (preserves Desktop/Android synced playlists):</p>`;
      fields.querySelector('#pc-yt-instant-btn')?.addEventListener('click', () => connectInstantYoutubeHub(errEl, fields.querySelector('#pc-yt-instant-btn')));
      fields.querySelector('#pc-yt-api-scope-btn')?.addEventListener('click', () => startGoogleYouTubeOAuth(true));
      submitBtn.style.display = 'none';
      oauthBtn.className = 'ghost-btn-sm';
      oauthBtn.style.justifyContent = 'center';
      oauthBtn.textContent = 'Continue with Google (YouTube Music)';
      oauthBtn.style.display = 'inline-flex';
    } else if (key === 'youtube' && activeConnectMode === 'profile_url') {
      helper.textContent = 'Paste any YouTube Music playlist link (list=...), channel URL, or @artist handle to sync playlists & picks.';
      fields.innerHTML = `<input id="pc-url-input" class="auth-input" type="text" placeholder="https://music.youtube.com/playlist?list=... or @artist">`;
    } else if (key === 'youtube') {
      helper.textContent = 'Advanced: paste your music.youtube.com browser Cookie header (must include SAPISID or __Secure-3PAPISID).';
      fields.innerHTML = `<textarea id="pc-cookie-input" class="auth-input" rows="3" placeholder="Cookie: SAPISID=...; __Secure-3PAPISID=...;" style="resize:vertical;"></textarea>`;
    } else if (key === 'soundcloud' && activeConnectMode === 'profile_url') {
      helper.textContent = 'Enter your SoundCloud @username, profile URL, or playlist/set URL to sync your tracks, likes & charts.';
      fields.innerHTML = `<input id="pc-url-input" class="auth-input" type="text" placeholder="https://soundcloud.com/monstercat or username"><div style="text-align:right;margin-bottom:6px;"><a href="https://soundcloud.com/signin" target="_blank" rel="noopener" class="link-action" style="font-size:11.5px;">Open SoundCloud Sign-In &#8599;</a></div>`;
    } else if (key === 'soundcloud') {
      helper.textContent = 'Connect private SoundCloud likes/sets via OAuth Sign-In (requires Client ID) or paste your oauth_token.';
      fields.innerHTML = `<input id="pc-cid-input" class="auth-input" type="text" placeholder="SoundCloud Client ID (optional PKCE)" value="${oauthConfig.soundcloudClientId || ''}"><input id="pc-token-input" class="auth-input" type="password" placeholder="Or paste SoundCloud oauth_token">`;
      if (oauthConfig.soundcloudClientId) {
        oauthBtn.textContent = 'Authorize with SoundCloud OAuth';
        oauthBtn.style.display = 'inline-flex';
      }
    } else if (key === 'spotify' && activeConnectMode === 'bridge') {
      helper.textContent = 'Connect instantly with curated Spotify playlists & full audio bridge streaming (zero API keys required). Or sign into Spotify inside the MUXIS Windows app under the same Cloud email to auto-sync your personal library here.';
      fields.innerHTML = `<input id="pc-url-input" class="auth-input" type="url" placeholder="Optional: add a public open.spotify.com/playlist/... link">`;
      submitBtn.textContent = 'Activate Spotify Bridge (Instant)';
    } else if (key === 'spotify' && activeConnectMode === 'profile_url') {
      helper.textContent = 'Paste any public Spotify Profile (open.spotify.com/user/...), Playlist, Album, Artist, or Track link copied from Spotify.';
      fields.innerHTML = `<input id="pc-url-input" class="auth-input" type="url" placeholder="https://open.spotify.com/playlist/... or /user/..."><div style="text-align:right;margin-bottom:6px;"><a href="https://open.spotify.com/" target="_blank" rel="noopener" class="link-action" style="font-size:11.5px;">Open Spotify to Copy Link &#8599;</a></div>`;
    } else {
      const redirUri = `${WORKER_URL}/api/auth/spotify/callback`;
      const hasDefaultCid = Boolean(oauthConfig.spotifyClientId);
      if (hasDefaultCid) {
        helper.textContent = 'Continue with Spotify to open Spotify sign-in (supports Google or Spotify email login) and sync your playlists & Liked Songs.';
        fields.innerHTML = `<details style="margin-bottom:8px;"><summary class="link-action" style="font-size:12px;cursor:pointer;margin-bottom:6px;">Advanced: Custom Client ID / Access Token</summary><input id="pc-cid-input" class="auth-input" type="text" placeholder="Spotify Client ID" value="${oauthConfig.spotifyClientId || ''}"><input id="pc-csec-input" class="auth-input" type="password" placeholder="Spotify Client Secret (optional)"><input id="pc-token-input" class="auth-input" type="password" placeholder="Or paste Spotify Access Token (optional)"></details>`;
        oauthBtn.textContent = 'Continue with Spotify';
        oauthBtn.style.display = 'inline-flex';
        submitBtn.className = 'ghost-btn-sm';
        submitBtn.style.justifyContent = 'center';
        submitBtn.textContent = 'Connect Using Secret / Token';
      } else {
        helper.textContent = 'Connect with 1 tap using the built-in Spotify Hub (curated mixes & full streaming, zero API setup required), or paste a Spotify Access Token below.';
        fields.innerHTML = `<button id="pc-sp-instant-btn" type="button" class="prism-cta-btn" style="margin-bottom:10px;">Continue with Spotify (Instant Hub)</button><details style="margin-bottom:8px;"><summary class="link-action" style="font-size:11.5px;cursor:pointer;margin-bottom:6px;">Optional: Spotify OAuth Client ID / Access Token</summary><input id="pc-cid-input" class="auth-input" type="text" placeholder="Optional Spotify Client ID" value=""><input id="pc-csec-input" class="auth-input" type="password" placeholder="Optional Client Secret"><input id="pc-token-input" class="auth-input" type="password" placeholder="Or paste Spotify Access Token"><div style="display:flex;align-items:center;justify-content:space-between;gap:8px;margin-top:6px;flex-wrap:wrap;"><button id="pc-copy-redir-btn" type="button" class="link-action" style="font-size:11px;">Copy Callback URI</button><button id="pc-custom-oauth-btn" type="button" class="link-action" style="font-size:11px;">Launch OAuth &rarr;</button></div></details>`;
        fields.querySelector('#pc-sp-instant-btn')?.addEventListener('click', () => {
          activeConnectMode = 'bridge';
          renderPlatformConnectModeForm();
          submitPlatformConnect();
        });
        fields.querySelector('#pc-copy-redir-btn')?.addEventListener('click', () => {
          navigator.clipboard?.writeText(redirUri).catch(() => {});
          showToast(`Copied Callback URI: ${redirUri}`);
        });
        fields.querySelector('#pc-custom-oauth-btn')?.addEventListener('click', startSpotifyPkceFlow);
        oauthBtn.style.display = 'none';
        submitBtn.className = 'ghost-btn-sm';
        submitBtn.style.justifyContent = 'center';
        submitBtn.textContent = 'Connect Using Token / Keys';
      }
    }
  }

  async function submitPlatformConnect() {
    const key = activeConnectPlatform;
    if (!key) return;
    const errEl = document.getElementById('pc-error-box');
    const btn = document.getElementById('pc-submit-btn');
    errEl.style.display = 'none';

    const payload = { platform: key, mode: activeConnectMode };
    const urlInp = document.getElementById('pc-url-input');
    const tokInp = document.getElementById('pc-token-input');
    const ckInp = document.getElementById('pc-cookie-input');
    const cidInp = document.getElementById('pc-cid-input');
    const csecInp = document.getElementById('pc-csec-input');
    if (urlInp) payload.profileUrl = urlInp.value.trim();
    if (tokInp) payload.accessToken = tokInp.value.trim();
    if (ckInp) payload.cookie = ckInp.value.trim();
    if (cidInp) payload.clientId = cidInp.value.trim();
    if (csecInp) payload.clientSecret = csecInp.value.trim();

    btn.disabled = true; btn.textContent = 'Connecting & Syncing...';
    try {
      const res = await fetch(`${WORKER_URL}/api/stream/links/connect`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify(payload)
      });
      const data = await res.json();
      if (res.status === 401 || (res.status === 404 && /user account/i.test(data.error || ''))) {
        document.getElementById('platform-connect-backdrop')?.classList.remove('open');
        signOutAll();
        showToast('MUXIS Cloud session expired; please sign in again.');
        return;
      }
      if (!res.ok || !data.connection) {
        errEl.textContent = data.error || `Could not connect ${PLATFORM_META[key].name}.`;
        errEl.style.display = 'block';
        return;
      }
      platformLinks[key] = data.connection;
      saveJson('muxis_pwa_platform_links', platformLinks);
      document.getElementById('platform-connect-backdrop').classList.remove('open');
      renderStreamingPlatformUI();
      openPlatformHub(key);
      showToast(`Connected ${PLATFORM_META[key].name}!`);
    } catch (_) {
      errEl.textContent = 'Network timeout contacting MUXIS Cloud Worker.';
      errEl.style.display = 'block';
    } finally {
      btn.disabled = false; btn.textContent = 'Connect & Sync Hub';
    }
  }

  async function handlePlatformOAuthAction() {
    if (activeConnectPlatform === 'youtube') { await startGoogleYouTubeOAuth(); return; }
    if (activeConnectPlatform === 'soundcloud') { await startSoundCloudPkceFlow(); return; }
    await startSpotifyPkceFlow();
  }

  async function connectInstantYoutubeHub(errEl = null, btn = null) {
    if (!authToken) {
      showToast('Please sign in to MUXIS Cloud first.');
      return false;
    }
    if (btn) { btn.disabled = true; btn.textContent = 'Connecting YouTube Music...'; }
    try {
      const res = await fetch(`${WORKER_URL}/api/stream/links/connect`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify({
          platform: 'youtube',
          mode: 'google_hub',
          profileUrl: authUser?.display_name || authUser?.email || 'YouTube Music Listener',
          sapisid: authUser?.avatar_url || ''
        })
      });
      const data = await res.json().catch(() => ({}));
      if (res.status === 401 || (res.status === 404 && /user account/i.test(data.error || ''))) {
        document.getElementById('platform-connect-backdrop')?.classList.remove('open');
        signOutAll();
        showToast('MUXIS Cloud session expired; please sign in again.');
        return false;
      }
      if (!res.ok || !data.connection) {
        const msg = data.error || 'Could not connect YouTube Music right now.';
        if (errEl) { errEl.textContent = msg; errEl.style.display = 'block'; } else { showToast(msg); }
        return false;
      }
      platformLinks.youtube = data.connection;
      saveJson('muxis_pwa_platform_links', platformLinks);
      document.getElementById('platform-connect-backdrop')?.classList.remove('open');
      renderStreamingPlatformUI();
      openPlatformHub('youtube');
      showToast('YouTube Music connected!');
      return true;
    } catch (_) {
      const msg = 'Network timeout contacting MUXIS Cloud Worker.';
      if (errEl) { errEl.textContent = msg; errEl.style.display = 'block'; } else { showToast(msg); }
      return false;
    } finally {
      if (btn) { btn.disabled = false; btn.textContent = 'Connect YouTube Music (Instant Hub)'; }
    }
  }

  async function finishGoogleYouTubeConnect(pData, errEl = null) {
    const ytToken = pData?.youtube_access_token || '';
    const profileName = pData?.user?.display_name || authUser?.display_name || authUser?.email || 'YouTube Music Listener';
    const avatarUrl = pData?.user?.avatar_url || authUser?.avatar_url || '';
    const cRes = await fetch(`${WORKER_URL}/api/stream/links/connect`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
      body: JSON.stringify({
        platform: 'youtube',
        mode: ytToken ? 'oauth_token' : 'google_hub',
        accessToken: ytToken || undefined,
        profileUrl: profileName,
        sapisid: avatarUrl
      })
    });
    const cData = await cRes.json().catch(() => ({}));
    if (cRes.status === 401 || (cRes.status === 404 && /user account/i.test(cData.error || ''))) {
      document.getElementById('platform-connect-backdrop')?.classList.remove('open');
      signOutAll();
      showToast('MUXIS Cloud session expired; please sign in again.');
      return false;
    }
    if (!cRes.ok || !cData.connection) {
      const msg = cData.error || 'Could not sync YouTube library after sign-in.';
      if (errEl) { errEl.textContent = msg; errEl.style.display = 'block'; } else { showToast(msg); }
      return false;
    }
    platformLinks.youtube = cData.connection;
    saveJson('muxis_pwa_platform_links', platformLinks);
    document.getElementById('platform-connect-backdrop')?.classList.remove('open');
    renderStreamingPlatformUI();
    openPlatformHub('youtube');
    showToast('YouTube Music library synced!');
    return true;
  }

  async function startGoogleYouTubeOAuth(includeYtScope = false) {
    const wantScope = includeYtScope === true;
    const errEl = document.getElementById('pc-error-box');
    const oauthBtn = document.getElementById('pc-oauth-btn');
    errEl.style.display = 'none';
    const rand = new Uint8Array(24); crypto.getRandomValues(rand);
    const pollSecret = Array.from(rand, (b) => b.toString(16).padStart(2, '0')).join('');
    oauthBtn.disabled = true; oauthBtn.textContent = wantScope ? 'Waiting for YouTube API Consent...' : 'Waiting for Google YouTube Auth...';
    try {
      const res = await fetch(`${WORKER_URL}/api/auth/google/start?scope=youtube&poll_secret=${encodeURIComponent(pollSecret)}&app_redirect=${encodeURIComponent(window.location.href.split('#')[0])}`);
      const start = await res.json();
      if (!res.ok || !start.auth_url) {
        errEl.textContent = start.error || 'Google OAuth unavailable right now.';
        errEl.style.display = 'block';
        oauthBtn.disabled = false; oauthBtn.textContent = 'Continue with Google (YouTube Music)';
        return;
      }
      let targetUrl = start.auth_url;
      if (wantScope && start.mode !== 'google_direct' && !/[?&]yt_scope=1/.test(targetUrl)) {
        targetUrl += (targetUrl.includes('?') ? '&' : '?') + 'yt_scope=1';
      }
      localStorage.setItem('muxis_yt_pending_state', start.state);
      localStorage.setItem('muxis_yt_pending_secret', pollSecret);
      localStorage.setItem('muxis_yt_pending_ts', String(Date.now()));
      const isStandalone = window.navigator.standalone === true || window.matchMedia('(display-mode: standalone)').matches;
      const popup = isStandalone ? null : window.open(targetUrl, '_blank', 'width=480,height=660');
      if (!popup || popup.closed) {
        window.location.assign(targetUrl);
        return;
      }
      const deadline = Date.now() + 3 * 60 * 1000;
      let finished = false;
      let closedChecks = 0;

      const cleanup = () => {
        if (finished) return;
        finished = true;
        clearInterval(timer);
        window.removeEventListener('message', onMsg);
        localStorage.removeItem('muxis_yt_pending_state');
        localStorage.removeItem('muxis_yt_pending_secret');
        localStorage.removeItem('muxis_yt_pending_ts');
        oauthBtn.disabled = false; oauthBtn.textContent = 'Continue with Google (YouTube Music)';
      };

      const pollOnce = async () => {
        if (finished) return;
        if (Date.now() > deadline) { cleanup(); return; }
        try {
          const poll = await fetch(`${WORKER_URL}/api/auth/google/poll`, {
            method: 'POST', headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ state: start.state, poll_secret: pollSecret })
          });
          if (!poll.ok) return;
          const pData = await poll.json();
          if (pData.status === 'complete') {
            cleanup();
            try { if (popup && !popup.closed) popup.close(); } catch (_) {}
            await finishGoogleYouTubeConnect(pData, errEl);
          } else if (pData.status === 'error' || pData.status === 'expired') {
            cleanup();
            errEl.textContent = pData.error || 'Google sign-in expired or cancelled.';
            errEl.style.display = 'block';
          } else if (popup && popup.closed) {
            closedChecks += 1;
            if (closedChecks >= 3) cleanup();
          }
        } catch (_) {}
      };

      const onMsg = (ev) => {
        if (
          ev.origin !== 'https://muxis-cloud.firebaseapp.com' &&
          ev.origin !== 'https://muxis-cloud.web.app' &&
          ev.origin !== WORKER_URL
        ) {
          return;
        }
        if (ev?.data?.type === 'muxis_yt_oauth' && ev.data.state === start.state) {
          pollOnce();
        }
      };
      window.addEventListener('message', onMsg);
      const timer = setInterval(pollOnce, 1300);
    } catch (_) {
      oauthBtn.disabled = false; oauthBtn.textContent = 'Continue with Google (YouTube Music)';
      errEl.textContent = 'Could not reach MUXIS Cloud.';
      errEl.style.display = 'block';
    }
  }

  async function launchPkceRedirect(authEndpoint, clientId, statePrefix, scopeStr, missingMsg) {
    const errEl = document.getElementById('pc-error-box');
    const cid = (clientId || '').trim();
    if (!cid) { errEl.textContent = missingMsg; errEl.style.display = 'block'; return; }
    const bytes = new Uint8Array(48); crypto.getRandomValues(bytes);
    const verifier = btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
    const challenge = btoa(String.fromCharCode(...new Uint8Array(digest))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    const redirectUri = window.location.href.split('?')[0].split('#')[0];
    const randState = new Uint8Array(12); crypto.getRandomValues(randState);
    const state = `${statePrefix}${Array.from(randState, (b) => b.toString(16).padStart(2, '0')).join('')}`;
    const u = new URL(authEndpoint);
    localStorage.setItem('muxis_pkce_verifier', verifier);
    localStorage.setItem('muxis_pkce_cid', cid);
    localStorage.setItem('muxis_pkce_redir', redirectUri);
    u.searchParams.set('client_id', cid);
    u.searchParams.set('response_type', 'code');
    u.searchParams.set('redirect_uri', redirectUri);
    u.searchParams.set('code_challenge_method', 'S256');
    u.searchParams.set('code_challenge', challenge);
    u.searchParams.set('state', state);
    if (authEndpoint.includes('accounts.spotify.com')) u.searchParams.set('show_dialog', 'true');
    if (scopeStr) u.searchParams.set('scope', scopeStr);
    window.location.href = u.toString();
  }

  async function startSpotifyPkceFlow() {
    const errEl = document.getElementById('pc-error-box');
    const oauthBtn = document.getElementById('pc-oauth-btn');
    errEl.style.display = 'none';
    const cid = (document.getElementById('pc-cid-input')?.value || oauthConfig.spotifyClientId || '').trim();
    if (!cid) {
      errEl.textContent = 'Use "Continue with Spotify (Instant Hub)" above to stream curated mixes without a Client ID, or paste a Spotify Client ID / Playlist link.';
      errEl.style.display = 'block';
      return;
    }

    const rand = new Uint8Array(24); crypto.getRandomValues(rand);
    const pollSecret = Array.from(rand, (b) => b.toString(16).padStart(2, '0')).join('');
    oauthBtn.disabled = true;
    oauthBtn.textContent = 'Opening Spotify Login...';

    try {
      const startRes = await fetch(`${WORKER_URL}/api/auth/spotify/start`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify({
          clientId: cid,
          poll_secret: pollSecret,
          app_redirect: window.location.href.split('?')[0].split('#')[0]
        })
      });
      const start = await startRes.json().catch(() => ({}));
      if (!startRes.ok || !start.auth_url) {
        errEl.textContent = start.error || 'Could not start Spotify login.';
        errEl.style.display = 'block';
        oauthBtn.disabled = false;
        oauthBtn.textContent = 'Continue with Spotify';
        return;
      }

      const popup = window.open(start.auth_url, 'muxis_spotify_oauth', 'width=480,height=680');
      if (!popup || popup.closed) {
        localStorage.setItem('muxis_sp_srv_state', start.state);
        localStorage.setItem('muxis_sp_srv_poll_secret', pollSecret);
        window.location.href = start.auth_url;
        return;
      }

      oauthBtn.textContent = 'Waiting for Spotify Sign-In...';
      let finished = false;
      const deadline = Date.now() + 3 * 60 * 1000;

      const checkPoll = async () => {
        if (finished) return;
        try {
          const pollRes = await fetch(`${WORKER_URL}/api/auth/spotify/poll`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
            body: JSON.stringify({ state: start.state, poll_secret: pollSecret })
          });
          if (!pollRes.ok) return;
          const pData = await pollRes.json();
          if (pData.status === 'complete' && pData.connection) {
            finished = true;
            clearInterval(timer);
            window.removeEventListener('message', onPopupMsg);
            try { if (popup && !popup.closed) popup.close(); } catch (_) {}
            oauthBtn.disabled = false;
            oauthBtn.textContent = 'Continue with Spotify';
            platformLinks.spotify = pData.connection;
            saveJson('muxis_pwa_platform_links', platformLinks);
            document.getElementById('platform-connect-backdrop').classList.remove('open');
            renderStreamingPlatformUI();
            openPlatformHub('spotify');
            showToast('Spotify signed in cleanly!');
          } else if (pData.status === 'error' || pData.status === 'expired') {
            finished = true;
            clearInterval(timer);
            window.removeEventListener('message', onPopupMsg);
            oauthBtn.disabled = false;
            oauthBtn.textContent = 'Continue with Spotify';
            errEl.textContent = pData.error || 'Spotify sign-in cancelled or expired.';
            errEl.style.display = 'block';
          }
        } catch (_) {}
      };

      const onPopupMsg = (ev) => {
        if (ev.origin !== WORKER_URL) return;
        if (ev?.data?.type === 'muxis_spotify_oauth' && ev.data.state === start.state) {
          checkPoll();
        }
      };
      window.addEventListener('message', onPopupMsg);

      const timer = setInterval(() => {
        if (finished) return;
        if (Date.now() > deadline || popup.closed) {
          clearInterval(timer);
          window.removeEventListener('message', onPopupMsg);
          setTimeout(async () => {
            await checkPoll();
            if (!finished) {
              oauthBtn.disabled = false;
              oauthBtn.textContent = 'Continue with Spotify';
            }
          }, 350);
          return;
        }
        checkPoll();
      }, 1200);
    } catch (_) {
      oauthBtn.disabled = false;
      oauthBtn.textContent = 'Continue with Spotify';
      errEl.textContent = 'Network timeout connecting to MUXIS Cloud.';
      errEl.style.display = 'block';
    }
  }

  async function startSoundCloudPkceFlow() {
    const cid = document.getElementById('pc-cid-input')?.value || oauthConfig.soundcloudClientId;
    await launchPkceRedirect(
      'https://secure.soundcloud.com/authorize',
      cid,
      'sc_pkce_',
      'non-expiring',
      'Enter a SoundCloud App Client ID (or switch to Profile / Handle tab for instant zero-key sync).'
    );
  }

  async function syncPlatformHub(key) {
    if (!authToken) return;
    showToast(`Syncing ${PLATFORM_META[key].name}...`);
    try {
      const res = await fetch(`${WORKER_URL}/api/stream/links/sync`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify({ platform: key })
      });
      const d = await res.json();
      if (res.ok && d.connection) {
        platformLinks[key] = d.connection;
        saveJson('muxis_pwa_platform_links', platformLinks);
        renderStreamingPlatformUI();
        showToast(`${PLATFORM_META[key].name} hub synced!`);
      } else {
        showToast(d.error || 'Sync failed.');
      }
    } catch (_) { showToast('Network error during sync.'); }
  }

  async function disconnectPlatformHub(key) {
    if (!authToken || !window.confirm(`Disconnect ${PLATFORM_META[key].name} from MUXIS Cloud?`)) return;
    try {
      const res = await fetch(`${WORKER_URL}/api/stream/links/disconnect`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${authToken}`, 'X-Muxis-Client': 'pwa' },
        body: JSON.stringify({ platform: key })
      });
      if (res.ok) {
        platformLinks[key] = { isConnected: false };
        saveJson('muxis_pwa_platform_links', platformLinks);
        renderStreamingPlatformUI();
        showToast(`${PLATFORM_META[key].name} disconnected`);
      }
    } catch (_) {}
  }

  function loadJson(k, fb) { try { const v = localStorage.getItem(k); return v ? JSON.parse(v) : fb; } catch (_) { return fb; } }
  function saveJson(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch (_) {} }
  function showToast(msg) {
    const el = document.getElementById('toast'); el.textContent = msg; el.classList.add('show');
    clearTimeout(el._t); el._t = setTimeout(() => el.classList.remove('show'), 2500);
  }

  // Anonymous PWA presence heartbeat (no user audio metadata sent)
  (function reportPwaPresence() {
    const sendPwaBeat = async () => {
      try {
        const ua = navigator.userAgent || '';
        const plat = (/iPhone|iPad|iPod/i.test(ua) || (/Macintosh/i.test(ua) && navigator.maxTouchPoints > 1))
          ? 'ios'
          : (/Android/i.test(ua) ? 'android' : (/Win/i.test(ua) ? 'windows' : (/Mac/i.test(ua) ? 'macos' : (/Linux/i.test(ua) ? 'linux' : 'other'))));
        if (window.MuxisTelemetry && typeof window.MuxisTelemetry.sendTelemetryPing === 'function') {
          await window.MuxisTelemetry.sendTelemetryPing(WORKER_URL, {
            surface: 'pwa',
            platform: plat,
            version: '1.2.46',
            deviceName: plat === 'ios' ? 'iPhone/iPad PWA' : 'Web PWA',
            authToken: authToken || '',
            userId: authUser?.id || ''
          });
          return;
        }
        let cid = localStorage.getItem('muxis_fp_visitor_id') || localStorage.getItem('muxis_visitor_cid');
        if (!cid || cid.length < 8) {
          cid = (window.crypto && crypto.randomUUID)
            ? crypto.randomUUID()
            : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
          localStorage.setItem('muxis_visitor_cid', cid);
        }
        fetch(`${WORKER_URL}/api/public/visit`, {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          keepalive: true,
          body: JSON.stringify({ client_id: cid, fingerprint_id: cid, platform: plat, surface: 'pwa', version: '1.2.46' })
        }).catch(() => {});
      } catch (_) {}
    };
    sendPwaBeat();
    setInterval(() => { if (!document.hidden) sendPwaBeat(); }, 300000);
    document.addEventListener('visibilitychange', () => {
      if (!document.hidden) sendPwaBeat();
    });
  })();
})();
