# Batch 3 proposal: Core-first AAC redesign

**Approved 2026-12-07. Written into TASKS.md / API_CONTRACT.md / DB_SCHEMA.md / SPEC.md by X-08.** (Approved in the refined form of `docs/proposals/batch3-plan.md`, which splits S-23 → S-23 + S-27, A-13 → A-13 + A-15, and adds S-28 and X-09; see that file's §4 for the diff.)

Status (historical): **PROPOSAL, not approved.** Nothing here is in `docs/TASKS.md` yet.
Source: client brief "ChatterBee Core-First Final Developer Specification" (December 2026, 8 pages).
Start: after Batch 2 is finished.
Written: 2026-12-06 (orchestrator analysis of the brief against the current `server/` code).

## 1. What the brief asks for (summary)

1. After a communicator profile is picked, the app opens on **Home = a core vocabulary board**, not the category list.
2. Tablet: a 6×5 grid (30 slots).
   - `home_1`: 24 words, 5 category shortcuts and `More →`.
   - `home_2`: 29 words and `← Back`.
   - Phone: 3 columns that scroll, same slot order, with a fixed More/Back control.
3. A word tap adds the word to the sentence. A folder tap opens the folder. Navigation tiles never speak and never add a word. The word "more" and the `More →` navigation tile are different things.
4. A shared shell holds the profile, the menu, the sentence bar, Quick Speak and the active board. The sentence is a profile-scoped list of vocabulary references and survives navigation and rotation.
5. Categories become secondary.
   - The menu opens the full library.
   - Home shortcuts open a category directly.
   - Inside a category, the first two Home rows are pinned on tablet.
   - Categories → More opens more categories only, never `home_2`.
6. Boards are **configuration, not a second library**.
   - Each slot is `{board, slot, type: word|category|nav, itemId|categoryId|target}`.
   - One vocabulary record is reused wherever it appears, so admin edits propagate.
   - New words never move slots, and a missing item leaves an empty slot without shifting its neighbours.
   - Configurations are versioned, cached, work offline and sync.
7. Quick Speak: fixed slots, **Basic 3 / Pro 6**.
   - Only a caregiver can edit: Edit → pick a slot → search the library → replace → save.
   - Slots are stored per communicator profile and synced to linked devices.
   - Slots are never reordered automatically.
8. Preserve everything that exists today: audio and voices, favorites, history, routines, custom vocabulary, subscriptions, offline behaviour and caregiver notifications. Existing profiles must migrate with no data loss.
9. Phase 2 is optional and must not block the release: per-profile grid sizes, progressive reveal, caregiver layout editing, an optional category-first view and extra vocabulary pages.

## 2. Where the work lands

**About 70% of the brief is mobile-app work. The mobile app is not in this repo** (see CLAUDE.md). These parts are mobile-only:

- the Home screen;
- the shell;
- sentence state;
- the tablet and phone layouts;
- pinned rows;
- the Quick Speak edit UI;
- offline cache;
- accessibility.

This repo can deliver the **data, API and admin tooling** those screens need.

### What already exists and can be reused (server)

| Need in the brief | What exists today | Reuse? |
|---|---|---|
| Vocabulary records (label, image, audio, translations) | `dashboard.Item` (parler `word`/`speak`, `image_icon`, `color`) | Yes. Slots point at `Item` ids. |
| Category hierarchy | `dashboard.Category` (`main_category` = parent) | Yes. Category slots point at `Category` ids. |
| Per-communicator copies of defaults | `parent_item` / `parent_category` + resolution in `server/apps/dashboard/utils.py` | Yes. A slot that points at a default item resolves to the communicator's copy, so custom edits survive. |
| Quick Speak content | `dashboard.QuickSpeak` (ordered list, no slots, no plan limit) | Partly. Fixed slots and the 3/6 limit are new. |
| Caching | `ETag`/`304` on the lightweight content API | Yes. Use the same pattern for boards. |
| Caller resolution (communicator, connected caregiver, staff) | `resolve_content_target_user` | Yes. |
| Sync to linked devices | FCM push (`notificaiton` app) | Yes. Add a silent data push. |
| Pro check | `subscription` app | Yes. |
| Visual Routines | `activity` app (probably) | No change. |
| Favorites, History | **Not found anywhere in `server/`.** Probably stored on the device only. | Needs an answer (Q-C4). |

### Gaps (new backend work)

- No board or slot model.
- No fixed Quick Speak slots.
- No 3/6 slot limit.
- No "board updated" sync signal.
- No seed for the 53 core words.

## 3. Proposed tasks (NEW, need approval)

Task ids continue from Batch 2.

### shared (orchestrator / planner)

- **X-08 (planner)** Update `SPEC.md`, `API_CONTRACT.md` and `DB_SCHEMA.md` for Batch 3: board models, board API, Quick Speak slots API, the sync push and the mobile hand-off section. *Depends on: answers to §5.*

### server

- **S-19 Core board models and migration.**
  - New `Board` model: `key` (for example `home_1`), `title`, `version`, `is_default`, `buddy_mode`?
  - New `BoardSlot` model: `board`, `slot` (1–30), `slot_type` (`word`/`category`/`nav`/`empty`), `item` FK (nullable), `category` FK (nullable), `target_board` FK (nullable), with `unique(board, slot)`.
  - Saving a slot bumps `Board.version`.
  - Django admin registration and tests.
- **S-20 Seed command `seed_core_boards`** (idempotent).
  - Finds or creates the 53 core words as default `Item`s in a "Core words" category, then builds `home_1` and `home_2` from the brief's slot maps.
  - Reports any word that has no image or audio.
  - Never overwrites a slot that staff have edited. *Depends on: S-19, Q-C2.*
- **S-21 Board read API (mobile).**
  - Endpoints: `GET /api/communicator/boards/` (all default boards with resolved slots) and `GET /api/communicator/boards/<key>/`.
  - Inputs: `lang`, `communicator_id` for caregivers, and `buddy_mode` as in the existing content API.
  - Slots resolve to the communicator's copies. A deleted or missing item returns `slot_type: "empty"` in the same position.
  - Responses carry `ETag`/`304` and `version`.
  - Additive only: no change to existing endpoints. *Depends on: S-19.*
- **S-22 Board admin API (staff).**
  - Endpoints: `GET/PUT /api/dashboard/admin/boards/<key>/slots/<n>/` to assign an item, a category, a nav target or empty, and `GET /api/dashboard/admin/boards/`.
  - Every change bumps the version. *Depends on: S-19.*
- **S-23 Quick Speak fixed slots.**
  - New `QuickSpeakSlot(communicator, slot 1–6, item | quick_speak)`.
  - Endpoints: `GET /api/communicator/quick-speak-slots/` (communicator or connected caregiver) and `PUT .../<slot>/` (**connected caregiver only**).
  - The slot limit comes from the plan: Basic 3, Pro 6. Slots 4–6 are kept but hidden when Pro lapses, so nothing is lost.
  - A data migration fills the slots from each communicator's current Quick Speak order.
  - The existing `quick_speaks` field in the content API stays as it is. *Depends on: Q-C3.*
- **S-24 Board/slot sync push.** When a communicator's Quick Speak slots change, or a default board version changes, send a silent FCM data push (`{"type": "board_updated", ...}`) to the communicator and all connected caregivers. No inbox row and no spoken alert. *Depends on: S-21, S-23.*

### admin-panel

- **A-13 Core boards page** (`/admin/core-boards`).
  - Shows a 6×5 grid preview of `home_1` and `home_2` with the version.
  - Clicking a slot lets staff search the library and assign an item, a category, a nav target or empty.
  - Word, folder and nav tiles look different. *Depends on: S-22 (codes against the contract).*
- **A-14 Quick Speak defaults** on the existing Quick Speak page: which default items fill slots 1–6 for new profiles. *Depends on: A-08, S-23.*

### mobile (outside this repo, hand-off only)

The orchestrator cannot build these. The list goes to whoever owns the mobile app:

- M-1 Communication shell.
- M-2 Cold launch on Home.
- M-3 Sentence state (profile-scoped, survives navigation and rotation).
- M-4 Tablet grid.
- M-5 Phone 3-column and landscape 6-column layouts.
- M-6 Category flow with pinned core rows, plus Home/Back.
- M-7 Quick Speak edit UI with the 3/6 limit.
- M-8 Offline board cache keyed by `version`, plus the `board_updated` handler.
- M-9 Accessibility: screen-reader names, not colour alone.
- M-10 Migration of existing profiles' favorites, history and routines.
- M-11 The brief's acceptance tests.

### Phase 2 (not in this batch)

Per-profile boards and grid sizes, progressive reveal, caregiver layout editing, a category-first option and more vocabulary pages. The S-19 model leaves room for these: per-profile boards later = `Board.user` FK.

## 4. Rough effort (this repo only, after the questions are answered)

| Part | Estimate |
|---|---|
| server S-19 … S-24 | about 5–7 working days, including tests |
| admin-panel A-13, A-14 | about 3–4 working days |
| planner X-08 and review | about 1–2 days |
| **mobile M-1 … M-11** | **unknown.** Mobile code not reviewed; this is the largest part. |

## 5. Open questions (must be answered before X-08)

- **Q-C1** ~~Who builds the mobile-app part?~~ **Answered 2026-12-06:** we build only `server/` and `admin-panel/`. A separate app developer builds the mobile part. Their hand-off guide is `docs/proposals/mobile-integration-batch3.md` (shared copy: https://claude.ai/artifact/U5FNSavUduRJNvrsEvgA1H). Keep both in sync with `API_CONTRACT.md` once X-08 lands.
- **Q-C2** Do the 53 core words (I, you, it, want, …) already exist as items in the production library with artwork and audio? If not, who supplies the artwork and audio, and in which languages?
- **Q-C3** "Basic 3 / Pro 6 Quick Speak slots, current plan limits": today the backend has **no** Quick Speak limit, and every user sees every Quick Speak. Cutting free users to 3 changes their entitlement. Confirm Basic = 3 and Pro = 6.
- **Q-C4** Where do Favorites and History live today? The backend has neither. If they exist only on the device, the mobile team must keep them through the migration.
- **Q-C5** Buddy mode: do buddy-mode profiles get the same core boards, or separate ones?
- **Q-C6** Phase 1 uses **one default board set for everyone**, with per-communicator item copies still applied. Per-profile board layouts wait for Phase 2. OK?
- **Q-C7** Can a communicator without a connected caregiver edit their own Quick Speak slots, or are the slots read-only for them?
- **Q-C8** Should the client's AAC-specialist validation of the word list happen before seeding (S-20), or can we seed the brief's list now and edit it later from A-13?
