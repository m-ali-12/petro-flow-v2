(function(){
  'use strict';

  let context = null;

  function showAlert(message, type='danger') {
    const box = document.getElementById('bd-alert');
    if (!box) return;
    box.innerHTML = `<div class="alert alert-${type} alert-dismissible fade show">${message}<button type="button" class="btn-close" data-bs-dismiss="alert"></button></div>`;
  }

  async function init() {
    context = await window.PetroRBAC.getContext();
    if (!['super_admin','admin','manager'].includes(context.role)) {
      window.location.replace('index.html?reason=forbidden');
      return;
    }

    const today = new Date();
    document.getElementById('depositDate').value = today.toISOString().slice(0,10);
    document.getElementById('accountingMonth').value = today.toISOString().slice(0,7);

    document.getElementById('bankForm').addEventListener('submit', saveBank);
    document.getElementById('depositForm').addEventListener('submit', saveDeposit);
    document.getElementById('refreshDeposits').addEventListener('click', loadAll);

    await loadAll();
  }

  async function loadAll() {
    await loadBanks();
    await loadDeposits();
  }

  async function loadBanks() {
    const sb = await window.PetroRBAC.waitForSupabase();
    const { data, error } = await sb.from('bank_accounts').select('*').order('bank_name');
    if (error) throw error;

    const select = document.getElementById('bankAccountId');
    const rows = data || [];
    select.innerHTML = rows.length ? rows.map(b => `<option value="${b.id}">${b.bank_name} ${b.account_title ? `- ${b.account_title}` : ''}</option>`).join('') : '<option value="">No bank accounts</option>';
  }

  async function loadDeposits() {
    const sb = await window.PetroRBAC.waitForSupabase();
    const { data, error } = await sb.from('cash_deposits').select('*, bank_accounts(bank_name, account_title)').order('deposit_date', { ascending: false }).limit(50);
    if (error) throw error;

    const body = document.getElementById('depositRows');
    body.innerHTML = (data || []).length ? data.map(d => `
      <tr>
        <td>${d.deposit_date || ''}</td>
        <td>${d.accounting_month || ''}</td>
        <td>${d.bank_accounts?.bank_name || ''}</td>
        <td>${Number(d.amount || 0).toLocaleString('en-PK', {minimumFractionDigits:2, maximumFractionDigits:2})}</td>
        <td><span class="badge bg-${d.approval_status === 'approved' ? 'success' : d.approval_status === 'pending' ? 'warning text-dark' : 'danger'}">${d.approval_status}</span></td>
        <td>${d.notes || '-'}</td>
      </tr>`).join('') : '<tr><td colspan="6" class="text-center text-muted py-4">No deposits found</td></tr>';
  }

  async function saveBank(e) {
    e.preventDefault();
    try {
      const sb = await window.PetroRBAC.waitForSupabase();
      const payload = {
        pump_id: context.profile.pump_id,
        bank_name: document.getElementById('bankName').value.trim(),
        account_title: document.getElementById('accountTitle').value.trim(),
        account_number: document.getElementById('accountNumber').value.trim(),
        opening_balance: Number(document.getElementById('openingBalance').value || 0),
        current_balance: Number(document.getElementById('openingBalance').value || 0),
        created_by: context.user.id
      };
      const { error } = await sb.from('bank_accounts').insert([payload]);
      if (error) throw error;
      showAlert('Bank account saved successfully.', 'success');
      e.target.reset();
      document.getElementById('openingBalance').value = 0;
      await loadBanks();
    } catch (error) {
      showAlert(error.message || 'Failed to save bank account.');
    }
  }

  async function saveDeposit(e) {
    e.preventDefault();
    try {
      const sb = await window.PetroRBAC.waitForSupabase();
      const depositDate = document.getElementById('depositDate').value;
      const accountingMonth = document.getElementById('accountingMonth').value + '-01';
      const totalSale = Number(document.getElementById('totalSale').value || 0);
      const amount = Number(document.getElementById('depositAmount').value || 0);
      const bankAccountId = document.getElementById('bankAccountId').value;
      if (!bankAccountId) throw new Error('Please create or select a bank account.');

      const depositPayload = {
        pump_id: context.profile.pump_id,
        bank_account_id: bankAccountId,
        deposit_date: depositDate,
        accounting_month: accountingMonth,
        amount,
        source_type: document.getElementById('sourceType').value,
        notes: document.getElementById('depositNotes').value.trim(),
        deposited_by: context.user.id,
        approval_status: ['super_admin','admin'].includes(context.role) ? 'approved' : 'pending'
      };
      const { error } = await sb.from('cash_deposits').insert([depositPayload]);
      if (error) throw error;

      const allocPayload = {
        pump_id: context.profile.pump_id,
        allocation_date: depositDate,
        accounting_month: accountingMonth,
        total_sale: totalSale,
        total_deposit: amount,
        variance: totalSale - amount,
        created_by: context.user.id,
        approved_by: ['super_admin','admin'].includes(context.role) ? context.user.id : null,
        approved_at: ['super_admin','admin'].includes(context.role) ? new Date().toISOString() : null
      };
      await sb.from('daily_sale_bank_allocations').upsert([allocPayload], { onConflict: 'pump_id,allocation_date' });

      showAlert('Deposit saved successfully.', 'success');
      e.target.reset();
      const today = new Date();
      document.getElementById('depositDate').value = today.toISOString().slice(0,10);
      document.getElementById('accountingMonth').value = today.toISOString().slice(0,7);
      await loadDeposits();
    } catch (error) {
      showAlert(error.message || 'Failed to save deposit.');
    }
  }

  document.addEventListener('DOMContentLoaded', () => init().catch(err => showAlert(err.message || 'Unable to initialize bank deposits.')));
})();
