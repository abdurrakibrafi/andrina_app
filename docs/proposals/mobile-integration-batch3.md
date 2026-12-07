# ChatterBee Core-First: mobile integration pipeline

**For:** the ChatterBee mobile app developer
**From:** the backend and admin-panel team
**Version:** 0.7, 2026-12-07
**Live progress tracker:** https://claude.ai/artifact/U5FNSavUduRJNvrsEvgA1H (the shared doc holds task status, test results and question answers; this file holds the API reference and must match the doc's sections 4–7).
**Status:** the backend plan was **approved on 2026-12-07** and the backend tasks are in the queue (Stage 1 has started: "Approved, not started" for every task until the first one is picked up). The endpoints in §5 are **planned, not live yet**; §5 is now the agreed contract (`docs/API_CONTRACT.md` §5.14-§5.17 and §9.6 in the backend repo). Any later change will be sent to you as a new version of this document. Version 0.4 changes two behaviours against 0.3 (`can_edit` for a communicator without a caregiver, and `communicator_id` in the push becoming optional). Version 0.7 changes four against 0.4 (`config_version` is a sum, Quick Speak `version` is in milliseconds, a removed customised copy falls back to the default, seed categories are hidden); see §11.

---

## 1. What is changing

The client's "Core-First AAC" brief (December 2026) changes how the app communicates.

1. After a communicator profile is selected, the app opens on **Home**: a board of core words (I, you, want, go, …). It no longer opens on the category list.
2. A **word** tile adds the word to the sentence bar.
   - A **folder** tile opens a category.
   - A **navigation** tile changes the board. It never speaks and never adds a word.
3. Categories become secondary. They open from the menu or from the shortcut tiles on Home.
4. Quick Speak gets **fixed slots**: Basic 3, Pro 6.
   - A connected caregiver (or staff) changes a slot. A communicator who has **no** caregiver may edit their own slots; a communicator who has a caregiver cannot (v0.4, question 4 in §10).
   - Slots never reorder on their own.
   - Slots sync to linked devices.
5. Everything else stays: audio and voices, favorites, history, visual routines, custom vocabulary, subscriptions, offline use and caregiver notifications.

## 2. Who does what

| Part | Owner |
|---|---|
| Board data, board API, Quick Speak slot API, sync push, seed data | Backend team |
| Board editor and Quick Speak defaults in the super-admin panel | Backend team (admin panel) |
| Every screen, layout, sentence state, offline cache and navigation in the app | **You** (mobile) |

The backend changes are **additive only**. No existing endpoint, field or behaviour changes. App builds already in the stores keep working before and after the backend release.

## 3. The pipeline

Each stage has an entry condition, your work, and an exit condition. Stages 0 and 1 run at the same time: you do not wait for the backend.

```
Stage 0  Read + mock build      (you)        ──┐
Stage 1  Backend on test server (backend)    ──┼──► Stage 2  Integration ──► Stage 3  Acceptance ──► Stage 4  Release
                                               ┘
```

### Stage 0: read, ask, build against mocks (starts now)

- **Entry:** you have this document.
- **Your work:**
  1. Read §4–§8 and send questions back to the backend team.
  2. Build the communication shell, the Home and More boards, the category flow and sentence state (M-1 … M-6 in §8).
  3. Use the example JSON in §5 as local mock data. The full slot maps in §6 give you every tile.
- **Exit:** the app runs on tablet and phone with mock data. "I want pizza" can be built and spoken.

### Stage 1: backend on the test server (backend team)

- **Entry:** the backend plan is approved (done 2026-12-07; the open questions in §10 have assumed answers that the client still needs to confirm).
- **Backend work:** the new models, seed data (53 core words, boards `home_1` and `home_2`), the endpoints in §5, the sync push, and the admin board editor.
- **Exit:** the backend team sends you the test server URL and two test account pairs: one **Basic** communicator + caregiver, and one **Pro** pair where the **caregiver** is Pro and the communicator is not (this exercises the "either is Pro" rule in §5.3). The team confirms that §5 matches what is live. Any difference comes as a new version of this document.

Backend tasks (status mirrors the live tracker):

| Task | What it delivers for you | Status |
|---|---|---|
| S-19 | Board models (`home_1`, `home_2`) | Approved, not started |
| S-24 | Silent `board_updated` push (§5.5) | Approved, not started |
| S-20 | Seed: 53 core words and the two boards (§6) | Approved, not started |
| S-21 | `GET boards/`, `GET boards/<key>/` (§5.1, §5.2) | Approved, not started |
| S-22 | Staff board editor API (admin panel; changes `config_version`) | Approved, not started |
| S-23 | Quick Speak slot model, default template, `GET quick-speak-slots/` (§5.3) | Approved, not started |
| S-27 | `PUT quick-speak-slots/<slot>/` (§5.4) | Approved, not started |
| S-28 | Staff Quick Speak defaults API (admin panel; changes the template non-customised profiles see) | Approved, not started |
| A-13, A-15 | Admin panel: Core Boards page (word / empty, then category / nav slots) | Approved, not started |
| A-14 | Admin panel: default Quick Speak slots panel | Approved, not started |

### Stage 2: integration (you)

- **Entry:** Stage 0 and Stage 1 are both done.
- **Your work:**
  1. Replace the mocks with the real endpoints.
  2. Add the offline cache with `ETag`/`version` (§7.6).
  3. Add Quick Speak slot editing (M-7) and the `board_updated` push handler (M-8).
  4. Report any shape mismatch to the backend team. Do not work around it in the app.
- **Exit:** everything in §5 is used against the test server. No mock data is left.

### Stage 3: acceptance (you, then the client)

- **Entry:** Stage 2 is done.
- **Your work:** run the acceptance checklist in §9 on a real tablet and a real phone, in portrait and landscape, with a screen reader on.
- **Exit:** every item in §9 passes. The client signs off.

### Stage 4: release

1. The backend deploys to production first. This is safe because the changes are additive.
2. The backend team confirms that production matches the test server.
3. You submit the app build to the stores.

---

## 4. Conventions (same as today)

| Topic | Rule |
|---|---|
| Base URL | `https://api.chatterbeeapp.com` (production). The test server URL comes at Stage 1. |
| Auth | `Authorization: Bearer <access JWT>`. Refresh with `POST /api/auth/token/refresh/` as today. |
| Response envelope | `{"success": true, "message": "…", "timestamp": "…", "status_code": 200, "data": {…}}`. Errors: `{"success": false, "message": "…", "status_code": 4xx, "error_code": "PERMISSION_DENIED", "errors": {…}}`. Treat a 401 with a bare `{"detail": "…"}` body as "token expired" too. |
| Language | `?lang=en|es|fr` on every GET. Default `en`. |
| Acting on a communicator | A caregiver adds `?communicator_id=<id>`. A communicator never sends it, or sends their own id. |
| Buddy mode | `?buddy_mode=true|false` (optional). When omitted, the communicator's profile setting is used. The value is **echoed** as `is_buddy_mode` in §5.1 / §5.2 but **does not change the slots** in Phase 1: buddy-mode profiles get the same core boards (v0.4, question 3 in §10). |
| Caching | `GET` responses carry an `ETag` header. Send it back as `If-None-Match`. A `304` with an empty body means "use your cache". |
| Images and audio | Absolute URLs, or `null`. When `speak` is `null`, use device TTS on `word`, as today. |

## 5. New endpoints (planned)

### 5.1 `GET /api/communicator/boards/`: all core boards

Who can call: the communicator, a connected caregiver (with `communicator_id`), or staff.
Query: `lang`, `communicator_id`, `buddy_mode`.
Headers: `ETag` in the response; `If-None-Match` in the request, which can return `304`.

```json
{
  "success": true,
  "message": "Boards retrieved successfully",
  "timestamp": "2026-12-07T10:15:30.123456+00:00",
  "status_code": 200,
  "data": {
    "config_version": 7,
    "updated_at": "2026-12-07T09:00:00.000000+00:00",
    "etag": "\"3f2a9c1b7d4e5f60718293a4b5c6d7e8\"",
    "lang": "en",
    "is_buddy_mode": false,
    "home_board": "home_1",
    "boards": [
      {
        "key": "home_1",
        "title": "Core vocabulary",
        "columns": 6,
        "rows": 5,
        "version": 4,
        "slots": [
          {"slot": 1,  "type": "word", "item": {"id": 501, "word": "I", "color": "#FFF3B0", "image_icon": "https://api.chatterbeeapp.com/media/item_icons/i.png", "speak": null, "order": 0}},
          {"slot": 4,  "type": "word", "item": {"id": 9114, "word": "want", "color": "#D9F2D0", "image_icon": "https://api.chatterbeeapp.com/media/item_icons/want_custom.png", "speak": "https://api.chatterbeeapp.com/media/item_audio/want_en.mp3", "order": 0}},
          {"slot": 7,  "type": "empty"},
          {"slot": 19, "type": "word", "item": {"id": 519, "word": "more", "color": "#DCEBFA", "image_icon": null, "speak": null, "order": 0}},
          {"slot": 26, "type": "category", "category": {"id": 12, "kind": "category", "name": "Food", "color": "#E8DDF7", "image_icon": "https://api.chatterbeeapp.com/media/category_icons/food.png"}},
          {"slot": 29, "type": "nav", "target": "categories", "label": "Categories"},
          {"slot": 30, "type": "nav", "target": "home_2", "label": "More"}
        ]
      },
      {
        "key": "home_2",
        "title": "Vocabulary page 2",
        "columns": 6,
        "rows": 5,
        "version": 3,
        "slots": [
          {"slot": 1,  "type": "word", "item": {"id": 525, "word": "he", "color": "#FFF3B0", "image_icon": null, "speak": null, "order": 0}},
          {"slot": 30, "type": "nav", "target": "back", "label": "Back"}
        ]
      }
    ]
  }
}
```

*(The example shows only a few slots per board. The real response always returns slots 1–30 for each board, in slot order. Slot 4 shows a resolved **user copy**: id 9114 is this communicator's customised copy of the default word 504, so the id, image and audio are the copy's.)*

Top-level fields (v0.4 clarifications):

| Field | Meaning |
|---|---|
| `config_version` | (v0.7) The **sum** of the `version` values of all boards (in the example `home_1` is 4 and `home_2` is 3, so `config_version` is 7). Board versions only increase, so the sum only increases, and an edit to **any** board changes it. Compare `config_version` with your cache. (v0.4 said "the highest version"; that missed an edit to one board when another board already had a higher version.) |
| `home_board` | The key of the board to open on launch. |
| `is_buddy_mode` | Echo of the resolved buddy-mode value. It does not change the slots in Phase 1 (§4). |
| `etag` | Same value as the `ETag` header. It changes when a word or category in a slot is edited, when a slot on any board changes, and when staff switch a board on or off (v0.7). |

Slot types:

| `type` | Payload | On tap |
|---|---|---|
| `word` | `item`: the same shape as items in `categories/<id>/items/`, that is `{id, word, color, image_icon, speak, order}` (`order` added in v0.4 for an exact match; ignore it on boards) | Add the word to the sentence (§7.2). |
| `category` | `category`, with `kind` = `category` or `sub_category` | Open the folder. Call `categories/<id>/items/` for `kind: category`, or `sub-categories/<id>/items/` for `kind: sub_category`. |
| `nav` | `target`: `home_2`, `home_1`, `back` or `categories` | Change the board or screen only. |
| `empty` | — | Draw an empty, disabled cell. **Never** shift neighbouring tiles into it. |

Notes:

- `item.id` is the id to use with `content/pressed/`, exactly as today. When the communicator has a customised copy of a word, the id, label, image and audio are the copy's. The server resolves this.
- (v0.7) If the communicator's customised copy of a word or a category is deleted or switched off, the slot shows the **default** word or category again (the same as the existing category screens and search). The `id` then changes back to the default id.
- A default word that staff delete or switch off in the library comes back as `empty` in the same slot.
- (v0.7) A `category` tile can point at a category that is **hidden** from the Categories list (for example "Things" or "Places" when the seed had to create them). It still shows on the board, and `categories/<id>/items/` opens it as usual. Do not expect every board category to be in `GET categories/`.
- New words added to the library never move existing slots.
- The response is the same for every device. Columns and rows describe the tablet grid. The phone layout is yours to compute from slot order (§7.4).

Errors (Envelope A): 401, 403 (caregiver not connected to `communicator_id`), 400 (caregiver without a connection and no `communicator_id`), 404 (`communicator_id` not found, staff only).

### 5.2 `GET /api/communicator/boards/<key>/`: one board

The same as §5.1 for one board. `data` is one board object plus `config_version`, `updated_at`, `etag`, `lang` and `is_buddy_mode`. Use it if you want to refresh a single board. Unknown or inactive key → 404 `RESOURCE_NOT_FOUND` with `"message": "Board not found"`.

### 5.3 `GET /api/communicator/quick-speak-slots/`: Quick Speak slots

Who can call: the communicator, a connected caregiver (`communicator_id`), or staff. Query: `lang`, `communicator_id`. `ETag` / `304` work as in §5.1.

```json
{
  "success": true,
  "message": "Quick Speak slots retrieved successfully",
  "timestamp": "2026-12-07T10:15:30.123456+00:00",
  "status_code": 200,
  "data": {
    "communicator_id": 57,
    "is_pro": false,
    "max_slots": 3,
    "locked_slots": 3,
    "can_edit": false,
    "version": 1765102530123,
    "etag": "\"9ab1c2d3e4f5061728394a5b6c7d8e9f\"",
    "slots": [
      {"slot": 1, "type": "item", "item": {"id": 519, "word": "more", "color": "#DCEBFA", "image_icon": null, "speak": null, "order": 0}},
      {"slot": 2, "type": "quick_speak", "quick_speak": {"id": 3, "word": "help", "color": "#D9F2D0", "image_icon": null, "speak": "https://api.chatterbeeapp.com/media/quick_speak_audio/help_en.mp3", "order": 1}},
      {"slot": 3, "type": "empty"}
    ]
  }
}
```

| Field | Meaning |
|---|---|
| `is_pro` | (v0.4) `true` when the **communicator** is Pro **or any connected caregiver** is Pro. The caregiver is often the payer, so both devices get the same `max_slots`. |
| `max_slots` | The number of slots to draw: 3 for Basic, 6 for Pro. `slots` always has exactly `max_slots` entries. |
| `locked_slots` | `6 - max_slots`. You may show these as locked "Pro" placeholders, or hide them. When Pro lapses, slots 4–6 are kept on the server and come back on renewal. |
| `can_edit` | `true` when the caller may edit: staff, a connected caregiver, **or a communicator who has no caregiver** (v0.4). A communicator who has at least one connected caregiver gets `false`. Show the **Edit** button only when this is `true`. |
| `version` | (v0.7) An integer that only grows: the unix time in **milliseconds** of the newest slot change, for example `1765102530123` (v0.4 said seconds). It needs a 64-bit integer (`Long` / `Int64`; fine as a JavaScript `number`). Treat it as "newer than my cache", never as a counter. |
| `type` | `item` (a library word), `quick_speak` (an existing Quick Speak phrase) or `empty`. Item and quick-speak objects have the same shape as in `categories/` (`order` included). |

Where the slots come from (server side, nothing for you to do): a profile that was never customised shows the staff-managed default slots; once a slot is edited (§5.4) the profile has its own set.

(v0.7) If the communicator's customised copy of a word or Quick Speak phrase in a slot is deleted or switched off, the slot shows the **default** again (the `id` changes back to the default id), the same rule as the boards in §5.1. A slot is `empty` only when the default itself is missing, deleted or switched off.

On tap, a Quick Speak slot follows the **existing** Quick Speak behaviour: instant speech or sentence building, depending on `speech_mode` in the profile. Report taps with `content/pressed/`, using `content_type` `"item"` or `"quickspeak"` to match the slot type.

The existing `quick_speaks` / `quickspeaks` arrays in `GET /api/communicator/categories/` **stay unchanged** for older app builds. New builds use this endpoint instead.

### 5.4 `PUT /api/communicator/quick-speak-slots/<slot>/`: replace one slot (editors only)

Who can call (v0.4): staff, a connected caregiver, or a communicator who has no caregiver, the same rule as `can_edit` in §5.3.
Query: `communicator_id` (required for a caregiver). Body: exactly one of the following.

```json
{"item_id": 101}
{"quick_speak_id": 3}
{"clear": true}
```

Success 200: `message` is `"Quick Speak slot updated successfully"` and `data` is the full slots object from §5.3, with a new `version`.

Errors (Envelope A):

| Status | `error_code` | When |
|---|---|---|
| 400 | `VALIDATION_ERROR` | None or more than one of `item_id` / `quick_speak_id` / `clear` (`errors.non_field_errors`); `slot` not 1–6 (`errors.slot`) |
| 403 | `PERMISSION_DENIED` | The caller may not edit: a communicator who has a caregiver, or a caregiver who is not connected to `communicator_id`. `message` is `"Only a connected caregiver can edit Quick Speak slots."` This check runs before the body is validated. |
| 403 | `PERMISSION_DENIED` | `slot` > `max_slots`. `data` is `{"requires_subscription": true, "is_pro": false, "feature": "quick_speak_slots"}` (same paywall shape as custom image upload) |
| 404 | `RESOURCE_NOT_FOUND` | The item or Quick Speak is not on this communicator's board: it must be a default row or a row owned by the communicator, active and not deleted. That is exactly the set `GET /api/communicator/search/` returns for that communicator, so anything picked from the search results is valid. `message` is `"Item is not on this communicator's board"` or `"Quick Speak is not on this communicator's board"`. |

Note (v0.4): the first edit of a never-customised profile copies the default slots into the profile and then applies your change, so the other slots keep what the user was already seeing. This is invisible to the app; just redraw from the response.

How the caregiver edit flow uses the API:

1. Tap **Edit**.
2. Pick a slot.
3. Search the library with the existing `GET /api/communicator/search/?q=…&communicator_id=…`.
4. Pick a result.
5. Send `PUT …/quick-speak-slots/<slot>/`.
6. Redraw from the response.

### 5.5 Sync push: `board_updated` (data-only FCM)

The server sends this push in three cases (v0.4):

- an editor changes one profile's Quick Speak slots (§5.4): **immediately**, to the communicator and all of their connected caregivers, with `communicator_id`;
- staff change a board slot in the admin panel: to **all users**, without `communicator_id`. The board version changes at once, but the push is **coalesced**: at most one push per minute while staff keep editing, so it can arrive up to about 60 s after the change;
- staff change the **default** Quick Speak slots: to all users, scope `quick_speak_slots`, without `communicator_id`, coalesced the same way. Only never-customised profiles see a difference after the refetch.

Payloads:

```json
{"data": {"type": "board_updated", "scope": "quick_speak_slots", "communicator_id": "57", "version": "1765102530123"}}
{"data": {"type": "board_updated", "scope": "boards", "version": "8"}}
{"data": {"type": "board_updated", "scope": "quick_speak_slots", "version": "1765103000000"}}
```

- `scope` is `quick_speak_slots` or `boards`. FCM data values are always strings.
- `communicator_id` is **optional** (v0.4): present only for a per-profile Quick Speak edit. When it is absent, refetch for the profile(s) you have cached.
- `version` is the new `config_version` for `boards` (the sum of all board versions, v0.7) or the new slot `version` for `quick_speak_slots` (unix milliseconds, v0.7). Parse it as a 64-bit integer. Ignore the push if it is not newer than your cache.
- (v0.7) Staff switching a whole board on or off also sends a `boards` push.
- The push is **silent**: no `notification` block, no inbox row, and it must **never be spoken**. Background delivery details (v0.4): Android priority `high`; APNs headers `apns-push-type: background`, `apns-priority: 5`, and `content-available: 1` in `aps`. Handle it in your background/data message handler, not the alert handler.
- On receipt, refetch §5.3 (for `quick_speak_slots`) or §5.1 (for `boards`) with `If-None-Match`.
- Device tokens are registered with the existing FCM token endpoints, as today. Users who turned push off in their notification preferences do not get this push; they refresh on the next launch.
- Please confirm: do the **current store builds** ignore a data-only push with an unknown `type`? The backend will not make its first production board edit until this is confirmed.

## 6. Default slot maps (use these for your mocks)

Slots read left to right, top to bottom. Tablet: 6 columns × 5 rows.

### `home_1`: Home

| | col 1 | col 2 | col 3 | col 4 | col 5 | col 6 |
|---|---|---|---|---|---|---|
| row 1 | 1 I | 2 you | 3 it | 4 want | 5 go | 6 stop |
| row 2 | 7 we | 8 they | 9 that | 10 like | 11 need | 12 help |
| row 3 | 13 yes | 14 no | 15 not | 16 can | 17 do | 18 have |
| row 4 | 19 more | 20 all done | 21 what | 22 where | 23 get | 24 look |
| row 5 | 25 **People** (category) | 26 **Food** (category) | 27 **Things** (category) | 28 **Places** (category) | 29 **Categories** (nav → library) | 30 **More →** (nav → `home_2`) |

### `home_2`: More (vocabulary page 2)

| | col 1 | col 2 | col 3 | col 4 | col 5 | col 6 |
|---|---|---|---|---|---|---|
| row 1 | 1 he | 2 she | 3 this | 4 is | 5 will | 6 come |
| row 2 | 7 my | 8 your | 9 and | 10 but | 11 make | 12 play |
| row 3 | 13 who | 14 when | 15 why | 16 how | 17 because | 18 with |
| row 4 | 19 in | 20 on | 21 under | 22 here | 23 there | 24 again |
| row 5 | 25 big | 26 little | 27 good | 28 bad | 29 now | 30 **← Back** (nav → back) |

Totals: 53 words, 4 category shortcuts, the Categories library tile, and 2 navigation tiles (More →, ← Back).

- Slot 19 on `home_1` is the **word** "more": it adds "more" to the sentence.
- Slot 30 on `home_1` is the **navigation** tile "More →": it only switches the board.

The two must look different (§7.7). Staff can change any slot later from the admin panel, so always render from the API, never from these hard-coded maps.

Seed notes (v0.7): the 53 words are default library items that live in a default root category named **"Core Words"**; the shortcut tiles People / Food / Things / Places are default root categories matched by their English name. "Core Words", and "Things" / "Places" when the seed has to create them, are created **hidden** (question 7 in §10, answered): they do **not** appear in `GET /api/communicator/categories/` on any build, but the board tiles and words still work, and `categories/<id>/items/` opens a hidden category from its board tile. People and Food are expected to exist already. The core words can still show up in `search/` results, with `category_name` "Core Words". Words whose artwork or audio is still missing come back with `image_icon` / `speak` `null` until staff upload them.

## 7. App behaviour rules

### 7.1 Communication shell

One screen holds, from top to bottom:

1. the bee logo and the profile switcher;
2. the sentence bar with Speak, Delete, Clear and Save;
3. Quick Speak;
4. the **active board**.

Switching boards swaps only the active board. Visual Routines appear in the menu only.

### 7.2 Sentence state

- Store the sentence as an ordered list of references: `[{"type": "item", "id": 501}, {"type": "item", "id": 504}, …]`, plus the label and audio needed to draw and speak it.
- Scope it **per communicator profile**.
- Keep it across board changes, Home, Back, Categories, rotation and app backgrounding.
- Clear it only on **Clear**, or on a profile switch.
- **Delete** removes the last entry.
- **Speak** speaks the sentence and calls `POST /api/communicator/sentence/pressed/` with `{"sentence": "I want pizza"}`, as today.
- A word tap calls `content/pressed/` as today (2 s debounce on the server).

### 7.3 Navigation

| Action | Result |
|---|---|
| Cold launch, after a profile is selected | `home_1` (from `home_board`). **Not** Categories. |
| `nav` → `home_2` | Push `home_2`. |
| `nav` → `back` | Pop to the previous board. |
| `nav` → `categories` | Open the Categories library screen. |
| Menu **Home** | Clear the board stack and show `home_1`. The sentence is kept. |
| Menu **Categories** | Open the Categories library screen. |
| `category` tile | Open that category. |
| Word tap anywhere | Add to the sentence. **No automatic return** to Home. |

### 7.4 Layouts

- **Tablet:** a 6 × 5 grid, as in §6.
- **Phone portrait:** 3 columns in slot order (slots 1, 2, 3 in row 1; slots 4, 5, 6 in row 2; …).
  - The vocabulary scrolls.
  - The sentence bar and Quick Speak stay fixed at the top.
  - The slot-30 navigation tile (More → / ← Back) is a **persistent control** below the grid instead of a scrolling cell.
  - Use a collapsible menu.
- **Phone landscape:** 6 columns, if tiles stay comfortably large.
- Keep slot order identical within each layout across relaunch and sync. Never compact around `empty` slots.

### 7.5 Category screens

- A category shows its items and sub-categories from the existing endpoints, plus Home and Back controls.
- **Tablet:** pin `home_1` slots 1–12 (the first two rows) above the category's items, in the same column positions.
- **Phone:** keep a fixed control that returns to the core board. A compact pinned row is optional; test it.
- On the Categories library screen, **More** pages through more categories only. It never opens `home_2`.

### 7.6 Cache and offline

- Cache the §5.1 and §5.3 responses per `(communicator_id, lang, buddy_mode)`, together with their `ETag`.
- On launch:
  1. Draw from the cache immediately.
  2. Refetch with `If-None-Match`.
  3. Replace the cache only on a `200`.
- Offline: everything works from the cache. Speech uses cached audio or device TTS.
- Quick Speak edits need a connection. Show a clear message when offline; do not queue the edit.
- On a `board_updated` push, or when the connection returns, refetch as above.

### 7.7 Accessibility and visuals

- Word, folder and navigation tiles must look different. **Do not rely on colour alone**: for example, give folders a tab or corner mark and give navigation an arrow icon.
- Every tile needs a screen-reader name. Suggested names: "want, word"; "Food, folder"; "More, next page".
- Keep large touch targets, with a minimum of about 44 × 44 pt on phone.
- Use the `color` from the API. The pastel colours in the mockups are examples only.

### 7.8 Data the app must keep through the update

Keep these exactly as they are today:

- favorites, history and visual routines;
- custom vocabulary and voice settings;
- the Quick Speak behaviour;
- the speech mode.

If favorites or history are stored on the device, the app update must not wipe them.

## 8. Mobile task list

| ID | Task | API used |
|---|---|---|
| M-1 | Communication shell (§7.1) | `GET /api/communicator/profile/` |
| M-2 | Cold launch on Home; board rendering for `word`, `category`, `nav` and `empty` | §5.1 |
| M-3 | Profile-scoped sentence state with Speak, Delete, Clear and Save (§7.2) | `content/pressed/`, `sentence/pressed/` |
| M-4 | Tablet 6 × 5 grid | §5.1 |
| M-5 | Phone 3-column portrait and 6-column landscape layouts, plus the persistent More/Back control (§7.4) | §5.1 |
| M-6 | Category flow: library screen, folder screens, pinned core rows, Home/Back (§7.5) | `categories/`, `categories/<id>/items/`, `sub-categories/<id>/items/` |
| M-7 | Quick Speak fixed slots: display, Basic/Pro limit, caregiver edit flow (§5.3, §5.4) | §5.3, §5.4, `search/` |
| M-8 | Offline cache, `ETag` and the `board_updated` push handler (§7.6, §5.5) | §5.1, §5.3, FCM |
| M-9 | Accessibility: screen-reader names, distinct tile types, touch targets (§7.7) | — |
| M-10 | Keep local data through the update (§7.8) | — |
| M-11 | Run the acceptance checklist (§9) | all |

## 9. Acceptance checklist

| # | Test | Pass when |
|---|---|---|
| 1 | Cold launch | Home core words appear, not Categories. Tapping a word adds it at once. |
| 2 | Build "I want pizza" | Tap I → want → Food → pizza → Speak. The sentence is "I want pizza". The Food tile did not add "Food". |
| 3 | Sentence survives navigation | Build a sentence, then go to More, Back, Home and Categories, and rotate the device. The sentence is unchanged. |
| 4 | more vs More → | The word "more" adds "more". "More →" only changes the board and says nothing. |
| 5 | Reachability | All 58 content and shortcut slots and both navigation tiles can be reached on tablet, phone portrait and phone landscape. |
| 6 | Stable slots | Slot positions are identical after relaunch, after staff add a new word to the library, and on a second device. |
| 7 | Quick Speak limits | A Basic communicator shows 3 slots and a Pro communicator shows 6. Slots 4–6 return after Pro is renewed. |
| 8 | Editor rule | A communicator **who has a caregiver** sees no Edit button and the API returns 403 on `PUT`. A communicator **with no caregiver** sees Edit and can change their own slots (v0.4). A caregiver edits a slot, and the communicator's device updates within seconds, through the push. |
| 9 | Linked devices | A Quick Speak edit appears on every logged-in device of that communicator and its caregivers. |
| 10 | Offline | In airplane mode, Home, More, cached categories, Quick Speak and speech all work. |
| 11 | Accessibility | Screen reader names on every tile; tile types are distinguishable without colour. |
| 12 | Regression | Audio and voices, favorites, history, routines, custom words, subscriptions (purchase and restore) and caregiver notifications all work as before. |
| 13 | Old app build | An app build from before this release still works against the new backend. |

## 10. Open questions that may change this document

The backend plan was approved on 2026-12-07 with an **assumed answer** for each question, so work starts now. The client still needs to confirm them; a different answer may change §5 or §6 and you will get a new version of this document. (Backend question ids in brackets.)

| # | Question | Assumed answer (2026-12-07, to be confirmed) | What changes for you if the answer differs |
|---|---|---|---|
| 1 (Q-C2) | Do the 53 core words already exist in the library with artwork and audio? | They may be missing. The seed reuses existing words and creates the rest with the English word only; missing artwork and audio come back as `null` until staff upload them (use device TTS, as today). | Nothing in the API. |
| 2 (Q-C3) | Is Basic = 3 Quick Speak slots confirmed? Today free users see every Quick Speak. | Yes: Basic 3, Pro 6, only on the new slots endpoint (§5.3). The old `quick_speaks` arrays stay unlimited. Slots 4–6 are kept when Pro lapses. | Only the numbers in `max_slots` / `locked_slots`. |
| 3 (Q-C5) | Do buddy-mode profiles use the same core boards, or separate ones? | The same boards. `buddy_mode` is echoed as `is_buddy_mode` and does not change the slots. | Separate boards would arrive through the same §5.1 response; no new endpoint. |
| 4 (Q-C7) | Can a communicator who has no caregiver edit their own Quick Speak slots? | **Yes.** A communicator with a caregiver cannot. `can_edit` tells you which button to show (§5.3, §5.4). | "Never" = `can_edit` is `false` for every communicator; the rest is unchanged. |
| 5 (Q-C4) | Where are favorites and history stored today: on the device only, or elsewhere? | On the device. No backend work in this batch (§7.8). | A server store would be new endpoints in a later version. |
| 6 (Q-C9, new) | Whose Pro status sets `max_slots`: the communicator's, or also a connected caregiver's? | **Either**: the communicator is Pro or any connected caregiver is Pro (§5.3 `is_pro`). Both devices get the same `max_slots`. | "Communicator only" = `is_pro` / `max_slots` follow the communicator alone. |
| 7 (Q-C10) | May the seed create visible default categories ("Core Words", People, Food, Things, Places) when they do not exist? | **Answered 2026-12-07 (v0.7): hidden.** "Core Words" and any newly created "Things" / "Places" are hidden from `GET /api/communicator/categories/`; board tiles and words still resolve, and `categories/<id>/items/` opens a hidden board category (§5.1 notes, §6 seed notes). | Answered. |
| 8 (Q-C11, new) | Board titles: English only, or translated (`es`, `fr`)? | English only in Phase 1 (`title` does not follow `lang`). Show tiles, not titles. | Translated titles would arrive in the same `title` field, following `lang`. |

## 11. Change log

| Version | Date | Change |
|---|---|---|
| 0.7 | 2026-12-07 | Four contract changes from the backend code review, approved 2026-12-07. **Behaviour changes:** (1) §5.1 / §5.2 `config_version` is the **sum** of all board versions, not the highest (an edit to one board was missed when another board had a higher version); the `etag` also changes when a board is switched on or off; §5.5 `boards` push `version` carries the sum, and switching a board on or off also sends it. (2) §5.3 / §5.4 / §5.5 Quick Speak `version` is unix **milliseconds**, not seconds (parse as a 64-bit integer). (3) §5.1 a deleted or switched-off customised copy of a word **or** category falls back to the default word / category instead of `empty`; §5.3 the same for a word or Quick Speak phrase in a Quick Speak slot. (4) §10 question 7 answered **hidden**: "Core Words" and newly created "Things" / "Places" are hidden from `categories/`; board tiles still resolve and `categories/<id>/items/` opens them (§5.1 notes, §6 seed notes). All endpoints are still not live, so no shipped build is affected. Versions 0.5 and 0.6 were status and answer updates made in the shared doc only; this repo copy goes from 0.4 to 0.7. |
| 0.4 | 2026-12-07 | Backend plan approved; §5 is now the agreed contract (backend `API_CONTRACT.md` §5.14-§5.17, §9.6). Backend task table added to Stage 1 (S-19..S-24, S-27, S-28, A-13..A-15, all "Approved, not started"); Stage 1 exit now hands over two account pairs (Basic; Pro with the caregiver Pro). **Behaviour changes:** §5.3 / §5.4 `can_edit` and `PUT` also allow a communicator who has no caregiver (question 4); §5.5 `communicator_id` is optional (present only for a per-profile Quick Speak edit). **Clarifications:** §5.1 item payload includes `order` and shows a resolved user copy; `config_version` = highest board version; `buddy_mode` echoed only; `etag` also changes on word edits; §5.2 `data` fields and 404 message; §5.3 `is_pro` = communicator or any connected caregiver Pro, `version` is unix seconds; §5.4 403 message text, 404 rule (defaults or the communicator's own rows, same set as `search/`), copy-on-write note; §5.5 three push cases, coalesced broadcasts (up to about 60 s), default-template edits, APNs/Android background headers, request to confirm current builds ignore the new push type; §6 seed notes ("Core Words", categories matched by English name); §9 #8 editor rule; §10 questions 1–5 marked with assumed answers, new questions 6–8 (whose Pro, visible seed categories, English-only titles). Nothing from 0.3 was removed. |
| 0.3 | 2026-12-06 | Status check in the shared doc: no Batch 3 task had started; the previous backend batch and its pre-deploy fixes were finished. No API change. |
| 0.2 | 2026-12-06 | Progress tracker added to the shared doc (status per stage, backend task, M task, test and open question). No API change. |
| 0.1 | 2026-12-06 | First draft, before backend work starts |
