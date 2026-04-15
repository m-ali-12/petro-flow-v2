# PetroFlow complete upgrade notes

This package upgrades the project around one unified system instead of scattered partial fixes.

## What is included

- Full role model: `super_admin`, `admin`, `manager`, `employee`
- Signup request flow with approval-required login
- Super admin/admin user approval and permission management page
- Shared profile + pump structure in Supabase
- Month-wise and date-wise entry support through `entry_date` and `accounting_month`
- Default trigger-based handling for legacy tables so older modules still receive the right pump/user/date defaults
- Multi-bank setup
- Daily sale bank deposit module with multiple bank support
- Approval queue foundation for employee/manager entries
- RLS policies so users only see their own pump data unless super admin

## Files added or replaced

- `database/complete_system_upgrade.sql`
- `js/rbac.js`
- `js/auth.js` replaced
- `login.html` replaced
- `signup.html` replaced
- `user-management.html`
- `js/user-management.js`
- `bank-deposits.html`
- `js/bank-deposits.js`
- `components/navbar.html` and `navbar.html` refreshed

## Required setup

1. Open Supabase SQL Editor.
2. Replace `superadmin@example.com` inside `database/complete_system_upgrade.sql` with your real first super admin email.
3. Run the SQL script once.
4. Deploy the updated frontend.
5. Create the first super admin using signup with the same email you inserted in SQL, or update an existing user row after signup.

## Important truth

This project contains many duplicate legacy JS files and alternate pages. I upgraded the main active flow and added trigger-based compatibility for the backend so the core system works together. The main pages to use going forward should be:

- `index.html`
- `customers.html`
- `transactions.html`
- `daily-readings.html`
- `stock.html`
- `reports.html`
- `settings.html`
- `user-management.html`
- `bank-deposits.html`

Old duplicate variants like `transactions1.html`, `mobil1.html`, `stock1.html`, and multiple `FIXED/v2/v5` scripts still exist in the project archive for reference, but they should not be treated as the final production path.
