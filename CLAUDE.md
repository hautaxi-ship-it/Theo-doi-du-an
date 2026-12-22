# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

**Always reply to the user in Vietnamese.**

## Project

Order & production tracking system for THACO Industries (mechanical / special-equipment block), coordinating three factories: **THCK**, **TBCD**, **NMK**. UI text, comments and domain terms are in Vietnamese — keep new UI strings and comments in Vietnamese to match.

Domain hierarchy: Customer Order (PO, `CustomerOrder`) → Manufacturing Orders (MO / LSX, assigned to a factory) and Internal Orders (IO). **An IO must always link to a parent PO or MO** — never allow orphan IOs. MO progress rolls up into the parent PO's progress.

## Commands

```bash
npm run dev      # dev server at http://localhost:3000
npm run build    # production build (also the main type-check)
npm start
npm run lint     # next lint (no ESLint config committed; first run may prompt to create one)
npx tsc --noEmit # type-check only
```

There is no test suite.

## Architecture

Next.js 14 App Router + TypeScript + Tailwind, Firebase (Auth, Firestore, Storage). Path alias `@/*` → `src/*`. Almost everything is client-side (`'use client'`); pages in `src/app/*/page.tsx` are thin wrappers that render `AppShell` + a component from `src/components/`.

### Dual data mode (most important concept)

`src/lib/firebase.ts` resolves Firebase config with priority: **localStorage override** (entered via `FirebaseConfigModal`) → `NEXT_PUBLIC_FIREBASE_*` env vars (`.env.local`, see `.env.example`). Placeholder/invalid values are rejected.

- **No valid config → fallback mode**: `AppContext` loads `src/lib/mock-data.ts` and persists every change to localStorage (keys prefixed with `STORAGE_PREFIX`). Auth uses `signInDemoFallback`.
- **Valid config → live mode**: `AppContext` subscribes to Firestore collections (only after the user is authenticated, to satisfy security rules) via `subscribeCollection` in `src/lib/firestore-service.ts`. An empty Firestore can be seeded from mock data (`seedMockDataToFirestore`).

Every mutation in `AppContext` branches on `firestoreDb && isFirebaseActive` — when adding a mutation, implement **both** paths. Data written to Firestore must go through `sanitizeForFirestore` (strips `undefined`). Collection names live in `COLLECTIONS` in `firebase.ts`; a new collection also needs rules in `firestore.rules` (and `storage.rules` for uploads).

### State & contexts

Provider order in `src/app/layout.tsx`: `ThemeProvider` → `AuthProvider` → `AppProvider`.

- `src/context/AppContext.tsx` (~2800 lines) is the single store and holds all domain state and CRUD actions (`useApp()`). Most features add state and actions here.
- `src/context/AuthContext.tsx`: login, user profile from the `users` collection, roles (`SystemUserRole` / `SYSTEM_USER_ROLES` in `src/types/index.ts`; legacy `KE_HOACH` maps to `KE_HOACH_KHOI`). `ADMIN` and `KE_HOACH_KHOI` have management rights.
- `AppShell` redirects unauthenticated users to `/login` and hosts global modals (create PO/MO/IO, Firebase config).
- All domain types are in `src/types/index.ts`.

### Domain logic modules (`src/lib/`)

- `mo-utils.ts`: standard MO code format and generation (`generateNextMOCode`), progress calculation (preparation and execution milestones), per-role progress edit permissions, PO progress rollup, product-line inference, legacy MO code migration.
- `warehouse-utils.ts`: warehouse stock parsing, low-stock thresholds, material-feedback percentages, and rule-based "AI" substitute-material suggestions and BOM-vs-stock analysis (heuristics, not an LLM). AI suggestions are only proposals: `userDecision` defaults to `'CHUA_DUYET'` and the user must approve.
- `bom-excel-writeback.ts`: parses BOM Excel files (e.g. TBNN.819-10 template) with `xlsx` and writes PHVT results back into the original workbook using the browser File System Access API (`showOpenFilePicker` / `createWritable`; check `supportsDirectFileWriteBack()`), with a download fallback. Session state is in `src/hooks/useBOMWritebackSession.ts`.
- `process-stages.ts` + `bom-model.ts` (shared-MO model, in progress on branch `lsx-chung-bom`): each PO gets **shared MOs** (`moModel: 'LSX_CHUNG'`, `factory` = lead factory) carrying a BOM whose parts have routes of process steps. `process-stages.ts` maps BOM header paths ("Block > Workshop > Stage", rows 4–7 of sheet `ĐMVT(CHÍNH)` in `bom-mau/BOM_CHUAN.xlsx`, git-ignored) to standard stage codes; defaults live in code and only ADMIN edits are stored (`processStages`). `bom-model.ts` holds the business rules (`BOM_RULES`): lead factory, IO lines and material-supply slips derived from factory transfers, step-based progress. MOs without `moModel` are legacy (one MO per factory) and must keep working.

### Server route

`src/app/api/warehouse/sheet/route.ts` is the only API route. It fetches a public Google Sheet (read-only, xlsx export; ID/sheet name in `warehouse-utils.ts`) and maps fixed columns (data from row 7; columns B, C, D, G, P, Q, R) to `WarehouseStockItem`. `AppContext` calls it and caches the result in localStorage.
