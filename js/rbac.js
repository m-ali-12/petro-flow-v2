(function () {
  'use strict';

  if (window.PetroRBAC) return;

  const AUTH_PAGES = ['login.html', 'signup.html', 'forgot-password.html'];

  function pathname() {
    return window.location.pathname.split('/').pop() || 'index.html';
  }

  function isAuthPage() {
    return AUTH_PAGES.includes(pathname());
  }

  async function waitForSupabase() {
    let tries = 0;
    while (!window.supabaseClient && tries < 100) {
      await new Promise((resolve) => setTimeout(resolve, 100));
      tries += 1;
    }
    if (!window.supabaseClient) throw new Error('Supabase client not initialized');
    return window.supabaseClient;
  }

  async function getSession() {
    const sb = await waitForSupabase();
    const { data, error } = await sb.auth.getSession();
    if (error) throw error;
    return data.session || null;
  }

  async function getUser() {
    const sb = await waitForSupabase();
    const { data, error } = await sb.auth.getUser();
    if (error) throw error;
    return data.user || null;
  }

  async function getProfile(forceRefresh = false) {
    if (!forceRefresh && window.__petroProfile) return window.__petroProfile;
    const sb = await waitForSupabase();
    const user = await getUser();
    if (!user) return null;

    const { data, error } = await sb
      .from('user_profiles')
      .select('*, pumps(id, pump_name, city, province, address, phone, start_month)')
      .eq('user_id', user.id)
      .maybeSingle();

    if (error) throw error;
    window.__petroProfile = data || null;
    return window.__petroProfile;
  }

  function canAccessPage(profile) {
    if (!profile) return false;
    if (profile.account_status !== 'approved') return false;

    const page = pathname();
    const role = profile.role;

    const rules = {
      'user-management.html': ['super_admin', 'admin'],
      'bank-deposits.html': ['super_admin', 'admin', 'manager'],
      'settings.html': ['super_admin', 'admin'],
      'company-account.html': ['super_admin', 'admin'],
      'reports.html': ['super_admin', 'admin', 'manager'],
      'rent.html': ['super_admin', 'admin', 'manager'],
      'mobil.html': ['super_admin', 'admin', 'manager'],
      'stock.html': ['super_admin', 'admin', 'manager'],
      'transactions.html': ['super_admin', 'admin', 'manager', 'employee'],
      'customers.html': ['super_admin', 'admin', 'manager', 'employee'],
      'daily-readings.html': ['super_admin', 'admin', 'manager', 'employee'],
      'index.html': ['super_admin', 'admin', 'manager', 'employee']
    };

    if (!rules[page]) return true;
    return rules[page].includes(role);
  }

  async function requireAuth() {
    if (isAuthPage()) return null;

    try {
      const session = await getSession();
      if (!session) {
        window.location.replace('login.html');
        return null;
      }

      const profile = await getProfile();
      if (!profile) {
        window.location.replace('login.html?reason=profile-missing');
        return null;
      }

      if (profile.account_status === 'pending') {
        window.location.replace('login.html?reason=pending');
        return null;
      }

      if (profile.account_status === 'rejected') {
        window.location.replace('login.html?reason=rejected');
        return null;
      }

      if (!canAccessPage(profile)) {
        window.location.replace('index.html?reason=forbidden');
        return null;
      }

      window.__petroSession = session;
      return profile;
    } catch (error) {
      console.error('Auth guard failed:', error);
      window.location.replace('login.html');
      return null;
    }
  }

  async function logout() {
    const sb = await waitForSupabase();
    await sb.auth.signOut();
    window.location.replace('login.html');
  }

  async function getContext() {
    const profile = await getProfile();
    const user = await getUser();
    return {
      user,
      profile,
      pump: profile?.pumps || null,
      role: profile?.role || null,
      permissions: {
        manageUsers: !!profile?.can_manage_users || ['super_admin', 'admin'].includes(profile?.role),
        approveEntries: !!profile?.can_approve_entries || ['super_admin', 'admin'].includes(profile?.role),
        manageDeposits: !!profile?.can_manage_bank_deposits || ['super_admin', 'admin', 'manager'].includes(profile?.role),
        manageSettings: !!profile?.can_manage_settings || ['super_admin', 'admin'].includes(profile?.role)
      }
    };
  }

  window.PetroRBAC = {
    isAuthPage,
    waitForSupabase,
    getSession,
    getUser,
    getProfile,
    requireAuth,
    logout,
    getContext,
    canAccessPage
  };
})();
