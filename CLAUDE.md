# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**Always reply to the user in Vietnamese.**

**Before any business-logic work, read `docs/quy-tac-nghiep-vu.md`.** It is the single source of business rules (shared LSX code and its monthly sequence, IO creation, 5-level IO approval, F orders, stop and cancel). When it conflicts with existing code or older notes, the doc wins. Update the doc first when a rule changes.

## Migration in progress: Firebase → Supabase (branch `chuyen-supabase`)

This app is replacing the old "Tiến độ SX" system for all three factories. The backend is **Supabase (PostgreSQL)**. Firebase and the mock/localStorage mode were removed in milestone 1. The work goes milestone by milestone: after each one, run tsc and build, report in Vietnamese, commit, and wait for approval. Never push.

- `BaoCaoTienDoSanXuat/` is the old system. It is git-ignored and **read-only**:
  - Never modify it, never connect to its database, and never run its `web/` bundle (its `config.js` may point to production).
  - SQL may only be copied out of it.
- `supabase/`:
  - `nen/` holds the base schema and `migrations/` holds `0000`–`0023`, both verbatim copies. Never edit them.
  - Run order and conventions are in `supabase/README.md`.
  - New DB changes go in `migrations/0024_*.sql` and later. Each must be re-runnable, record itself in `app_migrations`, and keep the `perm_need(...)` line in every rebuilt function.
  - `seed/` is for the dev project only.
- The UI calls the old SQL through RPC. Key facts:
  - Login uses the MSNV (digits only) plus `@nhanvien.vn`. The suffix is internal: never show it or ask for it in the UI. Always display the MSNV with the full name.
  - Users are created through `nv_create` (0026), which wraps the old `admin_create_user`. The default password is MSNV + "123", and `profiles.must_change_pw` forces a change. While the flag is set, `is_active` / `is_admin` / `can_do` / `perm_need` block everything except `my_profile` and `pw_change`.
  - The stage→factory map lives in `app_settings` key `'stage_groups'`, and permissions in `role_rights` / `perm_codes()` (see `BaoCaoTienDoSanXuat/PERMS_MATRIX.md`).
- Setup guide for the user: `docs/huong-dan-supabase.md`. Env vars are `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`. Never use a secret or service_role key in browser code.
- Screenshots of the old UI are meant to be in `anh-tien-do-sx/` (git-ignored).
- `giao-dien-cu/` holds the old Firebase UI (PO/MO/IO screens, AppContext, mo-utils, bom-model, delay-utils) **for layout reference only**. It is excluded from tsconfig and never imported. Screens are rebuilt in `src/` on RPC in milestones 5–6, and the folder is deleted afterwards.

## Project

Order & production tracking for THACO Industries (mechanical / special-equipment block), coordinating three internal factories: **THCK** (which includes the Xưởng Dân dụng workshop, DD), **TBCD**, and **NMK**. There are also external plants (KTV, SMRM, NMKHAC, NCC). UI text, comments and domain terms are in Vietnamese; keep new UI strings and comments in Vietnamese to match.

Domain hierarchy: customer PO → shared LSX (code `PLANT-LINE-YYYYMM-SEQ-L|M|F`, sequence issued by the server via `lsx_create`) → items with a route of stages (`items.steps`). An IO arises only where the plant code changes along a route, and is never created automatically (milestone 6). The full rules are in `docs/quy-tac-nghiep-vu.md`.

## Commands

```bash
npm run dev      # dev server at http://localhost:3000
npm run build    # production build (also the main type-check)
npx tsc --noEmit # type-check only
npm run lint     # next lint (no ESLint config committed; first run may prompt to create one)

# DB (dev project only). SUPABASE_DB_PASSWORD comes from .env.local; never print it.
node scripts/chay-sql.mjs                 # nen/02, 03, migrations/*, kiem_tra (skips nen/01 and seed)
node scripts/chay-sql.mjs --tu 0024       # resume from a file
node scripts/chay-sql.mjs --chi <file>... # run only these files (seed/, tests/)
node scripts/chay-sql.mjs --chi supabase/tests/lsx_seq.sql   # SQL tests (rolled back)
node scripts/test-lsx-seq.mjs             # 50 parallel lsx_create: no duplicates or gaps
node scripts/test-tai-khoan.cjs           # MSNV account flow via supabase-js
```

## Architecture

Next.js 14 App Router + TypeScript + Tailwind + `@supabase/supabase-js`. Path alias `@/*` → `src/*`. Everything is client-side (`'use client'`). Pages in `src/app/*/page.tsx` are thin wrappers: `<AppShell>` plus a view from `src/components/`.

- **Data access** goes only through SQL functions called via `rpc()` in `src/lib/supabase.ts`. That wrapper throws an `Error` with a Vietnamese message, and `loiTiengViet` maps Supabase/auth errors.
  - Permissions are enforced server-side by RLS and `perm_need`. The UI's `can(right)` only hides things.
  - There is no client-side store. Each view loads its own data.
  - Existing RPCs in use:
    - `my_profile` and `app_boot`: profile and boot data, including the stage list.
    - `cat_view`: the Danh mục screen.
    - `data_page`: the items list. Filters are q, qf, stage, st, sort, f_lsx; paging uses the cursor in `next`.
    - `lsx_plan_list`: the LSX list.
    - `nv_*`: Nhân sự.
    - `pw_change`: password change.
- **`src/context/AuthContext.tsx`** handles login, profile and gating:
  - Login takes the MSNV and converts it to the internal email with `msnvToEmail` (`src/lib/msnv.ts`).
  - On session it loads `my_profile` and then `app_boot`. It signs out locked accounts.
  - It exposes `ready`, `mustChangePassword`, `isAdmin` and `can()`.
  - Display people with `tenNguoiDung(msnv, name)`.
- **`AppShell`** handles redirects and gating:
  - No session → `/login`.
  - `must_change_pw` → only the change-password form.
  - `adminOnly` pages (Nhân sự) are refused for non-admins.
  - It also renders the Sidebar and Header. Screens planned for later milestones are listed under "Sắp có" in the Sidebar.
- Provider order: `ThemeProvider` → `AuthProvider`. The theme is the only thing kept in localStorage.
- Shared UI pieces live in `src/components/common/ui.tsx`: Card, Modal, Tabs, Field, ErrorBox, and the button/input classes. RPC result types are in `src/types/index.ts` and keep SQL field names.
