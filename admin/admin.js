(function () {
  'use strict';

  const WORKER_URL = 'https://muxis-api-worker.a-leaf-org.workers.dev';
  let token = localStorage.getItem('muxis_cloud_token') || '';
  let allUsers = [];
  let trackedDevices = [];
  let activeFilter = 'pending';
  let searchQuery = '';
  let liveTimer = null;

  const loginView = document.getElementById('login-view');
  const forbiddenView = document.getElementById('forbidden-view');
  const dashView = document.getElementById('dashboard-view');
  const refreshBtn = document.getElementById('refresh-btn');
  const signoutBtn = document.getElementById('signout-btn');

  document.addEventListener('DOMContentLoaded', async () => {
    document.getElementById('google-admin-btn').addEventListener('click', startGoogleAdminLogin);
    document.getElementById('email-login-btn').addEventListener('click', emailLogin);
    document.getElementById('switch-account-btn').addEventListener('click', signOut);
    signoutBtn.addEventListener('click', signOut);
    refreshBtn.addEventListener('click', async () => {
      await loadPublicTelemetry(true);
      if (token) await loadAdminOverview();
    });

    document.querySelectorAll('.filter-tab').forEach((btn) => {
      btn.addEventListener('click', () => {
        activeFilter = btn.dataset.filter;
        document.querySelectorAll('.filter-tab').forEach((b) => b.classList.toggle('active', b === btn));
        renderUsers();
      });
    });

    document.getElementById('user-search').addEventListener('input', (e) => {
      searchQuery = e.target.value.trim().toLowerCase();
      renderUsers();
      renderDevices();
    });

    document.getElementById('require-approval-toggle').addEventListener('change', async (e) => {
      const enabled = e.target.checked;
      const res = await apiFetch('/api/admin/settings', {
        method: 'POST',
        body: JSON.stringify({ require_pwa_approval: enabled })
      });
      if (res.ok) showToast(enabled ? 'Approval Gate Enabled' : 'Open Auto-Approve Enabled');
      else e.target.checked = !enabled;
    });

    document.getElementById('save-oauth-keys-btn').addEventListener('click', async () => {
      const spotify_client_id = document.getElementById('admin-sp-cid').value.trim();
      const soundcloud_client_id = document.getElementById('admin-sc-cid').value.trim();
      const res = await apiFetch('/api/admin/settings', {
        method: 'POST',
        body: JSON.stringify({ spotify_client_id, soundcloud_client_id })
      });
      if (res.ok) showToast('OAuth Client IDs saved to Cloudflare D1');
      else showToast('Failed to save OAuth Client IDs');
    });

    document.getElementById('save-adsense-btn').addEventListener('click', async () => {
      const adsense_enabled = document.getElementById('adsense-enabled-toggle').checked;
      const adsense_client_id = document.getElementById('admin-adsense-cid').value.trim();
      const adsense_slot_home = document.getElementById('admin-adsense-slot-home').value.trim();
      const adsense_slot_download = document.getElementById('admin-adsense-slot-dl').value.trim();
      const adsense_slot_docs = document.getElementById('admin-adsense-slot-docs').value.trim();
      const res = await apiFetch('/api/admin/settings', {
        method: 'POST',
        body: JSON.stringify({ adsense_enabled, adsense_client_id, adsense_slot_home, adsense_slot_download, adsense_slot_docs })
      });
      const d = await res.json().catch(() => ({}));
      if (res.ok) {
        updateAdsTxtHint(adsense_client_id);
        showToast('Google AdSense settings saved');
      } else {
        showToast(d.error || 'Failed to save AdSense settings');
      }
    });

    document.getElementById('send-test-email-btn')?.addEventListener('click', sendTestEmail);
    document.getElementById('send-approved-backfill-btn')?.addEventListener('click', () => sendApprovedBackfill(null));

    await loadPublicTelemetry(false);
    if (token) await loadAdminOverview();
    else showLogin();
    if (!liveTimer) {
      liveTimer = setInterval(async () => {
        if (document.hidden) return;
        await loadPublicTelemetry(false);
        if (token) await loadAdminOverview();
      }, 30000);
    }
  });

  async function apiFetch(path, opts = {}) {
    const headers = Object.assign({ 'Content-Type': 'application/json' }, opts.headers || {});
    if (token) headers.Authorization = `Bearer ${token}`;
    return fetch(`${WORKER_URL}${path}`, Object.assign({}, opts, { headers }));
  }

  function showLogin() {
    loginView.style.display = 'block';
    forbiddenView.style.display = 'none';
    dashView.style.display = 'none';
    refreshBtn.style.display = 'inline-flex';
    signoutBtn.style.display = 'none';
  }

  function showForbidden(email) {
    loginView.style.display = 'none';
    forbiddenView.style.display = 'block';
    dashView.style.display = 'none';
    refreshBtn.style.display = 'inline-flex';
    signoutBtn.style.display = 'inline-flex';
    document.getElementById('forbidden-email-msg').textContent = email
      ? `${email} does not have administrator privileges. Sign in with an authorized administrator account.`
      : 'Administrator privileges required.';
  }

  async function loadPublicTelemetry(force = false) {
    try {
      const res = await fetch(`${WORKER_URL}/api/public/stats${force ? '?refresh=1' : ''}`, { cache: 'no-store' });
      if (!res.ok) return;
      const d = await res.json();
      const lt = d.liveTelemetry || {};
      const gh = d.github || {};
      const wd = d.websiteDownloads || {};
      const ghByPlat = gh.releaseDownloadsByPlatform || {};
      const wdByPlat = wd.byPlatform || {};
      const byPlat = {
        windows: Number(ghByPlat.windows || 0) + Number(wdByPlat.windows || 0),
        android: Number(ghByPlat.android || 0) + Number(wdByPlat.android || 0),
        ios: Number(ghByPlat.ios || 0) + Number(wdByPlat.ios || 0),
        macos: Number(ghByPlat.macos || 0) + Number(wdByPlat.macos || 0),
        linux: Number(ghByPlat.linux || 0) + Number(wdByPlat.linux || 0),
        pwa: Number(wdByPlat.pwa || 0),
      };
      const ghTotal = Number(gh.releaseDownloadsTotal || 0);
      const webTotal = Number(wd.totalClicks || 0);
      applyTelemetryCards({
        online_app_users: Number(lt.onlineAppUsers || 0),
        online_total_visitors: Number(lt.onlineTotalVisitors || 0),
        dau_app: Number(lt.dauApp || 0),
        dau_total: Number(lt.dauTotal || 0),
        mau_app: Number(lt.mauApp || 0),
        mau_total: Number(lt.mauTotal || 0),
        total_downloads: ghTotal + webTotal,
        github_downloads: ghTotal,
        website_clicks: webTotal,
        unique_fingerprints: Number(lt.uniqueFingerprints || d.users?.siteVisitorsTotal || 0),
        downloads_by_platform: byPlat,
      });
    } catch (_) {}
  }

  function applyTelemetryCards(t) {
    if (!t) return;
    const fmt = (n) => Number(n || 0).toLocaleString();
    const onlineEl = document.getElementById('stat-live-online');
    const onlineSubEl = document.getElementById('stat-live-sub');
    const dlEl = document.getElementById('stat-downloads-total');
    const dlSubEl = document.getElementById('stat-downloads-sub');
    const dauEl = document.getElementById('stat-dau');
    const dauSubEl = document.getElementById('stat-dau-sub');
    const mauEl = document.getElementById('stat-mau');
    const mauSubEl = document.getElementById('stat-mau-sub');
    const syncTimeEl = document.getElementById('telemetry-sync-time');
    const stripEl = document.getElementById('platform-downloads-strip');

    if (onlineEl) onlineEl.textContent = fmt(t.online_app_users);
    if (onlineSubEl) onlineSubEl.textContent = `${fmt(t.online_total_visitors)} total active incl. web`;
    if (dlEl) dlEl.textContent = fmt(t.total_downloads);
    if (dlSubEl) dlSubEl.textContent = `${fmt(t.github_downloads)} GitHub + ${fmt(t.website_clicks)} site`;
    if (dauEl) dauEl.textContent = fmt(t.dau_app);
    if (dauSubEl) dauSubEl.textContent = `${fmt(t.dau_total)} total daily unique`;
    if (mauEl) mauEl.textContent = fmt(t.mau_app);
    if (mauSubEl) mauSubEl.textContent = `${fmt(t.mau_total)} total (${fmt(t.unique_fingerprints)} IDs)`;
    if (syncTimeEl) syncTimeEl.textContent = `LIVE • ${new Date().toLocaleTimeString()}`;

    if (stripEl && t.downloads_by_platform) {
      const bp = t.downloads_by_platform;
      const items = [
        ['WINDOWS', bp.windows],
        ['ANDROID', bp.android],
        ['IOS', bp.ios],
        ['MACOS', bp.macos],
        ['LINUX', bp.linux],
        ['PWA LAUNCH', bp.pwa],
      ];
      stripEl.innerHTML = `<span style="color:var(--accent);font-weight:800;">DOWNLOADS BY OS:</span>` +
        items.map(([label, val]) => `<span class="plat-dl-chip">${label} <b>${fmt(val)}</b></span>`).join('');
    }
  }

  function showDashboard() {
    loginView.style.display = 'none';
    forbiddenView.style.display = 'none';
    dashView.style.display = 'block';
    refreshBtn.style.display = 'inline-flex';
    signoutBtn.style.display = 'inline-flex';
  }

  async function emailLogin() {
    const email = document.getElementById('email-input').value.trim();
    const password = document.getElementById('pass-input').value;
    const errEl = document.getElementById('login-error');
    errEl.style.display = 'none';
    try {
      const res = await fetch(`${WORKER_URL}/api/auth/login`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ email, password })
      });
      const data = await res.json();
      if (!res.ok || !data.access_token) {
        errEl.textContent = data.error || 'Login failed.';
        errEl.style.display = 'block';
        return;
      }
      token = data.access_token;
      localStorage.setItem('muxis_cloud_token', token);
      if (data.user) localStorage.setItem('muxis_cloud_user', JSON.stringify(data.user));
      await loadAdminOverview();
    } catch (_) {
      errEl.textContent = 'Connection error reaching Cloudflare Worker.';
      errEl.style.display = 'block';
    }
  }

  async function startGoogleAdminLogin() {
    const errEl = document.getElementById('login-error');
    errEl.style.display = 'none';
    const rand = new Uint8Array(24);
    crypto.getRandomValues(rand);
    const pollSecret = Array.from(rand, (b) => b.toString(16).padStart(2, '0')).join('');
    const appRedirect = window.location.href.split('#')[0];

    try {
      const startRes = await fetch(
        `${WORKER_URL}/api/auth/google/start?poll_secret=${encodeURIComponent(pollSecret)}&app_redirect=${encodeURIComponent(appRedirect)}`
      );
      const startData = await startRes.json();
      if (!startRes.ok || !startData.auth_url) {
        errEl.textContent = startData.error || 'Google Sign-In unavailable.';
        errEl.style.display = 'block';
        return;
      }

      const popup = window.open(startData.auth_url, '_blank', 'width=480,height=640');
      const deadline = Date.now() + 3 * 60 * 1000;
      const timer = setInterval(async () => {
        if (Date.now() > deadline) { clearInterval(timer); return; }
        try {
          const pollRes = await fetch(`${WORKER_URL}/api/auth/google/poll`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ state: startData.state, poll_secret: pollSecret })
          });
          if (!pollRes.ok) return;
          const pData = await pollRes.json();
          if (pData.status === 'complete' && pData.access_token) {
            clearInterval(timer);
            try { if (popup && !popup.closed) popup.close(); } catch (_) {}
            token = pData.access_token;
            localStorage.setItem('muxis_cloud_token', token);
            if (pData.user) localStorage.setItem('muxis_cloud_user', JSON.stringify(pData.user));
            await loadAdminOverview();
          } else if (pData.status === 'error' || pData.status === 'expired') {
            clearInterval(timer);
            errEl.textContent = pData.error || 'Google authentication cancelled or expired.';
            errEl.style.display = 'block';
          }
        } catch (_) {}
      }, 1300);
    } catch (_) {
      errEl.textContent = 'Network timeout starting Google Sign-In.';
      errEl.style.display = 'block';
    }
  }

  async function loadAdminOverview() {
    try {
      const res = await apiFetch('/api/admin/overview');
      if (res.status === 401) {
        signOut();
        return;
      }
      if (res.status === 403) {
        const me = JSON.parse(localStorage.getItem('muxis_cloud_user') || '{}');
        showForbidden(me.email);
        return;
      }
      if (!res.ok) return;
      const data = await res.json();
      allUsers = data.users || [];
      trackedDevices = data.telemetry?.tracked_devices || [];
      applyTelemetryCards(data.telemetry);
      document.getElementById('stat-pending').textContent = String(data.stats?.pending ?? 0);
      document.getElementById('stat-approved').textContent = String(data.stats?.approved ?? 0);
      document.getElementById('stat-rejected').textContent = String(data.stats?.rejected ?? 0);
      document.getElementById('stat-total').textContent = String(data.stats?.total ?? 0);
      document.getElementById('require-approval-toggle').checked = data.require_pwa_approval !== false;
      document.getElementById('admin-sp-cid').value = data.spotify_client_id || '';
      document.getElementById('admin-sc-cid').value = data.soundcloud_client_id || '';
      document.getElementById('adsense-enabled-toggle').checked = Boolean(data.adsense_enabled);
      document.getElementById('admin-adsense-cid').value = data.adsense_client_id || '';
      document.getElementById('admin-adsense-slot-home').value = data.adsense_slot_home || '';
      document.getElementById('admin-adsense-slot-dl').value = data.adsense_slot_download || '';
      document.getElementById('admin-adsense-slot-docs').value = data.adsense_slot_docs || '';
      updateAdsTxtHint(data.adsense_client_id || '');
      updateSmtpCard(data);
      showDashboard();
      renderUsers();
      renderDevices();
    } catch (_) {
      showToast('Failed to fetch admin data');
    }
  }

  function statusLabel(s) {
    if (s === 'online') return 'ONLINE NOW';
    if (s === 'active_today') return 'ACTIVE TODAY';
    if (s === 'idle') return 'IDLE (30D)';
    return 'OFFLINE';
  }

  function renderUsers() {
    const stack = document.getElementById('users-list');
    const devSection = document.getElementById('devices-section');
    stack.innerHTML = '';

    if (activeFilter === 'devices') {
      stack.style.display = 'none';
      if (devSection) devSection.style.display = 'block';
      renderDevices();
      return;
    }
    stack.style.display = 'flex';
    if (devSection) devSection.style.display = 'block';

    const filtered = allUsers.filter((u) => {
      if (activeFilter !== 'all' && u.pwa_approval_status !== activeFilter) return false;
      if (searchQuery) {
        const devHay = (u.devices || []).map((d) => `${d.device_name} ${d.platform} ${d.fingerprint_id}`).join(' ');
        const hay = `${u.id || ''} ${u.email} ${u.display_name || ''} ${devHay}`.toLowerCase();
        if (!hay.includes(searchQuery)) return false;
      }
      return true;
    });

    if (!filtered.length) {
      const empty = document.createElement('div');
      empty.className = 'glass-panel';
      empty.style.cssText = 'padding: 28px; text-align: center; color: var(--muted); font-size: 14px;';
      empty.textContent = `No ${activeFilter === 'all' ? '' : activeFilter + ' '}users found.`;
      stack.appendChild(empty);
      return;
    }

    filtered.forEach((u) => {
      const row = document.createElement('article');
      row.className = 'user-row glass-panel';

      const meta = document.createElement('div');
      meta.className = 'user-meta';
      const av = document.createElement('div');
      av.className = 'user-avatar';
      if (u.avatar_url && /^https?:\/\//i.test(String(u.avatar_url))) {
        const img = document.createElement('img');
        img.src = u.avatar_url;
        img.referrerPolicy = 'no-referrer';
        img.alt = '';
        av.appendChild(img);
      } else {
        av.textContent = (u.display_name || u.email || 'M').slice(0, 1).toUpperCase();
      }

      const txt = document.createElement('div');
      txt.className = 'user-text';
      const title = document.createElement('strong');
      title.appendChild(document.createTextNode(u.display_name || 'MUXIS User'));
      const statusBadge = document.createElement('span');
      statusBadge.className = `status-pill ${u.pwa_approval_status}`;
      statusBadge.textContent = u.pwa_approval_status;
      title.appendChild(statusBadge);
      const devStatus = u.device_status || 'offline';
      const liveBadge = document.createElement('span');
      liveBadge.className = `status-pill ${devStatus}`;
      liveBadge.textContent = statusLabel(devStatus);
      title.appendChild(liveBadge);
      if (u.is_admin) {
        const admBadge = document.createElement('span');
        admBadge.className = 'status-pill admin';
        admBadge.textContent = 'ADMIN';
        title.appendChild(admBadge);
      } else if (u.pwa_approval_status === 'approved') {
        const mailPill = document.createElement('span');
        mailPill.className = u.pwa_approved_email_sent_at ? 'status-pill approved' : 'status-pill pending';
        mailPill.textContent = u.pwa_approved_email_sent_at ? 'MAIL SENT' : 'NO MAIL YET';
        title.appendChild(mailPill);
      } else if (u.pwa_approval_status === 'pending' && u.pwa_request_email_sent_at) {
        const reqPill = document.createElement('span');
        reqPill.className = 'status-pill approved';
        reqPill.textContent = 'REQUEST MAILED';
        title.appendChild(reqPill);
      }

      const sub = document.createElement('span');
      const dt = u.created_at ? new Date(u.created_at).toLocaleDateString() : '';
      const lastDt = u.last_active_at ? new Date(u.last_active_at).toLocaleString() : 'Never synced';
      sub.textContent = `ID: ${u.id} • ${u.email} • ${(u.auth_provider || 'email').toUpperCase()}${dt ? ' • Joined ' + dt : ''} • Seen: ${lastDt}`;
      txt.append(title, sub);

      const devs = Array.isArray(u.devices) ? u.devices : [];
      if (devs.length) {
        const devWrap = document.createElement('div');
        devWrap.className = 'device-badges-wrap';
        devs.forEach((d) => {
          const chip = document.createElement('span');
          chip.className = 'device-chip';
          const fpTxt = d.fingerprint_id ? ` • FP:${d.fingerprint_id.slice(0, 12)}` : '';
          chip.textContent = `${(d.platform || 'dev').toUpperCase()} (${d.device_name || 'Device'}) v${d.client_version || '?'}${fpTxt} [${statusLabel(d.status)}]`;
          devWrap.appendChild(chip);
        });
        txt.appendChild(devWrap);
      }
      meta.append(av, txt);

      const actions = document.createElement('div');
      actions.className = 'row-actions';

      if (u.pwa_approval_status !== 'approved') {
        const appBtn = document.createElement('button');
        appBtn.type = 'button';
        appBtn.className = 'btn-sm approve';
        appBtn.textContent = 'Approve Access';
        appBtn.addEventListener('click', () => setUserStatus(u.id, 'approved'));
        actions.appendChild(appBtn);
      } else if (!u.is_admin) {
        const mailBtn = document.createElement('button');
        mailBtn.type = 'button';
        mailBtn.className = 'btn-sm';
        mailBtn.textContent = u.pwa_approved_email_sent_at ? 'Resend Mail' : 'Send Mail';
        mailBtn.addEventListener('click', () => sendApprovedBackfill(u));
        actions.appendChild(mailBtn);
      }

      if (!u.is_admin && u.pwa_approval_status !== 'rejected') {
        const rejBtn = document.createElement('button');
        rejBtn.type = 'button';
        rejBtn.className = 'btn-sm reject';
        rejBtn.textContent = u.pwa_approval_status === 'approved' ? 'Revoke' : 'Reject';
        rejBtn.addEventListener('click', () => setUserStatus(u.id, 'rejected'));
        actions.appendChild(rejBtn);
      }

      if (!u.is_admin) {
        const delBtn = document.createElement('button');
        delBtn.type = 'button';
        delBtn.className = 'btn-sm';
        delBtn.textContent = 'Delete';
        delBtn.addEventListener('click', () => deleteUser(u));
        actions.appendChild(delBtn);
      }

      row.append(meta, actions);
      stack.appendChild(row);
    });
  }

  function renderDevices() {
    const devStack = document.getElementById('devices-list');
    const cntBadge = document.getElementById('devices-count-badge');
    if (!devStack) return;
    devStack.innerHTML = '';

    const list = trackedDevices.filter((d) => {
      if (!searchQuery) return true;
      const hay = `${d.fingerprint_id} ${d.platform} ${d.surface} ${d.device_name} ${d.user_id || ''} ${d.user_email || ''}`.toLowerCase();
      return hay.includes(searchQuery);
    });
    if (cntBadge) cntBadge.textContent = `${list.length} TRACKED DEVICES`;

    if (!list.length) {
      const empty = document.createElement('div');
      empty.className = 'glass-panel';
      empty.style.cssText = 'padding: 22px; text-align: center; color: var(--muted); font-size: 13.5px;';
      empty.textContent = 'No FingerprintJS or native device heartbeats recorded yet.';
      devStack.appendChild(empty);
      return;
    }

    list.forEach((d) => {
      const row = document.createElement('article');
      row.className = 'user-row glass-panel';
      const meta = document.createElement('div');
      meta.className = 'user-meta';
      const av = document.createElement('div');
      av.className = 'user-avatar';
      av.textContent = (d.platform || 'D').slice(0, 2).toUpperCase();

      const txt = document.createElement('div');
      txt.className = 'user-text';
      const title = document.createElement('strong');
      title.appendChild(document.createTextNode(d.device_name || `${(d.platform || 'Client').toUpperCase()} Device`));
      const stPill = document.createElement('span');
      stPill.className = `status-pill ${d.status || 'offline'}`;
      stPill.textContent = statusLabel(d.status);
      title.appendChild(stPill);
      const surfPill = document.createElement('span');
      surfPill.className = 'status-pill approved';
      surfPill.textContent = `${(d.surface || 'app').toUpperCase()} • ${(d.platform || 'other').toUpperCase()}`;
      title.appendChild(surfPill);

      const sub = document.createElement('span');
      const seen = d.last_seen_at ? new Date(d.last_seen_at).toLocaleString() : 'Unknown';
      const userLabel = d.user_email ? `User: ${d.user_email} (${d.user_id})` : (d.user_id ? `User ID: ${d.user_id}` : 'Guest / Unauthenticated');
      const confPct = d.fp_confidence ? ` • Conf: ${Math.round(Number(d.fp_confidence) * 100)}%` : '';
      sub.textContent = `FP/Device ID: ${d.fingerprint_id} • ${userLabel} • v${d.client_version || '?'}${confPct} • Pings: ${d.heartbeat_count || 1} • Seen: ${seen}`;
      txt.append(title, sub);
      meta.append(av, txt);
      row.appendChild(meta);
      devStack.appendChild(row);
    });
  }

  async function setUserStatus(userId, status) {
    const res = await apiFetch(`/api/admin/users/${encodeURIComponent(userId)}/status`, {
      method: 'POST',
      body: JSON.stringify({ status })
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      showToast(data.error || 'Action failed');
      return;
    }
    const er = data.email_result;
    if (status === 'approved' && er) {
      if (er.sent) showToast('Approved & approval email sent!');
      else if (er.skipped) showToast('Approved (set SMTP_PASS to send email)');
      else showToast(`Approved (email failed: ${er.error || 'SMTP error'})`);
    } else {
      showToast(`User marked as ${status}`);
    }
    await loadAdminOverview();
  }

  function updateSmtpCard(data) {
    const badge = document.getElementById('smtp-status-badge');
    const sender = document.getElementById('smtp-sender-code');
    const pendingBadge = document.getElementById('smtp-pending-count-badge');
    const sendBtn = document.getElementById('send-approved-backfill-btn');
    const unmailed = Number(data.pending_approval_emails || 0);
    if (sender && data.smtp_user) sender.textContent = data.smtp_user;
    if (badge) {
      badge.textContent = data.email_configured ? 'SMTP READY' : 'SMTP_PASS NOT SET';
      badge.style.color = data.email_configured ? '#00ff88' : '#fbbf24';
    }
    if (pendingBadge) {
      pendingBadge.textContent = `${unmailed} UNMAILED APPROVED`;
    }
    if (sendBtn) {
      sendBtn.textContent = unmailed > 0
        ? `Send Approval Mail (${unmailed} Already-Approved)`
        : 'All Approved Users Mailed';
      sendBtn.disabled = !data.email_configured || unmailed === 0;
    }
  }

  async function sendTestEmail() {
    const statusEl = document.getElementById('smtp-action-status');
    if (statusEl) statusEl.textContent = 'Sending test email...';
    const res = await apiFetch('/api/admin/emails/test', {
      method: 'POST',
      body: JSON.stringify({})
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      if (statusEl) statusEl.textContent = data.error || 'Test email failed.';
      showToast(data.error || 'Test email failed');
      return;
    }
    if (statusEl) statusEl.textContent = `Test sent to ${data.to}`;
    showToast(`Test email sent to ${data.to}`);
  }

  async function sendApprovedBackfill(singleUser) {
    const statusEl = document.getElementById('smtp-action-status');
    const msg = singleUser
      ? `Send approval email to ${singleUser.email}?`
      : 'Send the approval email to all already-approved non-admin users who have not received it yet?';
    if (!window.confirm(msg)) return;
    if (statusEl) statusEl.textContent = 'Sending approval emails...';
    const payload = singleUser ? { user_id: singleUser.id, force: true } : {};
    const res = await apiFetch('/api/admin/emails/send-approved-backfill', {
      method: 'POST',
      body: JSON.stringify(payload)
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      if (statusEl) statusEl.textContent = data.error || 'Send failed.';
      showToast(data.error || 'Approval email send failed');
      return;
    }
    const summary = `Sent: ${data.sent}, Failed: ${data.failed}`;
    if (statusEl) statusEl.textContent = summary;
    showToast(summary);
    await loadAdminOverview();
  }

  async function deleteUser(u) {
    if (!window.confirm(`Permanently delete cloud account for ${u.email}?`)) return;
    const res = await apiFetch(`/api/admin/users/${encodeURIComponent(u.id)}`, { method: 'DELETE' });
    if (res.ok) {
      showToast('User removed');
      await loadAdminOverview();
    }
  }

  function signOut() {
    token = '';
    localStorage.removeItem('muxis_cloud_token');
    localStorage.removeItem('muxis_cloud_user');
    showLogin();
  }

  function updateAdsTxtHint(clientId) {
    const el = document.getElementById('admin-ads-txt-hint');
    if (!el) return;
    if (/^ca-pub-\d{10,20}$/.test(clientId)) {
      el.textContent = `ads.txt: google.com, ${clientId.replace(/^ca-/, '')}, DIRECT, f08c47fec0942fa0`;
    } else {
      el.textContent = 'Enter ca-pub-XXXXXXXXXXXXXXXX above and mirror in website/ads.txt for verification.';
    }
  }

  function showToast(msg) {
    const el = document.getElementById('toast');
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(el._t);
    el._t = setTimeout(() => el.classList.remove('show'), 2500);
  }
})();
