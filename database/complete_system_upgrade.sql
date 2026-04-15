-- PetroFlow complete system upgrade
-- Run in Supabase SQL Editor as a single script

begin;

create extension if not exists pgcrypto;

-- =====================================================
-- Utility columns on legacy tables
-- =====================================================

do $$
declare
  t text;
  tables text[] := array[
    'customers','transactions','daily_reports','tanks','settings','cash_advances',
    'stock_entries','rent_payments','company_transactions','company_repayments',
    'shops','mobil_customers','mobil_transactions','mobil_sales','mobil_arrivals',
    'stock_purchases','member_card_usage','expense_categories'
  ];
begin
  foreach t in array tables loop
    if to_regclass(t) is not null then
      execute format('alter table %I add column if not exists user_id uuid', t);
      execute format('alter table %I add column if not exists pump_id uuid', t);
      execute format('alter table %I add column if not exists created_by uuid', t);
      execute format('alter table %I add column if not exists updated_by uuid', t);
      execute format('alter table %I add column if not exists entry_date date', t);
      execute format('alter table %I add column if not exists accounting_month date', t);
      execute format('alter table %I add column if not exists approval_status text not null default ''approved''', t);
      execute format('alter table %I add column if not exists approved_by uuid', t);
      execute format('alter table %I add column if not exists approved_at timestamptz', t);
      execute format('alter table %I add column if not exists remarks text', t);
    end if;
  end loop;
end $$;

-- =====================================================
-- Core organization/auth tables
-- =====================================================
create table if not exists pumps (
  id uuid primary key default gen_random_uuid(),
  pump_name text not null,
  city text,
  province text,
  address text,
  phone text,
  owner_name text,
  start_month date,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists user_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  email text,
  phone text,
  role text not null default 'employee' check (role in ('super_admin','admin','manager','employee')),
  account_status text not null default 'pending' check (account_status in ('pending','approved','rejected','inactive')),
  requested_role text not null default 'employee' check (requested_role in ('admin','manager','employee')),
  pump_id uuid references pumps(id) on delete set null,
  can_manage_users boolean not null default false,
  can_approve_entries boolean not null default false,
  can_view_reports boolean not null default true,
  can_manage_bank_deposits boolean not null default false,
  can_manage_settings boolean not null default false,
  approved_by uuid,
  approved_at timestamptz,
  rejected_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists access_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  requested_role text not null check (requested_role in ('admin','manager','employee')),
  requested_pump_name text,
  request_notes text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists bank_accounts (
  id uuid primary key default gen_random_uuid(),
  pump_id uuid not null references pumps(id) on delete cascade,
  bank_name text not null,
  account_title text,
  account_number text,
  iban text,
  branch_name text,
  is_cash_deposit_target boolean not null default true,
  opening_balance numeric(14,2) not null default 0,
  current_balance numeric(14,2) not null default 0,
  is_active boolean not null default true,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists cash_deposits (
  id uuid primary key default gen_random_uuid(),
  pump_id uuid not null references pumps(id) on delete cascade,
  bank_account_id uuid not null references bank_accounts(id) on delete restrict,
  deposit_date date not null,
  accounting_month date not null,
  amount numeric(14,2) not null check (amount > 0),
  source_type text not null default 'daily_sale' check (source_type in ('daily_sale','previous_balance','other')),
  source_reference text,
  notes text,
  approval_status text not null default 'pending' check (approval_status in ('pending','approved','rejected')),
  deposited_by uuid,
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists daily_sale_bank_allocations (
  id uuid primary key default gen_random_uuid(),
  pump_id uuid not null references pumps(id) on delete cascade,
  allocation_date date not null,
  accounting_month date not null,
  total_sale numeric(14,2) not null default 0,
  total_deposit numeric(14,2) not null default 0,
  variance numeric(14,2) not null default 0,
  notes text,
  created_by uuid,
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (pump_id, allocation_date)
);

create table if not exists entry_approval_queue (
  id uuid primary key default gen_random_uuid(),
  table_name text not null,
  record_id uuid not null,
  pump_id uuid references pumps(id) on delete cascade,
  entry_date date not null,
  accounting_month date not null,
  submitted_by uuid,
  approval_status text not null default 'pending' check (approval_status in ('pending','approved','rejected')),
  approved_by uuid,
  approved_at timestamptz,
  rejection_reason text,
  created_at timestamptz not null default now(),
  unique (table_name, record_id)
);

-- =====================================================
-- Functions / triggers
-- =====================================================
create or replace function public.current_pump_id()
returns uuid
language sql
stable
as $$
  select pump_id from public.user_profiles where user_id = auth.uid()
$$;

create or replace function public.current_role()
returns text
language sql
stable
as $$
  select role from public.user_profiles where user_id = auth.uid()
$$;

create or replace function public.is_super_admin()
returns boolean
language sql
stable
as $$
  select exists(
    select 1 from public.user_profiles
    where user_id = auth.uid() and role = 'super_admin' and account_status = 'approved'
  )
$$;

create or replace function public.is_admin_or_manager()
returns boolean
language sql
stable
as $$
  select exists(
    select 1 from public.user_profiles
    where user_id = auth.uid()
      and role in ('super_admin','admin','manager')
      and account_status = 'approved'
  )
$$;

create or replace function public.is_approver()
returns boolean
language sql
stable
as $$
  select exists(
    select 1 from public.user_profiles
    where user_id = auth.uid()
      and account_status = 'approved'
      and (
        role in ('super_admin','admin')
        or can_approve_entries = true
      )
  )
$$;

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end $$;

create or replace function public.ensure_profile_from_auth()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pump_id uuid;
begin
  if new.raw_user_meta_data ? 'pump_name' then
    insert into public.pumps (
      pump_name, city, province, address, phone, owner_name, start_month
    )
    values (
      coalesce(new.raw_user_meta_data->>'pump_name', 'New Pump'),
      new.raw_user_meta_data->>'city',
      new.raw_user_meta_data->>'province',
      new.raw_user_meta_data->>'address',
      new.raw_user_meta_data->>'phone',
      new.raw_user_meta_data->>'full_name',
      coalesce((new.raw_user_meta_data->>'start_month')::date, date_trunc('month', current_date)::date)
    )
    returning id into v_pump_id;
  end if;

  insert into public.user_profiles (
    user_id, full_name, email, phone, requested_role, role, account_status, pump_id
  ) values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email, '@', 1)),
    new.email,
    new.raw_user_meta_data->>'phone',
    coalesce(new.raw_user_meta_data->>'requested_role', 'employee'),
    case when lower(new.email) = lower('superadmin@example.com') then 'super_admin' else 'employee' end,
    case when lower(new.email) = lower('superadmin@example.com') then 'approved' else 'pending' end,
    v_pump_id
  )
  on conflict (user_id) do update set
    full_name = excluded.full_name,
    email = excluded.email,
    phone = excluded.phone,
    requested_role = excluded.requested_role,
    pump_id = coalesce(public.user_profiles.pump_id, excluded.pump_id),
    updated_at = now();

  insert into public.access_requests(user_id, requested_role, requested_pump_name, request_notes, status)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'requested_role', 'employee'),
    new.raw_user_meta_data->>'pump_name',
    'Created during signup',
    case when lower(new.email) = lower('superadmin@example.com') then 'approved' else 'pending' end
  )
  on conflict do nothing;

  return new;
end $$;

drop trigger if exists on_auth_user_created_petroflow on auth.users;
create trigger on_auth_user_created_petroflow
  after insert on auth.users
  for each row execute function public.ensure_profile_from_auth();

create or replace function public.apply_common_entry_defaults()
returns trigger
language plpgsql
as $$
declare
  v_pump_id uuid;
  v_role text;
begin
  v_pump_id := public.current_pump_id();
  v_role := public.current_role();

  if new.user_id is null then new.user_id := auth.uid(); end if;
  if new.created_by is null then new.created_by := auth.uid(); end if;
  if new.updated_by is null then new.updated_by := auth.uid(); end if;
  if new.pump_id is null then new.pump_id := v_pump_id; end if;
  if new.entry_date is null then new.entry_date := current_date; end if;
  if new.accounting_month is null then new.accounting_month := date_trunc('month', new.entry_date)::date; end if;

  if v_role in ('employee','manager') then
    new.approval_status := coalesce(new.approval_status, 'pending');
  else
    new.approval_status := coalesce(new.approval_status, 'approved');
    if new.approval_status = 'approved' and new.approved_by is null then
      new.approved_by := auth.uid();
      new.approved_at := now();
    end if;
  end if;

  return new;
end $$;

create or replace function public.enqueue_for_approval()
returns trigger
language plpgsql
as $$
begin
  if new.approval_status = 'pending' then
    insert into public.entry_approval_queue(table_name, record_id, pump_id, entry_date, accounting_month, submitted_by, approval_status)
    values (tg_table_name, new.id, new.pump_id, new.entry_date, new.accounting_month, new.user_id, 'pending')
    on conflict (table_name, record_id) do update set
      approval_status = excluded.approval_status,
      entry_date = excluded.entry_date,
      accounting_month = excluded.accounting_month;
  else
    delete from public.entry_approval_queue where table_name = tg_table_name and record_id = new.id;
  end if;
  return new;
end $$;

create or replace function public.sync_bank_account_balance()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'INSERT' then
    if new.approval_status = 'approved' then
      update public.bank_accounts
      set current_balance = coalesce(current_balance,0) + coalesce(new.amount,0), updated_at = now()
      where id = new.bank_account_id;
    end if;
    return new;
  elsif tg_op = 'UPDATE' then
    if old.approval_status = 'approved' then
      update public.bank_accounts
      set current_balance = coalesce(current_balance,0) - coalesce(old.amount,0), updated_at = now()
      where id = old.bank_account_id;
    end if;
    if new.approval_status = 'approved' then
      update public.bank_accounts
      set current_balance = coalesce(current_balance,0) + coalesce(new.amount,0), updated_at = now()
      where id = new.bank_account_id;
    end if;
    return new;
  elsif tg_op = 'DELETE' then
    if old.approval_status = 'approved' then
      update public.bank_accounts
      set current_balance = coalesce(current_balance,0) - coalesce(old.amount,0), updated_at = now()
      where id = old.bank_account_id;
    end if;
    return old;
  end if;
  return null;
end $$;

-- apply triggers to core tables

do $$
declare
  t text;
  entry_tables text[] := array[
    'customers','transactions','daily_reports','tanks','settings','cash_advances',
    'stock_entries','rent_payments','company_transactions','company_repayments',
    'shops','mobil_customers','mobil_transactions','mobil_sales','mobil_arrivals',
    'stock_purchases','member_card_usage','expense_categories'
  ];
begin
  foreach t in array entry_tables loop
    if to_regclass(t) is not null then
      execute format('drop trigger if exists trg_%I_defaults on %I', t, t);
      execute format('create trigger trg_%I_defaults before insert or update on %I for each row execute function public.apply_common_entry_defaults()', t, t);
      execute format('drop trigger if exists trg_%I_approval_queue on %I', t, t);
      execute format('create trigger trg_%I_approval_queue after insert or update on %I for each row execute function public.enqueue_for_approval()', t, t);
    end if;
  end loop;
end $$;

drop trigger if exists trg_pumps_updated_at on public.pumps;
create trigger trg_pumps_updated_at before update on public.pumps for each row execute function public.touch_updated_at();
drop trigger if exists trg_profiles_updated_at on public.user_profiles;
create trigger trg_profiles_updated_at before update on public.user_profiles for each row execute function public.touch_updated_at();
drop trigger if exists trg_bank_accounts_updated_at on public.bank_accounts;
create trigger trg_bank_accounts_updated_at before update on public.bank_accounts for each row execute function public.touch_updated_at();
drop trigger if exists trg_cash_deposits_updated_at on public.cash_deposits;
create trigger trg_cash_deposits_updated_at before update on public.cash_deposits for each row execute function public.touch_updated_at();
drop trigger if exists trg_daily_sale_bank_allocations_updated_at on public.daily_sale_bank_allocations;
create trigger trg_daily_sale_bank_allocations_updated_at before update on public.daily_sale_bank_allocations for each row execute function public.touch_updated_at();

drop trigger if exists trg_sync_bank_account_balance on public.cash_deposits;
create trigger trg_sync_bank_account_balance
  after insert or update or delete on public.cash_deposits
  for each row execute function public.sync_bank_account_balance();

-- =====================================================
-- RLS
-- =====================================================
alter table public.pumps enable row level security;
alter table public.user_profiles enable row level security;
alter table public.access_requests enable row level security;
alter table public.bank_accounts enable row level security;
alter table public.cash_deposits enable row level security;
alter table public.daily_sale_bank_allocations enable row level security;
alter table public.entry_approval_queue enable row level security;

do $$
declare
  t text;
  entry_tables text[] := array[
    'customers','transactions','daily_reports','tanks','settings','cash_advances',
    'stock_entries','rent_payments','company_transactions','company_repayments',
    'shops','mobil_customers','mobil_transactions','mobil_sales','mobil_arrivals',
    'stock_purchases','member_card_usage','expense_categories'
  ];
begin
  foreach t in array entry_tables loop
    if to_regclass(t) is not null then
      execute format('alter table %I enable row level security', t);
      execute format('drop policy if exists %I_select_policy on %I', t, t);
      execute format('create policy %I_select_policy on %I for select using (pump_id = public.current_pump_id() or public.is_super_admin())', t, t);
      execute format('drop policy if exists %I_insert_policy on %I', t, t);
      execute format('create policy %I_insert_policy on %I for insert with check (pump_id = public.current_pump_id() or public.is_super_admin())', t, t);
      execute format('drop policy if exists %I_update_policy on %I', t, t);
      execute format('create policy %I_update_policy on %I for update using (pump_id = public.current_pump_id() or public.is_super_admin()) with check (pump_id = public.current_pump_id() or public.is_super_admin())', t, t);
      execute format('drop policy if exists %I_delete_policy on %I', t, t);
      execute format('create policy %I_delete_policy on %I for delete using (public.is_admin_or_manager() and (pump_id = public.current_pump_id() or public.is_super_admin()))', t, t);
    end if;
  end loop;
end $$;

drop policy if exists pumps_select_policy on public.pumps;
create policy pumps_select_policy on public.pumps for select using (id = public.current_pump_id() or public.is_super_admin());
drop policy if exists pumps_update_policy on public.pumps;
create policy pumps_update_policy on public.pumps for update using (public.is_admin_or_manager() and (id = public.current_pump_id() or public.is_super_admin())) with check (public.is_admin_or_manager());

drop policy if exists profiles_select_policy on public.user_profiles;
create policy profiles_select_policy on public.user_profiles for select using (user_id = auth.uid() or public.is_admin_or_manager());
drop policy if exists profiles_update_policy on public.user_profiles;
create policy profiles_update_policy on public.user_profiles for update using (public.is_admin_or_manager() or user_id = auth.uid()) with check (public.is_admin_or_manager() or user_id = auth.uid());

drop policy if exists access_requests_select_policy on public.access_requests;
create policy access_requests_select_policy on public.access_requests for select using (user_id = auth.uid() or public.is_admin_or_manager());
drop policy if exists access_requests_insert_policy on public.access_requests;
create policy access_requests_insert_policy on public.access_requests for insert with check (user_id = auth.uid() or public.is_super_admin());
drop policy if exists access_requests_update_policy on public.access_requests;
create policy access_requests_update_policy on public.access_requests for update using (public.is_admin_or_manager()) with check (public.is_admin_or_manager());

drop policy if exists bank_accounts_select_policy on public.bank_accounts;
create policy bank_accounts_select_policy on public.bank_accounts for select using (pump_id = public.current_pump_id() or public.is_super_admin());
drop policy if exists bank_accounts_modify_policy on public.bank_accounts;
create policy bank_accounts_modify_policy on public.bank_accounts for all using ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin()) with check ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin());

drop policy if exists cash_deposits_select_policy on public.cash_deposits;
create policy cash_deposits_select_policy on public.cash_deposits for select using (pump_id = public.current_pump_id() or public.is_super_admin());
drop policy if exists cash_deposits_modify_policy on public.cash_deposits;
create policy cash_deposits_modify_policy on public.cash_deposits for all using ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin()) with check ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin());

drop policy if exists allocation_select_policy on public.daily_sale_bank_allocations;
create policy allocation_select_policy on public.daily_sale_bank_allocations for select using (pump_id = public.current_pump_id() or public.is_super_admin());
drop policy if exists allocation_modify_policy on public.daily_sale_bank_allocations;
create policy allocation_modify_policy on public.daily_sale_bank_allocations for all using ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin()) with check ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin());

drop policy if exists approval_queue_select_policy on public.entry_approval_queue;
create policy approval_queue_select_policy on public.entry_approval_queue for select using ((pump_id = public.current_pump_id() and public.is_admin_or_manager()) or public.is_super_admin());
drop policy if exists approval_queue_update_policy on public.entry_approval_queue;
create policy approval_queue_update_policy on public.entry_approval_queue for update using ((pump_id = public.current_pump_id() and public.is_approver()) or public.is_super_admin()) with check ((pump_id = public.current_pump_id() and public.is_approver()) or public.is_super_admin());

-- =====================================================
-- helpful views
-- =====================================================
create or replace view public.v_pending_user_approvals as
select
  up.user_id,
  up.full_name,
  up.email,
  up.phone,
  up.role,
  up.requested_role,
  up.account_status,
  up.pump_id,
  p.pump_name,
  up.created_at
from public.user_profiles up
left join public.pumps p on p.id = up.pump_id
where up.account_status = 'pending';

create or replace view public.v_cash_deposit_summary as
select
  cd.pump_id,
  cd.deposit_date,
  cd.accounting_month,
  ba.bank_name,
  ba.account_title,
  sum(cd.amount) as total_deposit,
  count(*) as total_entries
from public.cash_deposits cd
join public.bank_accounts ba on ba.id = cd.bank_account_id
where cd.approval_status = 'approved'
group by cd.pump_id, cd.deposit_date, cd.accounting_month, ba.bank_name, ba.account_title;

-- =====================================================
-- seed a default super admin profile if matching auth user exists
-- replace email before running if needed
-- =====================================================
update public.user_profiles
set role = 'super_admin',
    account_status = 'approved',
    can_manage_users = true,
    can_approve_entries = true,
    can_view_reports = true,
    can_manage_bank_deposits = true,
    can_manage_settings = true,
    approved_at = now(),
    updated_at = now()
where lower(email) = lower('superadmin@example.com');

commit;
