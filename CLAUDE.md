# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**Always reply to the user in Vietnamese.**

**Before working on any module, read `docs/cau-truc-phan-mem.md`.** It fixes the module structure, build order, main tables, and how modules link through the LSX/IO codes. The milestone plan and the old-system feature map are in `docs/doi-chieu-chuc-nang.md`. Change those docs before changing the menu or the order.

**Before building or changing any screen, read `docs/chuan-giao-dien.md`** (mandatory for every module): use the shared components in `src/components/chung` (PageHeader, KpiStrip, FilterBar, DataTable, DetailDrawer, badges); do not make per-module copies.

**Before reporting ANY UI work as done: run the "BẢNG TỰ SOÁT GIAO DIỆN"** (`docs/chuan-giao-dien.md` section 7): take screenshots, check items (a)–(g) at 1366px, 1920px, phone and all 3 themes, fix whatever fails, and report the result item by item (say plainly what was not checked).

**Mandatory for every module: "one group, figures split by plant"** (`docs/quy-tac-nghiep-vu.md` section 11, `docs/chuan-giao-dien.md` section 6): every page with figures has `ScopeSwitcher`, KPI cards split THCK / NMK / TBCD, dashboards have `PlantCompareTable`, every report and export has a plant column, and the server (`nm_ok`) enforces which plants a user may see.

**Before any business-logic work, read `docs/quy-tac-nghiep-vu.md`.** It is the single source of business rules (shared LSX code and its monthly sequence, IO creation, 5-level IO approval, F orders, stop and cancel). When it conflicts with existing code or older notes, the doc wins. Update the doc first when a rule changes.

## Migration in progress: Firebase → Supabase (branch `chuyen-supabase`)

This app is replacing the old "Tiến độ SX" system for all three factories. The backend is **Supabase (PostgreSQL)**. Firebase and the mock/localStorage mode were removed in milestone 1. The work goes milestone by milestone: after each one, run tsc and a build (see Commands for the dev-server rule), report in Vietnamese, commit, and wait for approval. Push (branch `chuyen-supabase` only) only when the user asks in that milestone; never merge into `main`.

- `BaoCaoTienDoSanXuat/` is the old system. It is git-ignored and **read-only**:
  - Never modify it, never connect to its database, and never run its `web/` bundle (its `config.js` may point to production).
  - SQL may only be copied out of it.
- `supabase/`:
  - `nen/` holds the base schema and `migrations/` holds `0000`–`0023`, both verbatim copies. Never edit them.
  - Run order and conventions are in `supabase/README.md`.
  - New DB changes go in `migrations/0024_*.sql` and later. `0031_quan_ly_lenh` is reserved for the paused Mốc 3 work: it is on branch `moc-3-dang-lam` (pushed; take parts from it only at milestone 5, 7 or 10) and has already run on dev. 0032 is milestone 4 (don_hang), 0033 its UI upgrade, 0034 the customer tree (customers are always leaves; `is_demo` flags and `demo_purge()`, also used by `seed/xoa_demo.sql`), 0035 the PO rework (new PO fields, 6-stage lifecycle `po_stage_auto` / manual override, `po_risk`), 0036 the per-plant view scope (`nm_duoc` / `nm_ok`, `dh_tong_quan(p)`), 0037 the legal-entity-only PO flag (`po.chi_phap_nhan`, changes how "PO có tham gia" counts), 0038 the LSX rules for those POs (section 10.19; default LSX plant = PO lead plant). 0039 is milestone 5 (LSX planning: approval states, lots, stage schedule `lsx_lich` (note `lsx_stage` belongs to Nesting), std hours/capacity, change requests, server blocks). 0040 adds admin stand-in approval (`qtv_duyet()`, switch in Thiết lập; rules 12.8), blocks scans on unreleased LSX unless `sx_truoc`, and phiếu file uploads (`lsx_file`, bucket `dh`, path `lsx/<code>/`). 0041 handles LSX with several PO lines (rules 12.10: per-line qty / due / BOM via `items.po_line_id` / stage schedule / progress; demo `seed/09`). 0042 lets L orders exceed the PO line quantity (rules 12.11: reason + TP KH approval; flag goes to the LSX that took quantity last; demo `seed/10`). 0043 locks the PO lines (ordered by id, before the LSX row and `lsx_seq`) wherever LSX quantities or approval change. 0044 makes the planning screens fast: set-based `lsx_tinh` / `lsx_gon` (the single formula for %, status and delay), the precomputed per-stage sums `lsx_cd_dem` with a dirty list (stale codes are computed live), and server paging `lsx_ds` / `lsx_tq` / `lsx_gantt(p)`; never read `lsx_cd_dem` directly, use `lsx_cd_nhieu`. 0045–0047 are milestone 5C (rules section 13): product catalog + versioned forecasts (`du_bao`), weekly LSX gathering several PO lines (`lsx_plan.gom`: one quantity and one BOM, `lsx_po_line` is only the FIFO allocation of finished goods; time-fence zones from `gom_cfg()`; forecast changes raise `DOI_KH` requests), container shipments (`chuyen`, one draft BBGH per PO). Demo `seed/11`, test `supabase/tests/gom.sql`. 0048: a product line is mandatory and only one of the 12 `lsx_cats` (never derive a new code); a trigger on `lsx_po_line` blocks lines of another product line; `lsx_canh_bao` holds the server warnings. 0049: every LSX creation form saves through `lsx_lap(p_loai, p, p_buoc)` (draft / submit / admin approve-now in one transaction); buttons come from `NutLap`. 0050 adds F (rework) orders (rules section 5): table `lsx_f`, `lsx_f_tao` (the one creation path, shared with future QC tickets; `lsx_lap` rejects kind F), deduction from the origin LSX and automatic restore by trigger when the F finishes; `po_lsx_codes` excludes F. UI in `ke-hoach/LsxF.tsx`, report `/ke-hoach/bao-cao-loi`. Demo `seed/12`, test `supabase/tests/lenh_f.sql`. 0051: a SUA F order may not start after the causing stage. 0052 starts milestone 5B (production plan by 13 stages, spec in the git-ignored `moc-5b-giai-doan.txt`; rules doc last section): `kh_gd`, `bom_cd` (one row per BOM column AY–FX, page `/danh-muc/cong-doan-bom`, test `supabase/tests/cong_doan_bom.sql`). 0053: BOM column → scan point is many-to-one (`bom_cd.stage`), logged by trigger in `bom_cd_nk`. 0054: approved scan-point rules (rules doc): `bom_cd.ngung`, `diem_quet` (old merged points, not for new BOMs), scanner assignment `/danh-muc/nguoi-quet` via `profiles.stages`, "no scanner" warning in `lsx_canh_bao`. 0055: BOM import (`/ke-hoach/lsx/[code]/bom`, parser `src/lib/bom/doc-bom.ts`; the server `bom_nhap` validates and derives steps from `bom_cd`; versions `bom_pb`, material balance `vt_ton`; item qty = LSX line qty × qty per set; test `supabase/tests/import_bom.sql`, sample files via `scripts/tao-bom-mau.mjs`). 0056 created the approved scan points (one per in-house / outsourced BOM column, named “Công đoạn – Đơn vị”). 0057: production dashboard by LSX in three tiers (`sx_tong_quan`, `sx_can_tien_do`; rules doc last section; test `supabase/tests/tong_quan_sx.sql`); it replaces the item-count `tq_nha_may` view. 0058: `kh_tree` as one set-based query (never call `po_row` per PO for aggregates); demo parent / child items `seed/13`. 0059: QR label printing on `/lenh` (`qr_print_log`, `qr_log_add/get`, `label_cfg_put`; builder `src/lib/qr-label.ts` ported from the old system; test `supabase/tests/in_nhan.sql`). 0060: progress pages use the planning status (`lsx_gon` tt) and `lsx_po_nhan` for the PO column (“Gom n PO”, “Theo dự báo”); `lsx_in_chan` blocks labels of unreleased LSX (same condition as the scan block), test `supabase/tests/lenh_trang_thai.sql`. 0061 is 5B part 3, the rough stage plan (spec D.1): `kh_mau` templates per product line (`/danh-muc/mau-ke-hoach`), `ngay_nghi`, `kh_lui` backward scheduling, `kh_so_bo` / `kh_so_bo_luu` (LSX tab “Kế hoạch”), rights `kh.xem` / `kh.lap`, fixed stage colors in `ke-hoach/gd-mau.ts`, test `supabase/tests/kh_so_bo.sql`. 0062: stages with progress keep actual dates (`kh_tien_do`), preparation stages before started production show “Đã qua”, only the rest is scheduled from today by `kh_xep`, per-LSX mode `SOM` (default) / `MUON`. 0063: working calendar (`ngay_nghi` per plant or `*`, NGHI / LAM, page `/thiet-lap/lich-lam-viec`); all working-day math goes through `lich_nghi` / `lich_so_ngay` (`kh_nghi` uses the plant set by `kh_dat_nm`; `dh_delay` takes the plant), so never test Sundays directly. Running stages end by actual rate; stages that do not apply are flagged `an`. 0064 is 5B part 4, the BOM-based proposal (spec D.2): same engine `kh_so_bo` with `che_do` `DE_XUAT` (durations from `kh_khoi_luong` ÷ `kh_nang_suat`, load from saved plans, material wait, manual dates kept), page `/ke-hoach/lsx/[code]/de-xuat` (`KhDeXuatView`; `DeXuatView` is the unrelated LSX proposal list), test `supabase/tests/de_xuat.sql`. 0065 refines the proposal (GB / FZ are per piece, GA per order; m and m² rates flagged `tam` until saved; plant load = saved proposals plus an automatic cached one `kh_tai_tam` for every released / in-production LSX; warehouse steps are not "unmapped"). 0066 is 5B part 5, three-step plan approval (spec D.3–D.4): `kh_duyet_gui` → `kh_duyet_xu_ly` (TBP_KH with `kh.kiem_tra`, then TP_KH with `kh.duyet`), baseline snapshots in `kh_goc` (never updated), UI `KhDuyet` / `KhChoDuyet`, test `supabase/tests/duyet_kh.sql`; it also fixes `perm_eff` so `kh.*` rights reach users (the module's view code is `kh.xem`). 0067: BOM FZ / GA are per order (divide by SL/ĐH), GB per piece; BOM template in private storage `dh/mau/BOM_CHUAN.xlsx` (admin uploads on the import page; build it with `scripts/tao-mau-bom-tai.cjs`); `kh_duyet_rut`; packing by packages (`KIEN`). 0068 (spec F): `kh_bang` / `kh_tai_tuan` read the per-day cache `kh_tai_tam` (filled about 3.5 s per call, call again while `con` > 0); page `/ke-hoach/san-xuat`, Gantt mode `KhGanttGd`, load view `KhTaiGd`, test `supabase/tests/bang_kh.sql`. 0069: actual rate is used only after scans on 2 different days reaching 10%; stages over 60 working days are flagged `dai`; the board rows are cached in `kh_bang_tam` (`kh_bang` recomputes inline only up to 200 running LSX), loads in `kh_tai_tam`, filled by `kh_tinh()` from the page and by the pg_cron job `kh-tinh-san` (`call kh_cron()`, every 5 minutes). The next free number is 0070. Each must be re-runnable, record itself in `app_migrations`, and keep the `perm_need(...)` line in every rebuilt function.
  - `seed/` is for the dev project only.
- The UI calls the old SQL through RPC. Key facts:
  - Login uses the MSNV (digits only) plus `@nhanvien.vn`. The suffix is internal: never show it or ask for it in the UI. Always display the MSNV with the full name.
  - Users are created through `nv_create` (0026), which wraps the old `admin_create_user`. The default password is MSNV + "123", and `profiles.must_change_pw` forces a change. While the flag is set, `is_active` / `is_admin` / `can_do` / `perm_need` block everything except `my_profile` and `pw_change`.
  - The stage→factory map lives in `app_settings` key `'stage_groups'`, and permissions in `role_rights` / `perm_codes()` (see `BaoCaoTienDoSanXuat/PERMS_MATRIX.md`).
- Setup guide for the user: `docs/huong-dan-supabase.md`. Env vars are `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`. Never use a secret or service_role key in browser code.
- Screenshots of the old UI are meant to be in `anh-tien-do-sx/` (git-ignored).
- `giao-dien-cu/` holds the old Firebase UI (PO/MO/IO screens, AppContext, mo-utils, bom-model, delay-utils) **for layout reference only**. It is excluded from tsconfig and never imported. Screens are rebuilt in `src/` on RPC in milestones 5–6, and the folder is deleted afterwards.

## Project

Order & production tracking for THACO ID TECH & AUTO (the brand shown in the UI; mechanical / special-equipment block), coordinating three internal factories: **THCK** (which includes the Xưởng Dân dụng workshop, DD), **TBCD**, and **NMK**. There are also external plants (KTV, SMRM, NMKHAC, NCC). UI text, comments and domain terms are in Vietnamese; keep new UI strings and comments in Vietnamese to match.

Domain hierarchy: source → shared LSX (code `PLANT-LINE-YYYYMM-SEQ-L|M|F`, sequence issued by the server) → items with a route of stages (`items.steps`). Every LSX has exactly one source (`lsx_plan.src`, 0027): `PO` (customer PO) or `PHIEU` (BLĐ-approved request) get a number at once via `lsx_create`; `BLD` (board directive) goes through `lsx_proposal_create` and gets its number only when the lead plant's TP KH approves (`lsx_proposal_approve`; profile `io_title = 'TP_KH'` and matching `plant`, the proposal's creator cannot approve it, 0028; since 0040 an admin may stand in for any approval, including their own items, while the Thiết lập switch is on). A PO can be attached later (`lsx_attach_po`, logged in `lsx_src_log`). F orders inherit the origin's source. All numbering goes through the internal `lsx_issue`. An IO arises only where the plant code changes along a route, and is never created automatically (milestone 6). The full rules are in `docs/quy-tac-nghiep-vu.md`.

## Commands

**Never run `npm run build` while the user may be running `npm run dev`**: both write `.next` and the build breaks the running dev server. Type-check with `npx tsc --noEmit`; if a full build is needed, build into a separate folder with `NEXT_DIST_DIR=.next-kiem-tra` (git-ignored; `next.config.mjs` reads it) or ask the user to stop dev first.

```bash
npm run dev      # dev server at http://localhost:3000
npx tsc --noEmit # type-check (default check; safe while the user's dev server runs)
NEXT_DIST_DIR=.next-kiem-tra npm run build   # full build into a separate folder; never touches .next
npm run build    # production build into .next — ONLY after the user has stopped npm run dev
npm run lint     # next lint (no ESLint config committed; first run may prompt to create one)

# DB (dev project only). SUPABASE_DB_PASSWORD comes from .env.local; never print it.
node scripts/chay-sql.mjs                 # nen/02, 03, migrations/*, kiem_tra (skips nen/01 and seed)
node scripts/chay-sql.mjs --tu 0024       # resume from a file
node scripts/chay-sql.mjs --chi <file>... # run only these files (seed/, tests/)
node scripts/chay-sql.mjs --chi supabase/tests/lsx_seq.sql   # SQL tests (rolled back)
node scripts/chay-sql.mjs --chi supabase/tests/lsx_nguon.sql # LSX source / proposal tests (rolled back)
node scripts/test-lsx-seq.mjs             # 50 parallel lsx_create: no duplicates or gaps
node scripts/chay-sql.mjs --chi supabase/tests/tien_do.sql   # scan / handover / undo tests (rolled back)
node scripts/test-quet-dong-thoi.mjs      # two users scanning the same step at once
node scripts/test-tai-khoan.cjs           # MSNV account flow via supabase-js
node scripts/test-lsx-tai.mjs             # 30 sessions x 10 LSX in parallel; cleans up after itself
node scripts/test-lsx-toc-do.mjs nap|do|don  # 2,000 LSX / 100,000 progress rows: load, time, delete
node scripts/test-lsx-trang.mjs           # page load times (build served on :3100, after `nap`)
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
    - `lsx_plan_list`: the LSX list, including the source fields shown in the "Nguồn" column.
    - `nv_*`: Nhân sự.
    - Production progress (Mốc 2, 0029; pages `/tong-quan`, `/quet`, `/chuyen-giao`, `/lich-su`, `/bao-cao` in `src/components/tien-do/`):
      - `tdq_stages` (stages with plant/workshop, plus the user's own stages), `scan_lookup` then `save_scans` (with a `client_id`), `undo_scan`.
      - `cg_list` (the old `ho_list` plus `kind` and `plant` per row, filter `p_plant`), `confirm_handovers` (pass `ns`/`nv` from `row.next`), `return_handovers`, `report_received`, `ack_handovers`.
      - `prog_log` (the scan log), `bc_tien_do` (the report; Excel export via `xlsx`), `tq_nha_may` and the old `ovw_stats`.
      - Scan rules are identical to the old system (0030): no skip-stage block, earlier steps auto-fill from later ones (`ecum_steps`), over-quantity is checked on reported numbers. Only the plants in `app_settings.tracked_plants` (THCK, NMK, TBCD) get cards and filter options; external steps count toward the sending plant (`tdq_esteps`). See sections 6a and 6b of the business-rules doc.
      - The camera scanner uses `jsqr` + getUserMedia, which needs HTTPS or localhost.
    - `pw_change`: password change.
- **Quản trị đơn hàng (Mốc 4, 0032; `src/components/don-hang/`, pages `/don-hang`, `/khach-hang`, `/po`, `/bao-gia`, `/bbgh`, `/giao-hang`):** rules in section 10 of the business-rules doc. The new tables have RLS with no policy and no grants: everything goes through SQL functions so money (`po.gia`) is stripped on the server. Never grant direct select on them. Only approved BBGH (`bb_note`) counts as delivered. Files live in the private bucket `dh`; limits are in `app_settings.dh_files`. Since 0032, `lsx_create` with source PO needs `lines:[{line_id, qty}]` of one PO. Since 0033: the "Báo giá" sub-module is off (`app_settings.sub_modules`, admin switch; a trigger blocks quote writes), customers have several contacts, BBGH has drafts (`NHAP`, reserves no quantity) and transport fields; the print template is only in `mau-bbgh.tsx`. Demo data: `seed/04`, `05`, `06`, `07`. The PO detail is its own page `/po/[id]` (`src/components/don-hang/po/`); tabs waiting on other modules show "Sắp có". Tests: `supabase/tests/don_hang.sql`, `node scripts/test-don-hang.cjs`.
- **Kế hoạch & LSX (Mốc 5, 0039; `src/components/ke-hoach/`, pages `/ke-hoach/*`, `/danh-muc/thoi-gian-chuan`):** rules in section 12 of the business-rules doc. New tables are RPC-only. Permissions `lsx.x/tao/duyet/dieu_do`, `danhmuc.x/thoi_gian_chuan`; approval also needs TP_KH of the lead plant. Demo: `seed/08`, `seed/09`. Never sum quantities of different PO lines; show "n hạng mục" (gathered LSX are one product, so their total is valid; the one exception is the total row of the shared PO selection table `BangPhanBo`, summed per unit). Test: `supabase/tests/ke_hoach.sql`.
- **`src/context/AuthContext.tsx`** handles login, profile and gating:
  - Login takes the MSNV and converts it to the internal email with `msnvToEmail` (`src/lib/msnv.ts`).
  - On session it loads `my_profile` and then `app_boot`. It signs out locked accounts.
  - It exposes `ready`, `mustChangePassword`, `isAdmin` and `can()`.
  - Display people with `tenNguoiDung(msnv, name)`.
- **`AppShell`** handles redirects and gating:
  - No session → `/login`.
  - `must_change_pw` → only the change-password form.
  - `adminOnly` pages (Nhân sự) are refused for non-admins.
  - It also renders the Sidebar and Header.
  - The Sidebar is a two-tier menu built from `src/lib/menu.ts` (`MENU`): a narrow module rail (icon + `short`) and, next to it, the sub-item panel of the module (collapsible, remembered per user; a drill-in drawer on phones). Items with an `href` are real pages, shown according to `right`. Items without one open the shared "Sắp có" page `/sap-co/<module>/<item>` (`src/app/sap-co/[...slug]`, `SapCoView`). To add a screen, give its menu item an `href` and a `right`.
- Provider order: `ThemeProvider` → `AuthProvider`.
  - The theme is the only thing kept in localStorage, per user on that machine: `thaco_theme:<uid>`, with `thaco_theme_last` used before login. `AuthProvider` calls `bindUser`.
  - There are 3 themes: `xanh-nhat` (default), `sang` and `toi`.
  - Every color lives in one place, `src/app/globals.css`, as CSS variables:
    - `--acc-*`: accent; Tailwind `blue-*` points to it.
    - `--neu-*`: neutral; Tailwind `slate-*` points to it.
    - `--sm-*`: the menu's sub-item panel (`.app-sm*` classes).
    - `--sb-*`: the module rail, the same style in all 3 themes: THACO blue `#00529C` with white text (a darker blue in `toi`). The classes `.app-sb` / `.app-sb-overlay` in globals.css give the menu and the mobile drawer a solid background that does not depend on Tailwind. The accent `--acc-600` is `#00529C` too. Also `--page-bg`, `--header-*`, `--brand*`, and `--plant-*` for the THCK / TBCD / NMK colors.
  - `tailwind.config.ts` maps the variables to classes (`bg-sb`, `text-sb-fg`, `bg-page`, `text-plant-thck`, …). Do not hard-code theme colors in screens.
  - Status colors are fixed: emerald = done, amber = in progress / at risk, rose = late.
- Shared UI pieces live in `src/components/common/ui.tsx`: Card, Modal, Tabs, Field, ErrorBox, and the button/input classes. RPC result types are in `src/types/index.ts` and keep SQL field names.
