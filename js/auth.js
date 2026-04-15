(function () {
  'use strict';

  if (window.PETRO_AUTH_LOADED) return;
  window.PETRO_AUTH_LOADED = true;

  document.addEventListener('DOMContentLoaded', async function () {
    if (!window.PetroRBAC) return;

    const isAuthPage = window.PetroRBAC.isAuthPage();
    if (isAuthPage) {
      try {
        const session = await window.PetroRBAC.getSession();
        if (session) {
          const profile = await window.PetroRBAC.getProfile().catch(() => null);
          if (profile?.account_status === 'approved') {
            window.location.replace('index.html');
          }
        }
      } catch (e) {
        console.warn('Auth page session check skipped:', e.message);
      }
      return;
    }

    const profile = await window.PetroRBAC.requireAuth();
    if (!profile) return;

    bindLogout();
    hydrateUserUI(profile);
  });

  function bindLogout() {
    document.addEventListener('click', async function (e) {
      const target = e.target.closest('#logout-btn, [data-action="logout"]');
      if (!target) return;
      e.preventDefault();
      try {
        await window.PetroRBAC.logout();
      } catch (err) {
        console.error('Logout failed', err);
        alert('Logout failed. Please try again.');
      }
    });
  }

  function hydrateUserUI(profile) {
    const nameEl = document.getElementById('user-name-display');
    const emailEl = document.getElementById('user-email-display');
    const roleEl = document.getElementById('user-role-display');
    const pumpEl = document.getElementById('pump-name-display');

    if (nameEl) nameEl.textContent = profile.full_name || 'User';
    if (emailEl) emailEl.textContent = profile.email || '';
    if (roleEl) roleEl.textContent = (profile.role || 'employee').replace('_', ' ');
    if (pumpEl) pumpEl.textContent = profile.pumps?.pump_name || 'No pump assigned';

    document.querySelectorAll('[data-role-guard]').forEach((node) => {
      const allowed = node.getAttribute('data-role-guard').split(',').map((x) => x.trim());
      if (!allowed.includes(profile.role)) node.style.display = 'none';
    });
  }

  window.handleLogout = async function () {
    return window.PetroRBAC.logout();
  };
})();
