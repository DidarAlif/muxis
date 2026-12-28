(function () {
  var q = new URLSearchParams(window.location.search);
  var h = new URLSearchParams((window.location.hash || '').replace(/^#/, ''));
  var errCode = q.get('error_code') || h.get('error_code') || q.get('error') || h.get('error');
  var errDesc = q.get('error_description') || h.get('error_description');
  var badge = document.getElementById('status-badge');
  var title = document.getElementById('status-title');
  var msg = document.getElementById('status-message');
  var card = document.getElementById('status-card');
  var openBtn = document.getElementById('open-app-btn');
  if (openBtn && (window.location.search || window.location.hash)) {
    openBtn.href = 'muxis://auth-callback' + window.location.search + window.location.hash;
  }
  if (errCode) {
    if (card) card.style.borderColor = 'rgba(239, 68, 68, 0.45)';
    if (badge) {
      badge.textContent = 'LINK EXPIRED OR USED';
      badge.style.color = '#fca5a5';
    }
    if (title) title.textContent = 'Confirmation Link Expired';
    if (msg) {
      msg.textContent = errCode === 'otp_expired'
        ? 'This confirmation link has expired or was already used. Open MUXIS and request a fresh link.'
        : (errDesc || 'Verification could not complete. Open MUXIS and try again.');
    }
  } else {
    if (badge) badge.textContent = 'VERIFIED READY TO SYNC';
    if (title) title.textContent = 'Email Confirmed!';
    if (msg) msg.textContent = 'Your MUXIS Cloud account is verified. Return to MUXIS and sign in to sync across devices.';
  }
})();
