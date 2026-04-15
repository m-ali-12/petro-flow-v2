(function(){
  'use strict';

  function alertBox(message, type='danger') {
    const el = document.getElementById('um-alert');
    if (!el) return;
    el.innerHTML = `<div class="alert alert-${type} alert-dismissible fade show">${message}<button type="button" class="btn-close" data-bs-dismiss="alert"></button></div>`;
  }

  async function init() {
    try {
      const context = await window.PetroRBAC.getContext();
      if (!['super_admin','admin'].includes(context.role)) {
        window.location.replace('index.html?reason=forbidden');
        return;
      }
      await loadUsers();
    } catch (error) {
      console.error(error);
      alertBox(error.message || 'Failed to load user management.');
    }
  }

  async function loadUsers() {
    const sb = await window.PetroRBAC.waitForSupabase();
    const { data, error } = await sb
      .from('user_profiles')
      .select('user_id, full_name, email, role, requested_role, account_status, can_manage_users, can_approve_entries, can_view_reports, can_manage_bank_deposits, can_manage_settings, pump_id, pumps(pump_name)')
      .order('created_at', { ascending: false });
    if (error) throw error;

    const pendingBody = document.getElementById('pending-users-body');
    const allBody = document.getElementById('all-users-body');
    const pending = (data || []).filter(x => x.account_status === 'pending');

    pendingBody.innerHTML = pending.length ? pending.map(row => `
      <tr>
        <td>${row.full_name || ''}</td>
        <td>${row.email || ''}</td>
        <td>${row.requested_role || ''}</td>
        <td>${row.pumps?.pump_name || '-'}</td>
        <td><span class="badge bg-warning text-dark">Pending</span></td>
        <td class="d-flex gap-2">
          <button class="btn btn-sm btn-success" data-approve="${row.user_id}">Approve</button>
          <button class="btn btn-sm btn-outline-danger" data-reject="${row.user_id}">Reject</button>
        </td>
      </tr>`).join('') : '<tr><td colspan="6" class="text-center text-muted py-4">No pending approvals</td></tr>';

    allBody.innerHTML = (data || []).map(row => `
      <tr>
        <td>${row.full_name || ''}</td>
        <td>${row.email || ''}</td>
        <td>
          <select class="form-select form-select-sm" data-role="${row.user_id}">
            ${['super_admin','admin','manager','employee'].map(role => `<option value="${role}" ${row.role===role?'selected':''}>${role.replace('_',' ')}</option>`).join('')}
          </select>
        </td>
        <td>${row.pumps?.pump_name || '-'}</td>
        <td>
          <select class="form-select form-select-sm" data-status="${row.user_id}">
            ${['pending','approved','rejected','inactive'].map(status => `<option value="${status}" ${row.account_status===status?'selected':''}>${status}</option>`).join('')}
          </select>
        </td>
        <td>
          <div class="form-check"><input class="form-check-input" type="checkbox" data-perm="manage_users" data-user="${row.user_id}" ${row.can_manage_users ? 'checked':''}><label class="form-check-label small">Manage users</label></div>
          <div class="form-check"><input class="form-check-input" type="checkbox" data-perm="approve_entries" data-user="${row.user_id}" ${row.can_approve_entries ? 'checked':''}><label class="form-check-label small">Approve entries</label></div>
          <div class="form-check"><input class="form-check-input" type="checkbox" data-perm="manage_bank_deposits" data-user="${row.user_id}" ${row.can_manage_bank_deposits ? 'checked':''}><label class="form-check-label small">Bank deposits</label></div>
          <div class="form-check"><input class="form-check-input" type="checkbox" data-perm="manage_settings" data-user="${row.user_id}" ${row.can_manage_settings ? 'checked':''}><label class="form-check-label small">Settings</label></div>
        </td>
        <td><button class="btn btn-sm btn-primary" data-save="${row.user_id}">Save</button></td>
      </tr>`).join('');

    bindEvents();
  }

  function bindEvents() {
    document.querySelectorAll('[data-approve]').forEach(btn => btn.onclick = () => quickDecision(btn.dataset.approve, 'approved'));
    document.querySelectorAll('[data-reject]').forEach(btn => btn.onclick = () => quickDecision(btn.dataset.reject, 'rejected'));
    document.querySelectorAll('[data-save]').forEach(btn => btn.onclick = () => saveRow(btn.dataset.save));
  }

  async function quickDecision(userId, status) {
    const sb = await window.PetroRBAC.waitForSupabase();
    const roleSelect = document.querySelector(`[data-role="${userId}"]`);
    const role = roleSelect ? roleSelect.value : 'employee';
    const patch = {
      account_status: status,
      role,
      approved_at: status === 'approved' ? new Date().toISOString() : null,
      can_manage_users: ['super_admin','admin'].includes(role),
      can_approve_entries: ['super_admin','admin','manager'].includes(role),
      can_manage_bank_deposits: ['super_admin','admin','manager'].includes(role),
      can_manage_settings: ['super_admin','admin'].includes(role)
    };
    const { error } = await sb.from('user_profiles').update(patch).eq('user_id', userId);
    if (error) return alertBox(error.message);
    alertBox(`User ${status} successfully.`, 'success');
    await loadUsers();
  }

  async function saveRow(userId) {
    const sb = await window.PetroRBAC.waitForSupabase();
    const role = document.querySelector(`[data-role="${userId}"]`).value;
    const account_status = document.querySelector(`[data-status="${userId}"]`).value;
    const patch = {
      role,
      account_status,
      approved_at: account_status === 'approved' ? new Date().toISOString() : null,
      can_manage_users: document.querySelector(`[data-perm="manage_users"][data-user="${userId}"]`).checked,
      can_approve_entries: document.querySelector(`[data-perm="approve_entries"][data-user="${userId}"]`).checked,
      can_manage_bank_deposits: document.querySelector(`[data-perm="manage_bank_deposits"][data-user="${userId}"]`).checked,
      can_manage_settings: document.querySelector(`[data-perm="manage_settings"][data-user="${userId}"]`).checked,
      can_view_reports: true
    };

    const { error } = await sb.from('user_profiles').update(patch).eq('user_id', userId);
    if (error) return alertBox(error.message);
    alertBox('User updated successfully.', 'success');
    await loadUsers();
  }

  document.addEventListener('DOMContentLoaded', init);
})();
