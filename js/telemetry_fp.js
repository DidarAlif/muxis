// MUXIS FingerprintJS Telemetry & Live Presence Helper
// Uses open-source FingerprintJS v4 (@fingerprintjs/fingerprintjs) with deterministic fallback.

(function () {
  'use strict';

  const FP_CDN_URL = 'https://cdn.jsdelivr.net/npm/@fingerprintjs/fingerprintjs@4/dist/fp.min.js';
  const STORAGE_FP_KEY = 'muxis_fp_visitor_id';
  const STORAGE_CONF_KEY = 'muxis_fp_confidence';

  let fpPromise = null;

  function detectDeviceLabel() {
    const ua = navigator.userAgent || '';
    if (/iPhone/i.test(ua)) return 'iPhone Web';
    if (/iPad/i.test(ua) || (/Macintosh/i.test(ua) && navigator.maxTouchPoints > 1)) return 'iPad Web';
    if (/Android/i.test(ua)) return 'Android Browser';
    if (/Windows/i.test(ua)) return 'Windows Browser';
    if (/Mac/i.test(ua)) return 'macOS Browser';
    if (/Linux/i.test(ua)) return 'Linux Browser';
    return 'Web Browser';
  }

  function detectOsPlatform() {
    const ua = navigator.userAgent || '';
    if (/iPhone|iPad|iPod/i.test(ua) || (/Macintosh/i.test(ua) && navigator.maxTouchPoints > 1)) return 'ios';
    if (/Android/i.test(ua)) return 'android';
    if (/Win/i.test(ua)) return 'windows';
    if (/Mac/i.test(ua)) return 'macos';
    if (/Linux/i.test(ua)) return 'linux';
    return 'other';
  }

  async function computeFallbackFingerprint() {
    const raw = [
      navigator.userAgent || '',
      navigator.language || '',
      String(navigator.hardwareConcurrency || ''),
      String(screen?.width || 0) + 'x' + String(screen?.height || 0),
      String(Intl?.DateTimeFormat?.().resolvedOptions?.().timeZone || ''),
      String(navigator.platform || ''),
    ].join('|');
    if (window.crypto?.subtle) {
      const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(raw));
      return 'fpfb_' + Array.from(new Uint8Array(buf), (b) => b.toString(16).padStart(2, '0')).join('').slice(0, 24);
    }
    let h = 2166136261;
    for (let i = 0; i < raw.length; i++) {
      h ^= raw.charCodeAt(i);
      h = Math.imul(h, 16777619);
    }
    return 'fpfb_' + (h >>> 0).toString(16).padStart(8, '0');
  }

  function loadFingerprintJsScript() {
    if (window.FingerprintJS && typeof window.FingerprintJS.load === 'function') {
      return Promise.resolve(window.FingerprintJS);
    }
    return new Promise((resolve) => {
      const existing = document.querySelector('script[data-muxis-fpjs="1"]');
      if (existing) {
        const start = Date.now();
        const poll = setInterval(() => {
          if (window.FingerprintJS || Date.now() - start > 3500) {
            clearInterval(poll);
            resolve(window.FingerprintJS || null);
          }
        }, 120);
        return;
      }
      const s = document.createElement('script');
      s.src = FP_CDN_URL;
      s.async = true;
      s.crossOrigin = 'anonymous';
      s.dataset.muxisFpjs = '1';
      const timer = setTimeout(() => resolve(window.FingerprintJS || null), 3800);
      s.onload = () => { clearTimeout(timer); resolve(window.FingerprintJS || null); };
      s.onerror = () => { clearTimeout(timer); resolve(null); };
      document.head.appendChild(s);
    });
  }

  async function getFingerprint() {
    if (!fpPromise) {
      fpPromise = (async () => {
        try {
          const lib = await loadFingerprintJsScript();
          if (lib && typeof lib.load === 'function') {
            const agent = await lib.load({ monitoring: false });
            const res = await agent.get();
            if (res?.visitorId) {
              const conf = Number(res.confidence?.score || 0.7);
              try {
                localStorage.setItem(STORAGE_FP_KEY, res.visitorId);
                localStorage.setItem(STORAGE_CONF_KEY, String(conf));
              } catch {}
              return {
                visitorId: res.visitorId,
                confidence: conf,
                source: 'fingerprintjs',
                signals: {
                  tz: Intl?.DateTimeFormat?.().resolvedOptions?.().timeZone || '',
                  res: `${screen?.width || 0}x${screen?.height || 0}`,
                  cores: navigator.hardwareConcurrency || 0,
                },
              };
            }
          }
        } catch {}

        let cached = '';
        let cachedConf = 0.45;
        try {
          cached = localStorage.getItem(STORAGE_FP_KEY) || '';
          cachedConf = Number(localStorage.getItem(STORAGE_CONF_KEY) || 0.45);
        } catch {}
        if (cached && cached.length >= 8) {
          return {
            visitorId: cached,
            confidence: cachedConf,
            source: 'cached',
            signals: {
              tz: Intl?.DateTimeFormat?.().resolvedOptions?.().timeZone || '',
              res: `${screen?.width || 0}x${screen?.height || 0}`,
            },
          };
        }

        const fbId = await computeFallbackFingerprint();
        try {
          localStorage.setItem(STORAGE_FP_KEY, fbId);
          localStorage.setItem(STORAGE_CONF_KEY, '0.45');
        } catch {}
        return {
          visitorId: fbId,
          confidence: 0.45,
          source: 'fallback',
          signals: {
            tz: Intl?.DateTimeFormat?.().resolvedOptions?.().timeZone || '',
            res: `${screen?.width || 0}x${screen?.height || 0}`,
          },
        };
      })();
    }
    return fpPromise;
  }

  async function sendTelemetryPing(workerBase, options) {
    const opts = options || {};
    const fp = await getFingerprint();
    const surface = opts.surface || 'website';
    const platform = opts.platform || detectOsPlatform();
    const version = opts.version || '1.2.38';
    const deviceName = opts.deviceName || detectDeviceLabel();
    const token = opts.authToken || '';
    const userId = opts.userId || '';

    const visitPromise = fetch(`${workerBase}/api/public/visit`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      keepalive: true,
      body: JSON.stringify({
        client_id: fp.visitorId,
        fingerprint_id: fp.visitorId,
        fp_confidence: fp.confidence,
        device_name: deviceName,
        platform,
        surface,
        version,
        user_id: userId,
        signals: fp.signals,
      }),
    }).catch(() => null);

    if (token) {
      fetch(`${workerBase}/api/auth/heartbeat`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
        keepalive: true,
        body: JSON.stringify({
          fingerprint_id: fp.visitorId,
          fp_confidence: fp.confidence,
          device_name: deviceName,
          platform: surface === 'pwa' ? 'pwa' : platform,
          surface,
          client_version: version,
          signals: fp.signals,
        }),
      }).catch(() => null);
    }

    return visitPromise;
  }

  window.MuxisTelemetry = {
    getFingerprint,
    sendTelemetryPing,
    detectDeviceLabel,
    detectOsPlatform,
  };
})();
