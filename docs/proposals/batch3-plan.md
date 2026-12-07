# Batch 3 plan: Core-first AAC redesign (PROPOSAL)

**Approved 2026-12-07. Written into TASKS.md / API_CONTRACT.md / DB_SCHEMA.md / SPEC.md by X-08.** (The text below is the proposal as approved; the four docs are now the source of truth. Section references in the docs: API_CONTRACT §5.14-§5.17 = this file's §2.1-§2.4, §6.3.1-§6.3.5 = §2.5-§2.9, §9.6 = §2.10, §11.2 = §2.12, §12.3 = §2.11; DB_SCHEMA §4.5-§4.7 = §2.B.)

Status (historical): **PROPOSAL, not approved.** Nothing here is in `docs/TASKS.md`, `docs/API_CONTRACT.md`, `docs/DB_SCHEMA.md` or `docs/SPEC.md` yet. The planner writes those four files only after the user approves this document (that write is X-08).
Source: `docs/proposals/batch3-core-first.md` (the orchestrator's analysis of the client brief) and `docs/proposals/mobile-integration-batch3.md` (the hand-off doc the mobile developer already has, version 0.2).
Written: 2026-12-07 (planner, task X-08, after reading `server/apps/communicatior/`, `server/apps/dashboard/`, `server/apps/subscription/`, `server/apps/notificaiton/`, `server/config/urls.py`, `admin-panel/src/components/lib/api.js` and the Quick Speak admin page). Line numbers were read on 2026-12-07.
Scope: `server/` and `admin-panel/` only. Mobile tasks M-1..M-11 stay in the hand-off doc.

Contents:
1. Task blocks (TASKS.md format), run order and dependency graph
2. Draft `API_CONTRACT.md` additions and draft `DB_SCHEMA.md` additions
3. Assumptions for the unanswered questions (Q-C2..Q-C9), all "ASSUMED, needs user answer"
4. Diff for approval (NEW / CHANGED / REMOVED tasks vs. `batch3-core-first.md`)
5. Hand-off doc: every difference between this plan and `mobile-integration-batch3.md` v0.2
6. Summary

---

## 0. Design decisions that shape every task

| # | Decision | Why |
|---|---|---|
| D-C1 | New models `Board`, `BoardSlot`, `QuickSpeakSlot` live in **`server/apps/dashboard/models.py`** (tables `boards`, `board_slots`, `quick_speak_slots`), migrations `dashboard/0002`..`0004`. Mobile read views go in **`server/apps/communicatior/`**, staff views in **`server/apps/dashboard/`**. | `communicatior` has no models and no migrations (`server/apps/communicatior/models.py:1-3`, `migrations/__init__.py` only). `Category`/`Item`/`QuickSpeak` are in `dashboard` (`server/apps/dashboard/models.py:5-191`), and every staff content API already lives under `/api/dashboard/admin/*` (`server/apps/dashboard/urls.py:19-42`). |
| D-C2 | Slots reference **default** `Item`/`Category` rows (`user IS NULL`). At read time a slot resolves to the communicator's copy (`parent_item` / `parent_category`) when one exists, exactly as the content API does (`server/apps/dashboard/utils.py:185-210`). Deleted or inactive rows resolve to `type: "empty"` in the same position. | Brief §6: one vocabulary record reused everywhere; admin edits propagate; custom copies survive. |
| D-C3 | One default board set for everyone (Q-C6). No `Board.user` column in Phase 1; Phase 2 adds a nullable `user` FK plus `unique(user, key)` in a later migration. | Smallest schema that satisfies the brief. |
| D-C4 | `Board.version` bumps on every staff slot save. The `board_updated` broadcast push is **coalesced** (one push at most every `BOARD_SYNC_PUSH_DELAY_SECONDS`, default 60) so ten slot edits send one push. Per-communicator Quick Speak pushes go out immediately. | Avoids a "draft/publish" state machine and still avoids a push storm while staff edit a board. |
| D-C5 | **Quick Speak defaults use the `user IS NULL` pattern**: `QuickSpeakSlot.communicator IS NULL` rows are the staff-managed default template (A-14). A communicator with no slot rows follows the template; the first edit copies the template into the communicator's rows (copy-on-write) and then applies the change. | Mirrors how `QuickSpeak`, `Category` and `Item` already treat `user=NULL` (SPEC §6 rule 2). Lets staff change defaults later without touching customised profiles. |
| D-C6 | Quick Speak `version` is `int(max(updated_at).timestamp())` over the resolved slot rows (0 when there are none). | Monotonic integer with no extra model; the app only compares "newer than cache". |
| D-C7 | The Pro check for Quick Speak slots is **per communicator**: `is_pro = communicator.is_pro or any active connected caregiver.is_pro`. | The existing paywall checks the caller (`server/apps/communicatior/views.py:628`), but the caregiver is often the payer (`SubscriptionPlan.max_profiles`, `server/apps/subscription/models.py:16`). Both devices must agree on `max_slots`. **ASSUMED (new Q-C9).** |
| D-C8 | Silent sync push = a new Celery task that sends an FCM **data-only** message (no `notification` block, APNs `content-available: 1`, `apns-push-type: background`) and never creates a `Notification` row. | `send_push_notification` (`server/apps/notificaiton/tasks.py:105-241`) always needs a `Notification` row and always builds an alert (`:168-195`), so it cannot be reused for a silent push. |
| D-C9 | New settings, all in `server/config/settings/base.py` with env defaults: `QUICK_SPEAK_SLOTS_BASIC=3`, `QUICK_SPEAK_SLOTS_PRO=6`, `BOARD_SYNC_PUSH_DELAY_SECONDS=60`. | Same pattern as Batch 1 and 2 settings; tests need no env vars. |
| D-C10 | Tests: `python manage.py test` on in-memory SQLite (`server/config/settings/development.py`), Celery eager, `firebase_admin.messaging.send_each_for_multicast` mocked, `NotificationService` untouched. Partial unique constraints (`UniqueConstraint(condition=...)`) are supported on SQLite and PostgreSQL. | Same test rules as Batch 1 and 2. |

---

## 1. Task blocks (TASKS.md format)

### Run order (two dev agents start together)

- **backend-dev** (one task at a time): **S-19, S-24, S-20, S-21, S-22, S-23, S-27, S-28.**
  S-24 runs second on purpose: it is self-contained (task + helper, no board dependency), so S-22, S-27 and S-28 can call the helper instead of being patched later.
- **dashboard-dev** (one task at a time): **A-13, A-15, A-14.** All three code against the contract in §2 (CLAUDE.md Phase 1.4); none waits for the backend.
- **orchestrator / planner**: X-08 after approval (docs), X-09 after S-23, S-24 and S-27 (env example, deploy checklist).

```
S-19 ──┬── S-20
       ├── S-21
       ├── S-22 ──── (uses S-24 helper)
       ├── S-23 ──── S-27 ──── S-28
       └── S-24
A-13 ──── A-15            A-14 (contract: S-28)
```

Batch header for TASKS.md (same wording as Batch 2):

> ### Batch 3: Core-first AAC redesign (server + admin panel) (approved YYYY-MM-DD)
> Run order (backend-dev, one task at a time): **S-19, S-24, S-20, S-21, S-22, S-23, S-27, S-28.** Run order (dashboard-dev): **A-13, A-15, A-14.**
> The mobile app is live and the mobile developer builds against `docs/proposals/mobile-integration-batch3.md`: every change is additive; existing endpoints, fields and behaviour do not change. Same test rules as Batch 2: `python manage.py test` on in-memory SQLite, Celery eager, mock Firebase (`firebase_admin.messaging.send_each_for_multicast`), Mailgun and RevenueCat. Every new setting goes in `server/config/settings/base.py` with an env default. Migrations in this batch: S-19 (`dashboard/0002_board_boardslot`), S-23 (`dashboard/0003_quickspeakslot`, `dashboard/0004_seed_quick_speak_slots`, data). No new dependencies.

### server

- [ ] S-19 (server) Core board models `Board` and `BoardSlot` with migration and Django admin — depends on: —
  - Goal: the data model for the Home / More core boards: a board is configuration, not a second library. Slots point at default `Item` / `Category` rows or at a navigation target. Saving a slot bumps the board version.
  - Endpoints: none (models only).
  - Files:
    - `server/apps/dashboard/models.py` (append after `Item`, `:130-191`; reuse the `User` import at `:2`);
    - new `server/apps/dashboard/migrations/0002_board_boardslot.py`;
    - `server/apps/dashboard/admin.py` (register after `ItemAdmin`, `:537-680`: `BoardAdmin` with a `BoardSlot` tabular inline, `raw_id_fields` for `item` / `category`);
    - `server/apps/dashboard/tests.py`.
  - Acceptance:
    - `Board`: `key` SlugField(50, unique), `title` CharField(255), `columns` PositiveSmallIntegerField(default 6), `rows` PositiveSmallIntegerField(default 5), `version` PositiveIntegerField(default 1), `order` IntegerField(default 0), `is_active` BooleanField(default True), `created_at`, `updated_at`. `db_table = 'boards'`, `ordering = ['order', 'id']`. Property `slot_count = columns * rows`. Method `bump_version()` does `F('version') + 1` and refreshes `version` and `updated_at`.
    - `BoardSlot`: `board` FK CASCADE `related_name='slots'`; `slot` PositiveSmallIntegerField; `slot_type` CharField(10) choices `word` / `category` / `nav` / `empty`, default `empty`; `item` FK `Item` SET_NULL null blank `related_name='board_slots'`; `category` FK `Category` SET_NULL null blank `related_name='board_slots'`; `nav_target` CharField(50) blank default `''`; `label` CharField(100) blank default `''`; `staff_edited_at` DateTimeField null blank; `created_at`, `updated_at`. `db_table = 'board_slots'`, `ordering = ['board', 'slot']`, `UniqueConstraint(fields=['board', 'slot'], name='uniq_board_slot')`.
    - `BoardSlot.clean()` enforces: `1 <= slot <= board.slot_count`; `word` needs `item` (and `item.user is None`), `category` needs `category` (`category.user is None`), `nav` needs `nav_target` in {`back`, `categories`} or an existing `Board.key`; `empty` has none of them. `save()` calls `full_clean()` on the type/reference fields (not on translations) so the admin and the seed command get the same validation.
    - Nothing else changes. No existing table is touched.
  - Tests: create both boards and a slot of each type; `unique(board, slot)` raises `IntegrityError`; invalid combinations raise `ValidationError`; `bump_version()` increments by 1; Django admin changelist for `Board` renders for a superuser (`/admin/dashboard/board/`).
  - Mobile compat: none (no endpoint change).
  - Migration: yes, `dashboard/0002_board_boardslot` (two new tables, additive). New dependency: no.

- [ ] S-24 (server) Silent `board_updated` sync push: Celery task and helper — depends on: —
  - Goal: a data-only FCM push that tells the app to refetch boards or Quick Speak slots. No `Notification` row, no alert, never spoken. Writers in S-22, S-27 and S-28 call one helper.
  - Endpoints: none.
  - Files:
    - `server/apps/notificaiton/tasks.py` (new task after `send_push_notification`, `:105-241`; reuse the token selection at `:141-156` and `_handle_failed_tokens` at `:328`);
    - new `server/apps/notificaiton/services/sync_push.py` (helper `notify_board_updated(scope, communicator_id=None, version=None, user_ids=None)`);
    - `server/config/settings/base.py` (new setting `BOARD_SYNC_PUSH_DELAY_SECONDS`, env int, default 60);
    - `server/apps/notificaiton/tests.py`.
  - Acceptance:
    - Task `send_board_sync_push(user_ids, data)` (`bind=True, max_retries=3`): `user_ids=None` means every active, unblocked, non-deleted user; otherwise the given ids. Collects the latest active token per `ios` / `android` device plus other tokens per user (same rule as `:141-156`), de-duplicates, and sends `messaging.MulticastMessage(data=data, android=AndroidConfig(priority='high'), apns=APNSConfig(headers={'apns-push-type': 'background', 'apns-priority': '5'}, payload=APNSPayload(aps=Aps(content_available=True))), tokens=chunk)` in chunks of 500 with `messaging.send_each_for_multicast`. **No `notification` block.** Failed tokens go through `_handle_failed_tokens`. Logs user counts only (no emails, no token fragments, S-26 rule).
    - `data` is always `{"type": "board_updated", "scope": <"boards" | "quick_speak_slots">, "version": "<int>"}` plus `"communicator_id": "<id>"` only when the push is for one communicator. All values are strings.
    - Helper `notify_board_updated(...)`:
      - `scope="quick_speak_slots"` with `communicator_id` and `user_ids`: enqueue immediately (`apply_async(..., retry=False)`), falling back to `apply()` when the broker is down, as `NotificationService` does (`server/apps/notificaiton/services/notification_service.py:64-78`).
      - broadcast (`user_ids=None`): coalesced. Store `version` in the cache key `board_sync_pending:<scope>` and enqueue with `countdown=settings.BOARD_SYNC_PUSH_DELAY_SECONDS`. The task sends only when its `version` still equals the cached value; otherwise it exits (a newer edit scheduled a later push).
    - No `Notification` row is ever created; `UserNotificationPreference.push_enabled=False` users are skipped (same rule as alert pushes).
  - Tests (Celery eager, `firebase_admin.messaging.send_each_for_multicast` mocked, LocMem cache):
    - Per-communicator call: one multicast per 500 tokens, data keys exactly `type`, `scope`, `communicator_id`, `version`, no `notification` kwarg, `apns.payload.aps.content_available` is True.
    - Broadcast: two calls within the delay produce one send with the newest version (the stale task exits).
    - No `Notification` row is created; a user with `push_enabled=False` gets no token in the list.
    - A user with no tokens is skipped without error.
  - Mobile compat: additive. The app receives a new silent push type (`type: "board_updated"`). Builds that ignore unknown data pushes are unaffected. Confirm with the mobile developer that the current builds do not speak or display arbitrary data pushes (SPEC Q14 is about `type: "notification"`; this adds a second type).
  - Migration: no. New dependency: no.

- [ ] S-20 (server) Idempotent seed command `seed_core_boards` — depends on: S-19
  - Goal: find or create the 53 core words as default items, find or create the four shortcut categories, and build `home_1` and `home_2` from the brief's slot maps (hand-off doc §6). Never overwrite a slot staff have edited. Report words without artwork or audio instead of blocking (Q-C2 assumption).
  - Endpoints: none.
  - Files: new `server/apps/dashboard/management/commands/seed_core_boards.py` (next to `import_chatterbee_symbols.py`, `repair_customized_items.py`); `server/apps/dashboard/tests.py`.
  - Acceptance:
    - Word list and slot maps are module constants, exactly the hand-off doc §6: `home_1` slots 1-24 words, 25-28 categories People / Food / Things / Places, 29 `nav` → `categories` (label "Categories"), 30 `nav` → `home_2` (label "More"); `home_2` slots 1-29 words, 30 `nav` → `back` (label "Back"). Slot 19 of `home_1` is the **word** "more".
    - Default root category "Core Words" (`user=None`, `main_category=None`, `en` name) is found by `translations__name__iexact` or created.
    - Each word is looked up among default items (`user=None`, `is_deleted=False`) by `translations__word__iexact` and `translations__language_code='en'`; when several match, prefer one in "Core Words", else the lowest id; when none, create it in "Core Words" with the `en` word only. Existing items are never modified.
    - Each shortcut category is a default root category found by `en` name (iexact) or created empty.
    - Boards: `home_1` (`title` "Core vocabulary", `order` 1), `home_2` (`title` "Vocabulary page 2", `order` 2), 6 × 5, created when missing. For each slot in the maps: if the `BoardSlot` row is missing, create it; if it exists and `staff_edited_at IS NULL`, update it to the map; if `staff_edited_at` is set, leave it and report "kept staff edit". `version` is bumped once per board, only when at least one slot changed.
    - Output (ASCII, one line each): counts of items found / created, categories found / created, slots created / updated / kept; then one line per word missing `image_icon` and one per word missing `en` `speak`, plus totals. Exit code 0 in every case. `--dry-run` prints the same report and writes nothing.
    - Running the command twice changes nothing on the second run (no version bump, same counts, zero created).
  - Tests: fresh DB → 2 boards, 60 slots (53 word, 4 category, 3 nav), 53 default items, 5 categories; second run → identical rows and versions; a slot with `staff_edited_at` set is not changed; `--dry-run` on a fresh DB creates nothing; the missing-media report lists a word created without an image.
  - Mobile compat: none (the new rows are only visible through the new endpoints). Existing categories and items are not modified; `GET /api/communicator/categories/` gains at most a new "Core Words" root category and up to four new shortcut categories if they did not exist. **Flag:** the new root categories appear in the existing category list on current builds. Acceptable (they are real categories); if the user prefers, the command can create "Core Words" with `is_active=False`, which hides it from `fetch_combined_root_categories` and still lets slots resolve. Decide before S-20 runs in production (Q-C10, §3).
  - Migration: no. New dependency: no.

- [ ] S-21 (server) Board read API for the app: `GET /api/communicator/boards/` and `GET /api/communicator/boards/<key>/` — depends on: S-19
  - Goal: the app loads every default board with slots resolved for the target communicator, with `ETag` / `304` and a `config_version` for the offline cache. Additive; no existing endpoint changes.
  - Endpoints: `GET /api/communicator/boards/?lang=&communicator_id=&buddy_mode=`, `GET /api/communicator/boards/<key>/` (same params). Contract §2.1 and §2.2 below.
  - Files:
    - new `server/apps/communicatior/board_views.py` (`BoardsListView`, `BoardDetailView`, both `(APIView, BaseResponseMixin)` with `IsAuthenticated`, as `content_views.py:33-44`);
    - `server/apps/dashboard/utils.py` (new `resolve_board_slot(slot, target_user, lang, request)` and `serialize_board(board, target_user, lang, request)`; reuse `serialize_item_simple` `:268-288`, `resolve_category_for_user` `:185-210`, `get_safe_file_url` `:4-16`);
    - `server/apps/communicatior/urls.py` (two new paths next to the lightweight content APIs, `:26-41`);
    - `server/apps/communicatior/tests.py`.
  - Acceptance:
    - Target user via `resolve_content_target_user` (`server/apps/dashboard/utils.py:213-265`): same 400 / 403 / 404 rules and messages as the content API. `lang` default `en`; `buddy_mode` via `resolve_buddy_mode` (`content_views.py:24-30`), **echoed** as `is_buddy_mode` but not used to filter slots in Phase 1 (Q-C5).
    - Boards: `Board.objects.filter(is_active=True).order_by('order', 'id')`, each with every slot `1..slot_count` in order; a missing `BoardSlot` row is `{"slot": n, "type": "empty"}`.
    - Slot resolution:
      - `word`: the slot item must be `is_active` and not deleted; if `Item.objects.filter(user=target, parent_item=slot.item, is_deleted=False)` exists → use the copy (empty if the copy is inactive); payload `item` = `serialize_item_simple(...)` (includes `order`).
      - `category`: `resolve_category_for_user(slot.category_id, target)`; `None` → empty; payload `category = {id, kind, name, color, image_icon}` with `kind` `category` when `main_category_id` is null, else `sub_category`.
      - `nav`: `{slot, type: "nav", target: nav_target, label}`.
      - `empty` or a slot whose reference is missing: `{slot, type: "empty"}`.
    - `config_version` = max `Board.version` over active boards (0 when none). `home_board` = key of the first active board by `order`. `updated_at` = max of board `updated_at`.
    - `ETag` = `"<md5>"` of `f"{target.id}:{lang}:{buddy_mode}:{config_version}:{items_max}:{cats_max}"` where `items_max` / `cats_max` are the max `updated_at` of the default and the target's rows of `Item` / `Category` (so a user edit or an admin item edit changes the tag). `If-None-Match` equal → `304` with `ETag` header, empty body (same code shape as `content_views.py:93-99`, `:115-118`). `etag` is also in `data`.
    - Detail: `data` = one board object plus `config_version`, `updated_at`, `etag`, `lang`, `is_buddy_mode`. Unknown or inactive key → 404 Envelope A `RESOURCE_NOT_FOUND` "Board not found".
    - Query count is bounded: prefetch slots with `item__translations`, `category__translations`; load all user copies for the referenced ids in two queries (not per slot).
  - Tests (seed two boards with the S-20 constants or a fixture): communicator gets 30 slots per board in slot order; a user copy of a default word replaces id / word; a deleted default item and a user-deleted copy both give `empty` in the same slot; category slot resolves to the user's copy id; connected caregiver with `communicator_id` gets the communicator's view; unconnected caregiver 403; caregiver without connection and without id 400; anonymous 401; `If-None-Match` round trip returns 304; unknown key 404; detail payload matches the list entry.
  - Mobile compat: additive (two new routes). Nothing else changes.
  - Migration: no. New dependency: no.

- [ ] S-22 (server) Board admin API (staff): list, detail, slot assignment with version bump and coalesced push — depends on: S-19, S-24
  - Goal: staff edit any slot of any board from the admin panel. Every change bumps `Board.version`, marks the slot as staff-edited (so `seed_core_boards` keeps it) and schedules one coalesced `board_updated` push to all users.
  - Endpoints: `GET /api/dashboard/admin/boards/?lang=`, `GET /api/dashboard/admin/boards/<key>/?lang=`, `PUT /api/dashboard/admin/boards/<key>/slots/<int:slot>/`. Contract §2.5-§2.7 below.
  - Files:
    - `server/apps/dashboard/views.py` (new `AdminBoardListView`, `AdminBoardDetailView`, `AdminBoardSlotView`, `BaseResponseMixin` + `IsAdminUser`, after `AdminQuickSpeakDetailView` `:582-625`);
    - `server/apps/dashboard/serializers.py` (admin slot shape; see §2.5);
    - `server/apps/dashboard/urls.py` (three paths after the quick-speak routes, `:37-40`);
    - `server/apps/dashboard/tests.py`.
  - Acceptance:
    - Admin shape shows the **raw default** references (not user copies): each slot `{slot, type, item: {id, word, color, image_icon, speak, is_active, category_id, category_name} | null, category: {id, kind, name, color, image_icon, is_active} | null, nav_target, label, staff_edited_at}`; board `{key, title, columns, rows, version, order, is_active, updated_at, slots: [...]}` always with `slot_count` entries.
    - `PUT .../slots/<slot>/` body is one of: `{"type": "word", "item_id": 501}`, `{"type": "category", "category_id": 12}`, `{"type": "nav", "nav_target": "home_2", "label": "More"}`, `{"type": "empty"}`. Validation (400 `VALIDATION_ERROR` with `errors`): unknown `type`; `slot` outside `1..slot_count`; `item_id` not a default (`user IS NULL`), non-deleted item; `category_id` not a default non-deleted category; `nav_target` not `back` / `categories` / an active board key; `label` longer than 100. 404 `RESOURCE_NOT_FOUND` "Board not found" for an unknown key.
    - On success, inside `transaction.atomic()` with `select_for_update()` on the board: upsert the `BoardSlot`, set `staff_edited_at=now`, `bump_version()` **only when the slot actually changed**, then call `notify_board_updated(scope="boards", version=<new config_version>)` (coalesced broadcast, S-24). Response 200: the full board in admin shape (so the panel redraws from it) with message "Board slot updated successfully".
    - Unchanged PUT (same values) returns 200 without a version bump and without a push.
    - Staff only (`IsAdminUser`): anonymous 401, non-staff 403, as every other `/api/dashboard/admin/*` route.
  - Tests (`notify_board_updated` mocked): list and detail shapes; each of the four PUT types updates the row and bumps the version by one; the second identical PUT does not bump and does not push; invalid item (another user's copy) 400; bad nav target 400; slot 31 400; unknown key 404; non-staff 403; `seed_core_boards` run after a PUT keeps the edited slot (integration with S-20 when it is done; otherwise assert `staff_edited_at` is set).
  - Mobile compat: none directly (staff only). Indirect: edits change `config_version`, and current builds that do not use boards see nothing.
  - Migration: no. New dependency: no.

- [ ] S-23 (server) `QuickSpeakSlot` model, migrations (schema + data), default template and `GET /api/communicator/quick-speak-slots/` — depends on: S-19 (migration order only)
  - Goal: fixed Quick Speak slots per communicator with a staff default template, a plan limit (Basic 3, Pro 6) and a read endpoint for the app. Existing `quick_speaks` / `quickspeaks` arrays stay exactly as they are.
  - Endpoints: `GET /api/communicator/quick-speak-slots/?lang=&communicator_id=`. Contract §2.3 below.
  - Files:
    - `server/apps/dashboard/models.py` (new `QuickSpeakSlot` after `BoardSlot`);
    - new `server/apps/dashboard/migrations/0003_quickspeakslot.py` and `0004_seed_quick_speak_slots.py` (data, `RunPython`, reverse no-op);
    - `server/apps/dashboard/utils.py` (new `quick_speak_max_slots(communicator)`, `resolve_quick_speak_slots(communicator)`, `serialize_quick_speak_slots(communicator, caller, lang, request)`; reuse `fetch_combined_quickspeaks` `:18-42`, `serialize_item_simple`, `serialize_quickspeak_simple` `:291-311`);
    - `server/apps/dashboard/admin.py` (register `QuickSpeakSlot`, `raw_id_fields`);
    - new `server/apps/communicatior/quick_speak_slot_views.py` (`QuickSpeakSlotsView.get`);
    - `server/apps/communicatior/urls.py`;
    - `server/config/settings/base.py` (`QUICK_SPEAK_SLOTS_BASIC` env int default 3, `QUICK_SPEAK_SLOTS_PRO` env int default 6);
    - `server/apps/communicatior/tests.py`, `server/apps/dashboard/tests.py`.
  - Acceptance:
    - Model `QuickSpeakSlot`: `communicator` FK `User` CASCADE null blank `related_name='quick_speak_slots'` (NULL = default template); `slot` PositiveSmallIntegerField; `item` FK `Item` SET_NULL null blank; `quick_speak` FK `QuickSpeak` SET_NULL null blank; `updated_by` FK `User` SET_NULL null blank `related_name='+'`; `created_at`, `updated_at`. `db_table = 'quick_speak_slots'`, `ordering = ['communicator', 'slot']`, constraints `UniqueConstraint(fields=['communicator', 'slot'], name='uniq_communicator_qs_slot')` and `UniqueConstraint(fields=['slot'], condition=Q(communicator__isnull=True), name='uniq_default_qs_slot')`; `CheckConstraint` "at most one of `item`, `quick_speak`" (`name='qs_slot_single_ref'`). `clean()`: `1 <= slot <= settings.QUICK_SPEAK_SLOTS_PRO`.
    - Data migration `0004` (historical models only, no parler accessors, `.update()`/bulk_create, prints one ASCII count line):
      1. Default template: for default quick speaks (`user IS NULL`, `is_deleted=False`, `is_active=True`) ordered by `order`, `created_at`, create template rows for slots 1..6 (fewer when fewer exist).
      2. For every user whose profile role is `communicator` **and** who owns at least one non-deleted `QuickSpeak` row (`user=X`), build the combined order exactly as `fetch_combined_quickspeaks` does (own rows + defaults minus overridden `parent_quick_speak_id`, ordered by `order`, `created_at`) and create rows for slots 1..6 with `quick_speak` set. Communicators without own rows get nothing (they follow the template, D-C5).
      3. Reverse = no-op.
    - `quick_speak_max_slots(communicator)` = `QUICK_SPEAK_SLOTS_PRO` when `communicator.is_pro` or any active connected caregiver (`ProfileConnection(communicator=…, is_active=True)`) `.is_pro`, else `QUICK_SPEAK_SLOTS_BASIC` (D-C7, Q-C9).
    - `resolve_quick_speak_slots(communicator)` returns the communicator's rows when any exist, else the template rows.
    - Slot payload (slots `1..max_slots` only, in order; missing rows → `empty`): `item` → `{"slot", "type": "item", "item": serialize_item_simple(copy-or-default)}`; `quick_speak` → `{"slot", "type": "quick_speak", "quick_speak": serialize_quickspeak_simple(copy-or-default)}`; copy resolution via `parent_item` / `parent_quick_speak` for the communicator, deleted or inactive → `empty`.
    - Response `data`: `communicator_id`, `is_pro` (D-C7 value), `max_slots`, `locked_slots = QUICK_SPEAK_SLOTS_PRO - max_slots`, `can_edit`, `version` (D-C6), `etag`, `slots`. `can_edit` is true for staff, for a connected caregiver, and for a communicator who has **no** active caregiver connection (Q-C7 assumption); false for a communicator who has one.
    - `ETag` from `f"{communicator.id}:{lang}:{max_slots}:{version}:{refs_max_updated}"`; `If-None-Match` → `304` as in S-21. Target user via `resolve_content_target_user` (same 400 / 403 / 404).
    - Rows for slots 4-6 are **kept** when Pro lapses; they are just not returned (`max_slots` 3).
  - Tests: migration function against fixture rows (template from defaults; a customised communicator gets rows from the combined order; a non-customised communicator gets none); Basic → 3 entries, Pro → 6 (`UserSubscription(status='active', active_entitlements=['pro'])` on the communicator, then on a caregiver only); lapse → rows 4-6 still in DB, response has 3; template fallback; user copy resolution; deleted ref → `empty`; `can_edit` for the four caller cases; 304 round trip; anonymous 401.
  - Mobile compat: additive (one new route, two new settings). `categories/` and `search/` are unchanged. Behaviour note for new builds only: Basic communicators see 3 slots (Q-C3).
  - Migration: yes, `dashboard/0003_quickspeakslot` (table) and `dashboard/0004_seed_quick_speak_slots` (data). New dependency: no.

- [ ] S-27 (server) `PUT /api/communicator/quick-speak-slots/<slot>/`: replace one slot (caregiver, paywall, copy-on-write, push) — depends on: S-23, S-24
  - Goal: the edit half of Quick Speak slots. Only an allowed editor can change a slot; the plan limit is enforced with the existing paywall shape; the communicator's other slots are preserved; linked devices get a silent push.
  - Endpoints: `PUT /api/communicator/quick-speak-slots/<int:slot>/?communicator_id=`. Contract §2.4 below.
  - Files: `server/apps/communicatior/quick_speak_slot_views.py` (`QuickSpeakSlotDetailView.put`); `server/apps/dashboard/utils.py` (`assign_quick_speak_slot(communicator, slot, item=None, quick_speak=None, clear=False, actor=None)` shared with S-28); `server/apps/communicatior/urls.py`; `server/apps/communicatior/tests.py`.
  - Acceptance:
    - Target communicator via `resolve_content_target_user`. Editor rule = `can_edit` from S-23: staff, a connected caregiver (`communicator_id` required, else 400 as today), or a communicator with no active caregiver. Otherwise 403 Envelope A `PERMISSION_DENIED` "Only a connected caregiver can edit Quick Speak slots." (checked **before** validation).
    - Body: exactly one of `{"item_id": <int>}`, `{"quick_speak_id": <int>}`, `{"clear": true}`; anything else 400 `VALIDATION_ERROR`. `slot` outside `1..QUICK_SPEAK_SLOTS_PRO` → 400 `VALIDATION_ERROR` (`errors.slot`).
    - `slot > max_slots` → 403 via `forbidden_response(message=..., data={"requires_subscription": true, "is_pro": false, "feature": "quick_speak_slots"})` (same shape as `server/apps/communicatior/views.py:629-636`).
    - The referenced item / quick speak must be active, not deleted, and either default (`user IS NULL`) or owned by the communicator (`user = communicator`), the same visibility the search endpoint uses (`content_views.py:283-301`, `:326-344`). Otherwise 404 `RESOURCE_NOT_FOUND` "Item is not on this communicator's board" / "Quick Speak is not on this communicator's board".
    - Copy-on-write in `transaction.atomic()`: if the communicator has no slot rows, copy every template row to `communicator=<target>` first; then upsert the requested slot (`item`/`quick_speak`/both null for clear), set `updated_by=request.user`.
    - After commit: `notify_board_updated(scope="quick_speak_slots", communicator_id=<id>, version=<new version>, user_ids=[communicator] + active connected caregiver ids)` (the caregiver id set is the same one `resolve_speaker_and_targets` builds, `views.py:426-436`).
    - Response 200: the full S-23 body with the new `version`, message "Quick Speak slot updated successfully".
  - Tests (`notify_board_updated` mocked): connected caregiver sets `item_id` → 200, row created, push called with the right user ids and scope; communicator with a caregiver → 403, no row; communicator without a caregiver → 200; unconnected caregiver → 403; Basic slot 4 → 403 with `data.requires_subscription` true; slot 7 → 400; two keys in the body → 400; another communicator's item → 404; first edit copies the template (other slots keep template values); `clear` empties a slot; staff can edit.
  - Mobile compat: additive (new route). Nothing else changes.
  - Migration: no. New dependency: no.

- [ ] S-28 (server) Staff Quick Speak defaults API: `GET/PUT /api/dashboard/admin/quick-speak-slots/defaults/` — depends on: S-27
  - Goal: staff set the default template (slots 1-6) that fills Quick Speak for profiles that have never been customised (A-14).
  - Endpoints: `GET /api/dashboard/admin/quick-speak-slots/defaults/?lang=`, `PUT /api/dashboard/admin/quick-speak-slots/defaults/<int:slot>/`. Contract §2.8-§2.9 below.
  - Files: `server/apps/dashboard/views.py` (`AdminQuickSpeakDefaultsView`, `AdminQuickSpeakDefaultSlotView`, `IsAdminUser`); `server/apps/dashboard/urls.py`; `server/apps/dashboard/tests.py`. Reuses `assign_quick_speak_slot(communicator=None, …)` from S-27.
  - Acceptance:
    - GET `data`: `{"max_slots": 6, "version": <int>, "slots": [6 entries: {slot, type: item|quick_speak|empty, item|quick_speak admin shape}]}` (`lang` for `word`).
    - PUT body as S-27 (`item_id` / `quick_speak_id` / `clear`); the reference must be a **default** row (`user IS NULL`, not deleted, active) → else 400 `VALIDATION_ERROR`. Slot outside 1..6 → 400. Response: the GET body. Unchanged PUT → 200, no push.
    - After a change: `notify_board_updated(scope="quick_speak_slots", version=<template version>)` (coalesced broadcast, no `communicator_id`), because every non-customised communicator is affected.
    - Staff only.
  - Tests: GET shape; PUT item / quick speak / clear; a user-owned item → 400; non-staff 403; the push helper is called once for a change and not for a no-op; a non-customised communicator's `GET quick-speak-slots/` reflects the new template, a customised one does not.
  - Mobile compat: none directly (staff only). Indirect: non-customised communicators see the new defaults on the next fetch.
  - Migration: no. New dependency: no.

### admin-panel

- [ ] A-13 (admin-panel) Core boards page `/admin/core-boards`: grid preview, version, word and empty slot editing — depends on: — (codes against the S-22 contract, §2.5-§2.7)
  - Goal: staff see `home_1` and `home_2` as a 6 × 5 grid with tile types that look different, and can assign a library word to a slot or clear it.
  - Files:
    - new `admin-panel/src/app/admin/core-boards/page.js`;
    - new `admin-panel/src/components/CoreBoards/CoreBoardsPage.jsx`, `BoardGrid.jsx`, `SlotTile.jsx`, `SlotEditor.jsx`, `WordPicker.jsx`;
    - new `admin-panel/src/components/lib/coreBoardsApiClient.js` (use `authFetch` from `admin-panel/src/components/lib/apiClient.js:109` so 401 goes through `handleUnauthorized`, `:58`);
    - `admin-panel/src/components/lib/api.js` (new `CORE_BOARDS` keys: `LIST`, `DETAIL(key)`, `UPDATE_SLOT(key, slot)`; the item search reuses `CATEGORY_ITEMS.GET_ALL` with `search`, `page_size`);
    - `admin-panel/src/components/Sidebar.jsx:21-38` (new entry "Core Boards" → `/admin/core-boards`, after "Quick Speak").
  - Acceptance:
    - Loads `GET /api/dashboard/admin/boards/?lang=en`; tabs or a switcher per board (`key`, `title`, `version` badge, `updated_at`).
    - Grid of `columns × rows` tiles in slot order (slot 1 top-left). Tile types are visually distinct without relying on colour alone: `word` = plain tile with image and word; `category` = folder tab mark and name; `nav` = arrow icon and label; `empty` = dashed cell. The tile shows the slot number. Inactive items are marked.
    - Clicking a tile opens `SlotEditor`: shows the current assignment; type choices `word` / `empty` (category and nav come in A-15, show them disabled with "coming soon" until then); `word` opens `WordPicker`, which searches default items with `GET /api/dashboard/admin/items/?search=<q>&page_size=20&lang=en` (debounced, `useDebouncedValue.js`) and shows image, word, category name.
    - Save sends `PUT /api/dashboard/admin/boards/<key>/slots/<n>/` with `{"type": "word", "item_id"}` or `{"type": "empty"}`; the grid redraws from the response (`data.slots`), the version badge updates; errors show the Envelope A `message` in a toast (`react-hot-toast`).
    - Explanatory note on the page: "Changes go live on the next app refresh; devices are told to refresh within about a minute."
    - Pre-run check from CLAUDE.md before any `npm` command. No new dependency. Lint adds no errors in touched files (A-01 baseline).
  - Tests: `npm run lint` and `npm run build` pass. Manual: both boards render 30 tiles; assign a word, reload, the word is there and the version grew by one; clear a slot; a 403 (non-staff) shows a toast and does not log out.
  - Mobile compat: none (admin panel only).

- [ ] A-15 (admin-panel) Core boards page: category and nav slot editing — depends on: A-13
  - Goal: complete the slot editor so staff can assign a category shortcut or a navigation tile.
  - Files: `admin-panel/src/components/CoreBoards/SlotEditor.jsx`, new `CategoryPicker.jsx`, `NavPicker.jsx`; `admin-panel/src/components/lib/coreBoardsApiClient.js`.
  - Acceptance:
    - `category`: picker lists root categories from `GET /api/dashboard/admin/categories/?page_size=100&lang=en` (`data.categories`, `translations.en.name`) and, under an expandable row, sub-categories from `GET /api/dashboard/admin/subcategories/?category_id=<id>&page_size=5000` (`data.sub_categories`). Sends `{"type": "category", "category_id"}`.
    - `nav`: target select with `back`, `categories`, and every board key from the boards list (except the current board); label text (default "Back" / "Categories" / "More", max 100). Sends `{"type": "nav", "nav_target", "label"}`.
    - A confirmation when replacing a non-empty slot; validation errors (`errors.*`) are shown next to the field.
  - Tests: lint and build pass. Manual: assign Food to slot 26, a nav to `home_2` on slot 30, reload and check; a bad label length shows the server error.
  - Mobile compat: none.

- [ ] A-14 (admin-panel) Quick Speak page: default slots panel (1-6) — depends on: A-08 (done) (codes against the S-28 contract, §2.8-§2.9)
  - Goal: staff choose which default quick speaks or library words fill slots 1-6 for profiles that were never customised.
  - Files: `admin-panel/src/components/QuickSpeak/QuickSpeak.jsx` (default export `:739`; render the panel above the list, `fetchQuickSpeaks` `:750`), new `admin-panel/src/components/QuickSpeak/DefaultSlotsPanel.jsx`; `admin-panel/src/components/lib/quickSpeakApiClient.js` (new `getDefaultSlots`, `updateDefaultSlot`; reuse `normalizeQuickSpeak` `:33`); `admin-panel/src/components/lib/api.js:115-122` (new `QUICK_SPEAKS.DEFAULT_SLOTS`, `QUICK_SPEAKS.UPDATE_DEFAULT_SLOT(slot)`).
  - Acceptance:
    - Panel "Default Quick Speak slots" with six tiles from `GET /api/dashboard/admin/quick-speak-slots/defaults/?lang=en`; slots 4-6 carry a "Pro" badge; empty slots say "Empty".
    - Clicking a tile opens a picker with two tabs: "Quick Speak phrases" (the already loaded default quick speaks, searchable client-side with `searchQuickSpeaks` `:282`) and "Library words" (the same word search as A-13's `WordPicker`, reused if exported, otherwise the same request). "Clear" sends `{"clear": true}`.
    - Save sends `PUT /api/dashboard/admin/quick-speak-slots/defaults/<slot>/`; the panel redraws from the response. Deleting a quick speak that sits in a default slot refreshes the panel (the slot shows "Empty" because the server resolves a deleted reference to empty).
    - Note on the panel: "Applies to profiles whose caregiver has not customised their slots."
  - Tests: lint and build pass. Manual: set slots 1-3, reload; clear slot 2; a user-owned item is refused with the server message.
  - Mobile compat: none.

### shared (orchestrator)

- [ ] X-08 (shared / planner) Write Batch 3 into `SPEC.md`, `API_CONTRACT.md`, `DB_SCHEMA.md` and `TASKS.md` — depends on: user approval of this proposal
  - Acceptance: SPEC §0 gains Q-C2..Q-C10 with the assumed defaults; SPEC §4.3 / §4.4 / §5 / §6 get "Batch 3 (planned)" paragraphs; API_CONTRACT gains §2.1-§2.9 below as "Batch 3 (planned)" blocks, the §11 cross-reference rows for `CORE_BOARDS.*` and `QUICK_SPEAKS.DEFAULT_SLOTS*`, and a §12.3 mobile-impact table; DB_SCHEMA gains §4.5-§4.7 and the §9 migration heads; TASKS.md gains the Batch 3 block. Then update the hand-off doc (§5 of this file) and bump its version.

- [ ] X-09 (shared) Batch 3 env vars and deploy checklist — depends on: S-23, S-24, S-27
  - Acceptance: `server/.env.example` lists `QUICK_SPEAK_SLOTS_BASIC=3`, `QUICK_SPEAK_SLOTS_PRO=6`, `BOARD_SYNC_PUSH_DELAY_SECONDS=60` with one-line comments; names match `server/config/settings/base.py`. Deploy checklist (SPEC §9.2) adds: run `dashboard/0002`..`0004`; run `python manage.py seed_core_boards --dry-run` then without the flag and keep the missing-media report for the client (Q-C2); hand the test server URL plus one Basic and one Pro communicator/caregiver pair to the mobile developer (hand-off doc Stage 1 exit); confirm with the mobile developer that live builds ignore `type: "board_updated"` data pushes before the first staff board edit in production.

---

## 2. Draft doc additions

### 2.A API_CONTRACT.md additions (all "Batch 3 (planned)")

Conventions as today (API_CONTRACT §0): Envelope **A\*** for the `communicatior` views (success Envelope A, 401 as DRF `{"detail": …}`), Envelope A for the `dashboard` staff views (403 Envelope A). Consumer tags: **MOB** for §2.1-§2.4 (new builds only), **AP** for §2.5-§2.9. Everything is **additive**: no existing path, method, field or behaviour changes.

Shared target-user rules for §2.1-§2.4 (`resolve_content_target_user`, `server/apps/dashboard/utils.py:213-265`): communicator → self (403 "Communicators cannot access other users' content" for another id); caregiver → must be an active connection (403 "You are not connected to this communicator"), without an id → first connection or 400 "No connected communicator found. Please specify communicator_id."; staff → any id (404 "Communicator not found").

#### 2.1 GET `/api/communicator/boards/` (S-21) — `user`, Envelope A\*, **MOB**
Query: `lang` (default `en`), `communicator_id`, `buddy_mode` (echoed only in Phase 1). Headers: `ETag` on 200; `If-None-Match` equal → **304**, empty body, `ETag` header.
```json
{
  "success": true,
  "message": "Boards retrieved successfully",
  "timestamp": "2026-12-07T10:15:30.123456+00:00",
  "status_code": 200,
  "data": {
    "config_version": 4,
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
          {"slot": 1, "type": "word", "item": {"id": 501, "word": "I", "color": "#FFF3B0", "image_icon": "https://api.chatterbeeapp.com/media/item_icons/i.png", "speak": null, "order": 0}},
          {"slot": 4, "type": "word", "item": {"id": 9114, "word": "want", "color": "#D9F2D0", "image_icon": "https://api.chatterbeeapp.com/media/item_icons/want_custom.png", "speak": "https://api.chatterbeeapp.com/media/item_audio/want_en.mp3", "order": 0}},
          {"slot": 7, "type": "empty"},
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
        "version": 4,
        "slots": [
          {"slot": 1, "type": "word", "item": {"id": 525, "word": "he", "color": "#FFF3B0", "image_icon": null, "speak": null, "order": 0}},
          {"slot": 30, "type": "nav", "target": "back", "label": "Back"}
        ]
      }
    ]
  }
}
```
(The example shows a few slots; the real response always has `columns × rows` entries per board, in slot order. Slot 4 shows a resolved **user copy**: id 9114 is the communicator's copy of default item 504.)

Slot types: `word` (`item` = same shape as `categories/<id>/items/` items, including `order`), `category` (`category.kind` = `category` | `sub_category`), `nav` (`target` = `home_1` | `home_2` | `back` | `categories`, plus `label`), `empty`.
Errors: 401 DRF; 400 / 403 / 404 target resolution (Envelope A).

#### 2.2 GET `/api/communicator/boards/<key>/` (S-21) — `user`, Envelope A\*, **MOB**
Same params and headers. `data` = one board object (as above) plus `config_version`, `updated_at`, `etag`, `lang`, `is_buddy_mode`.
```json
{"success": false, "message": "Board not found", "timestamp": "…", "status_code": 404, "error_code": "RESOURCE_NOT_FOUND"}
```

#### 2.3 GET `/api/communicator/quick-speak-slots/` (S-23) — `user`, Envelope A\*, **MOB**
Query: `lang`, `communicator_id`. `ETag` / `304` as §2.1.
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
    "version": 1765102530,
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
| `is_pro` | `communicator.is_pro` **or** any active connected caregiver's `is_pro` (D-C7). |
| `max_slots` | `QUICK_SPEAK_SLOTS_PRO` (6) when `is_pro`, else `QUICK_SPEAK_SLOTS_BASIC` (3). `slots` has exactly `max_slots` entries. |
| `locked_slots` | `6 - max_slots`. Rows 4-6 are kept on the server when Pro lapses. |
| `can_edit` | true for staff, a connected caregiver, or a communicator with no active caregiver; false for a communicator who has a caregiver. |
| `version` | Unix seconds of the newest slot change (monotonic integer; compare with "newer than cache"). |
| `type` | `item`, `quick_speak`, `empty`. Report taps with `content/pressed/` using `content_type` `"item"` or `"quickspeak"`. |

#### 2.4 PUT `/api/communicator/quick-speak-slots/<slot>/` (S-27) — `user` + editor rule, Envelope A\*, **MOB**
Query: `communicator_id` (caregiver). Body: exactly one of `{"item_id": 101}`, `{"quick_speak_id": 3}`, `{"clear": true}`.
Success 200: `message` "Quick Speak slot updated successfully", `data` = the §2.3 body with the new `version`.

| Status | `error_code` | When |
|---|---|---|
| 400 | `VALIDATION_ERROR` | none or more than one of the three keys (`errors.non_field_errors`); `slot` not in 1..6 (`errors.slot`) |
| 403 | `PERMISSION_DENIED` | caller is a communicator who has a caregiver, or an unconnected caregiver: `"message": "Only a connected caregiver can edit Quick Speak slots."` |
| 403 | `PERMISSION_DENIED` | `slot > max_slots`: `"data": {"requires_subscription": true, "is_pro": false, "feature": "quick_speak_slots"}` (same shape as the custom-image paywall) |
| 404 | `RESOURCE_NOT_FOUND` | `"Item is not on this communicator's board"` / `"Quick Speak is not on this communicator's board"` (not default, not owned by the communicator, deleted or inactive) |

Side effect: silent push (§2.10) to the communicator and all connected caregivers.

#### 2.5 GET `/api/dashboard/admin/boards/?lang=en` (S-22) — `staff`, Envelope A, **AP**
```json
{
  "success": true, "message": "Boards retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "boards": [
      {
        "key": "home_1", "title": "Core vocabulary", "columns": 6, "rows": 5, "version": 4, "order": 1, "is_active": true, "updated_at": "2026-12-07T09:00:00.000000+00:00",
        "slots": [
          {"slot": 1, "type": "word", "item": {"id": 501, "word": "I", "color": "#FFF3B0", "image_icon": "https://api.chatterbeeapp.com/media/item_icons/i.png", "speak": null, "is_active": true, "category_id": 77, "category_name": "Core Words"}, "category": null, "nav_target": "", "label": "", "staff_edited_at": null},
          {"slot": 7, "type": "empty", "item": null, "category": null, "nav_target": "", "label": "", "staff_edited_at": "2026-12-07T08:30:00.000000+00:00"},
          {"slot": 26, "type": "category", "item": null, "category": {"id": 12, "kind": "category", "name": "Food", "color": "#E8DDF7", "image_icon": null, "is_active": true}, "nav_target": "", "label": "", "staff_edited_at": null},
          {"slot": 30, "type": "nav", "item": null, "category": null, "nav_target": "home_2", "label": "More", "staff_edited_at": null}
        ]
      }
    ]
  }
}
```
Admin shape shows the raw default reference (never a user copy). Always `columns × rows` slot entries.

#### 2.6 GET `/api/dashboard/admin/boards/<key>/?lang=en` (S-22) — `staff`, **AP**
`data` = one board object as in §2.5. 404 "Board not found".

#### 2.7 PUT `/api/dashboard/admin/boards/<key>/slots/<slot>/` (S-22) — `staff`, **AP**
Body, one of:
```json
{"type": "word", "item_id": 501}
{"type": "category", "category_id": 12}
{"type": "nav", "nav_target": "home_2", "label": "More"}
{"type": "empty"}
```
200: `message` "Board slot updated successfully", `data` = the board (§2.5 shape) with the new `version` (unchanged when the PUT was a no-op).
400 `VALIDATION_ERROR` examples: `{"errors": {"item_id": ["Item must be a default (system) item that is not deleted."]}}`, `{"errors": {"nav_target": ["Must be 'back', 'categories' or an active board key."]}}`, `{"errors": {"slot": ["Slot must be between 1 and 30."]}}`. 404 "Board not found". 401 / 403 as every `/api/dashboard/admin/*` route.
Side effect: coalesced silent push (§2.10) to all users, at most one per `BOARD_SYNC_PUSH_DELAY_SECONDS`.

#### 2.8 GET `/api/dashboard/admin/quick-speak-slots/defaults/?lang=en` (S-28) — `staff`, **AP**
```json
{
  "success": true, "message": "Default Quick Speak slots retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "max_slots": 6,
    "version": 1765100000,
    "slots": [
      {"slot": 1, "type": "quick_speak", "quick_speak": {"id": 3, "word": "help", "color": "#D9F2D0", "image_icon": null, "speak": null, "is_active": true}, "item": null},
      {"slot": 2, "type": "item", "item": {"id": 519, "word": "more", "color": "#DCEBFA", "image_icon": null, "speak": null, "is_active": true, "category_id": 77, "category_name": "Core Words"}, "quick_speak": null},
      {"slot": 3, "type": "empty", "item": null, "quick_speak": null},
      {"slot": 4, "type": "empty", "item": null, "quick_speak": null},
      {"slot": 5, "type": "empty", "item": null, "quick_speak": null},
      {"slot": 6, "type": "empty", "item": null, "quick_speak": null}
    ]
  }
}
```

#### 2.9 PUT `/api/dashboard/admin/quick-speak-slots/defaults/<slot>/` (S-28) — `staff`, **AP**
Body as §2.4 (`item_id` / `quick_speak_id` / `clear`); the reference must be a default row (`user IS NULL`), else 400 `VALIDATION_ERROR` (`errors.item_id` / `errors.quick_speak_id`). Slot outside 1..6 → 400. 200: `message` "Default Quick Speak slot updated successfully", `data` = §2.8 body.
Side effect: coalesced silent push (§2.10, scope `quick_speak_slots`, no `communicator_id`) to all users.

#### 2.10 Silent push `board_updated` (S-24) — FCM data-only
```json
{"data": {"type": "board_updated", "scope": "quick_speak_slots", "communicator_id": "57", "version": "1765102530"}}
{"data": {"type": "board_updated", "scope": "boards", "version": "5"}}
{"data": {"type": "board_updated", "scope": "quick_speak_slots", "version": "1765103000"}}
```
- No `notification` block; APNs `content-available: 1`, `apns-push-type: background`, `apns-priority: 5`; Android priority high. No inbox row. Must never be spoken.
- `communicator_id` is present only for a per-communicator Quick Speak edit (§2.4). Board edits (§2.7) and default-template edits (§2.9) are broadcasts without it; on receipt refetch §2.1 (scope `boards`) or §2.3 (scope `quick_speak_slots`) with `If-None-Match`.
- Per-communicator pushes are immediate; broadcasts are delayed up to `BOARD_SYNC_PUSH_DELAY_SECONDS` (60 s) and coalesced.

#### 2.11 Mobile-impact table (for API_CONTRACT §12.3)
| Task | Endpoint | Shape change | Behaviour change the mobile app can see |
|---|---|---|---|
| S-19, S-23 | — | none | None (new tables). |
| S-20 | `categories/` (existing) | none | Up to five new default root categories ("Core Words", People, Food, Things, Places) appear in the existing category list if they did not exist (Q-C10). |
| S-21 | new `boards/`, `boards/<key>/` | additive | None for current builds. |
| S-22, S-28 | staff only | additive | None; broadcast silent push `type: "board_updated"` after staff edits (ignored by builds that do not handle it; confirm, SPEC Q14 sibling). |
| S-23 | new `quick-speak-slots/` | additive | New builds: Basic communicators see 3 slots, Pro 6 (Q-C3). `quick_speaks` / `quickspeaks` arrays unchanged. |
| S-24 | FCM | new data-only push type | See S-22. |
| S-27 | new `quick-speak-slots/<slot>/` | additive | None for current builds. |
| A-13, A-14, A-15 | admin panel | none | None. |

**Nothing in this batch breaks a shipped build.** The only visible effects on current builds are the possible new root categories (S-20) and a new silent push type (S-24); both are flagged above.

#### 2.12 `api.js` cross-reference additions (API_CONTRACT §11)
| `api.js` key | URL | Task |
|---|---|---|
| `CORE_BOARDS.LIST` | `GET /api/dashboard/admin/boards/` | A-13 |
| `CORE_BOARDS.DETAIL(key)` | `GET /api/dashboard/admin/boards/<key>/` | A-13 |
| `CORE_BOARDS.UPDATE_SLOT(key, slot)` | `PUT /api/dashboard/admin/boards/<key>/slots/<slot>/` | A-13, A-15 |
| `CATEGORY_ITEMS.GET_ALL` (+ `search`) | `GET /api/dashboard/admin/items/?search=` | A-13, A-14 (word picker) |
| `CATEGORIES.GET_ALL_ROOT_CATEGORIES`, `SUB_CATEGORIES.GET_ALL` (+ `category_id`) | existing | A-15 (category picker) |
| `QUICK_SPEAKS.DEFAULT_SLOTS` | `GET /api/dashboard/admin/quick-speak-slots/defaults/` | A-14 |
| `QUICK_SPEAKS.UPDATE_DEFAULT_SLOT(slot)` | `PUT /api/dashboard/admin/quick-speak-slots/defaults/<slot>/` | A-14 |

### 2.B DB_SCHEMA.md additions (dashboard §4.5-§4.7, §9)

Placement: `server/apps/dashboard/models.py`, after `Item`. None of the three is translatable (board titles are English-only in Phase 1; see Q-C11).

#### 4.5 Board — table `boards` (S-19, `dashboard/0002_board_boardslot`)
| Field | Type | Options |
|---|---|---|
| id | AutoField PK | |
| key | SlugField(50) | **unique** (`home_1`, `home_2`) |
| title | CharField(255) | |
| columns | PositiveSmallIntegerField | default 6 |
| rows | PositiveSmallIntegerField | default 5 |
| version | PositiveIntegerField | default 1; bumped on every staff slot change |
| order | IntegerField | default 0; the lowest active board is `home_board` |
| is_active | BooleanField | default True |
| created_at / updated_at | DateTimeField | auto_now_add / auto_now |

Meta: `ordering = ['order', 'id']`. Property `slot_count = columns * rows`. Method `bump_version()`.
Phase 2 hook (not now): nullable `user` FK + `unique(user, key)` for per-profile boards.

#### 4.6 BoardSlot — table `board_slots` (S-19)
| Field | Type | Options |
|---|---|---|
| id | AutoField PK | |
| board | FK → Board | CASCADE, `related_name="slots"` |
| slot | PositiveSmallIntegerField | 1..`board.slot_count` (validated in `clean()`) |
| slot_type | CharField(10) | choices `word` / `category` / `nav` / `empty`; default `empty` |
| item | FK → Item | SET_NULL, null, blank, `related_name="board_slots"`; must be a default item (`user IS NULL`) |
| category | FK → Category | SET_NULL, null, blank, `related_name="board_slots"`; must be a default category |
| nav_target | CharField(50) | blank, default `""`; `back`, `categories`, or a `Board.key` |
| label | CharField(100) | blank, default `""`; nav tile label |
| staff_edited_at | DateTimeField | null, blank; set by the admin API; `seed_core_boards` never overwrites a slot with a value here |
| created_at / updated_at | DateTimeField | |

Meta: `ordering = ['board', 'slot']`; `UniqueConstraint(fields=['board', 'slot'], name='uniq_board_slot')` (also the lookup index). Validation in `clean()`: the reference matching `slot_type` is required and the others must be empty.
Resolution at read time (not stored): a default `item` / `category` resolves to the communicator's copy via `parent_item` / `parent_category`; deleted or inactive → `empty`.

#### 4.7 QuickSpeakSlot — table `quick_speak_slots` (S-23, `dashboard/0003_quickspeakslot` + data `0004_seed_quick_speak_slots`)
| Field | Type | Options |
|---|---|---|
| id | AutoField PK | |
| communicator | FK → User | CASCADE, null, blank, `related_name="quick_speak_slots"`; **NULL = staff default template** |
| slot | PositiveSmallIntegerField | 1..`QUICK_SPEAK_SLOTS_PRO` (6) |
| item | FK → Item | SET_NULL, null, blank, `related_name="quick_speak_slots"` |
| quick_speak | FK → QuickSpeak | SET_NULL, null, blank, `related_name="quick_speak_slots"` |
| updated_by | FK → User | SET_NULL, null, blank, `related_name="+"` |
| created_at / updated_at | DateTimeField | |

Meta: `ordering = ['communicator', 'slot']`; constraints `UniqueConstraint(fields=['communicator', 'slot'], name='uniq_communicator_qs_slot')`, `UniqueConstraint(fields=['slot'], condition=Q(communicator__isnull=True), name='uniq_default_qs_slot')` (partial, needed because NULLs are distinct in a plain unique index), `CheckConstraint(check=Q(item__isnull=True) | Q(quick_speak__isnull=True), name='qs_slot_single_ref')`.
Both `item` and `quick_speak` NULL = an explicitly cleared slot. A missing row = empty too.
Allowed references: default rows (`user IS NULL`) or rows owned by the communicator (`user = communicator`); the template (`communicator IS NULL`) may reference default rows only.
Not stored: `version` = unix seconds of the newest `updated_at` among the resolved rows; `max_slots` from settings and Pro status (D-C7).

Data migration `0004`: template rows from the current default Quick Speak order; per-communicator rows only for communicators who own at least one `QuickSpeak` row, from their combined order (D-C5). Reverse no-op.

#### 9. Migration heads (additions)
| App | Latest migration | Batch 3 (planned) |
|---|---|---|
| dashboard | `0001_initial` | `0002_board_boardslot` (S-19), `0003_quickspeakslot` (S-23), `0004_seed_quick_speak_slots` (S-23, data) |

New settings (`server/config/settings/base.py`, env defaults): `QUICK_SPEAK_SLOTS_BASIC=3`, `QUICK_SPEAK_SLOTS_PRO=6`, `BOARD_SYNC_PUSH_DELAY_SECONDS=60`.

---

## 3. Assumptions for the unanswered questions

Every row is **ASSUMED, needs user answer**. Work can start on these defaults; a different answer changes the task noted in the last column.

| # | Question | Assumed default | Changes if answered differently |
|---|---|---|---|
| Q-C2 | Do the 53 core words exist with artwork and audio? | **ASSUMED, needs user answer.** They may be missing. `seed_core_boards` reuses matching default items, creates the missing ones with the `en` word only, and prints the list of words without image or audio. It never blocks. Artwork and audio are uploaded later through the existing items page. | If the client supplies a media pack first, S-20 gets an optional `--media-dir` flag (small addition). |
| Q-C3 | Basic = 3, Pro = 6 Quick Speak slots? | **ASSUMED, needs user answer.** Yes. Enforced only on the new slots endpoints; `quick_speaks` in `categories/` stays unlimited for old builds. Slots 4-6 are kept, not deleted, when Pro lapses. | Different numbers = env change only (`QUICK_SPEAK_SLOTS_*`). "No limit" = set both to 6. |
| Q-C4 | Where do favorites and history live? | **ASSUMED, needs user answer.** On the device. No backend work in this batch. | A server-side store would be a new model and endpoints (new tasks). |
| Q-C5 | Buddy-mode profiles: same boards? | **ASSUMED, needs user answer.** Same default boards. `buddy_mode` is accepted and echoed but does not filter slots. | Separate buddy boards = `Board.buddy_mode` flag + seed of a second set (S-19/S-20/S-21 change). |
| Q-C6 | One default board set for everyone in Phase 1? | **ASSUMED, needs user answer.** Yes (D-C3). Per-communicator item copies still apply through slot resolution. | Per-profile boards = Phase 2 (`Board.user`). |
| Q-C7 | Can a communicator without a caregiver edit their own slots? | **ASSUMED, needs user answer.** Yes. With at least one active caregiver connection, only the caregiver (or staff) can edit; `can_edit` tells the app which button to show. | "Never" = drop the no-caregiver branch in S-23 `can_edit` and S-27 (one condition). |
| Q-C8 | Seed the brief's word list now or wait for AAC-specialist validation? | **ASSUMED, needs user answer.** Seed now; staff edit later from the Core Boards page (A-13 / A-15). Staff edits are protected from re-seeding by `staff_edited_at`. | Waiting only delays running S-20 in production; the code is the same. |
| Q-C9 (new) | Whose Pro status sets `max_slots`: the communicator's, or also a connected caregiver's? | **ASSUMED, needs user answer.** Either (D-C7): `communicator.is_pro or any active connected caregiver.is_pro`. Today the paywall checks the caller only, which would make the two devices disagree. | "Communicator only" = one-line change in `quick_speak_max_slots`. |
| Q-C10 (new) | May the seed create visible default categories ("Core Words", People, Food, Things, Places) when they do not exist? | **ASSUMED, needs user answer.** Yes, visible (`is_active=True`); they are real categories and current builds will list them. | "Hidden" = create "Core Words" with `is_active=False` (slots still resolve; the category list hides it). |
| Q-C11 (new) | Board titles: English only, or translated (`es`, `fr`)? | **ASSUMED, needs user answer.** English only in Phase 1 (`Board.title` plain CharField). The app shows tiles, not titles. | Translated = make `Board` a parler `TranslatableModel` in S-19 before the migration is committed. |

---

## 4. Diff for approval (vs. `docs/proposals/batch3-core-first.md` §3)

### NEW tasks
| Id | Title | Reason |
|---|---|---|
| **S-27** (server) | `PUT /api/communicator/quick-speak-slots/<slot>/` (caregiver edit, paywall, copy-on-write, push) | Split out of S-23. Model + two migrations + read endpoint already fill one session; the write path has its own permission matrix and paywall tests. |
| **S-28** (server) | Staff Quick Speak defaults API `GET/PUT /api/dashboard/admin/quick-speak-slots/defaults/` | A-14 ("Quick Speak defaults") had no backend endpoint in the original proposal. Needed so the panel can set the template; uses the `communicator IS NULL` pattern (D-C5). |
| **A-15** (admin-panel) | Core boards page: category and nav slot editing | Split out of A-13. One page with four pickers (word, category, sub-category, nav) is more than one session; A-13 ships a usable page (grid, word, empty) first. |
| **X-09** (shared) | Batch 3 env vars in `server/.env.example` and deploy-checklist entries | Same pattern as X-03 / X-06; three new settings and a seed step need an ops record. |

### CHANGED tasks
| Id | Change | Reason |
|---|---|---|
| **S-19** | Models go in `dashboard` (not `communicatior`); `nav_target` CharField instead of a `target_board` FK; `label`, `staff_edited_at`, `columns` / `rows`, `order`, `is_active` added; `buddy_mode` **not** added (Q-C5 assumption). No `Board.user`. | `communicatior` has no models or migrations; the FK cannot express `back` / `categories`; staff edits must survive re-seeding; grid size must come from the API (hand-off doc §5.1). |
| **S-20** | `--dry-run`; "Core Words" category and the four shortcut categories are found by `en` name or created; never modifies an existing item. Depends on S-19 only (Q-C2 is answered by the assumption). | Idempotency and the Q-C2 default. |
| **S-21** | `buddy_mode` echoed, not applied; `ETag` includes item/category `updated_at`; item payload includes `order`; `config_version` = max board version; `home_board` from `Board.order`. | Q-C5 default; cache correctness when a word is edited; reuse of `serialize_item_simple`. |
| **S-22** | Paths are `GET admin/boards/`, `GET admin/boards/<key>/`, `PUT admin/boards/<key>/slots/<n>/` (no `GET` per slot); version bumps only on real change; marks `staff_edited_at`; calls the S-24 helper; depends on S-19 **and S-24**. | The panel redraws from the full board; a no-op must not spam devices. |
| **S-23** | Narrowed to model + migrations + default template + `GET`. Data migration only materialises rows for communicators who own quick speaks; everyone else follows the staff template. Adds two settings and the D-C7 Pro rule. Depends on S-19 (migration numbering) instead of Q-C3. | Session size; keeps defaults centrally editable (A-14) without losing customisations. |
| **S-24** | Moves to **second** in the run order; depends on nothing (was: S-21, S-23). Defines the task and the helper; writers (S-22, S-27, S-28) call it. Broadcasts are coalesced (`BOARD_SYNC_PUSH_DELAY_SECONDS`). Payload: `communicator_id` only for per-communicator pushes. | Avoids patching three views afterwards; prevents a push storm while staff edit; `send_push_notification` cannot send a silent push (D-C8). |
| **A-13** | Scope reduced to grid preview, version, word and empty editing (category and nav moved to A-15). Uses `GET admin/items/?search=` for the word picker. | Session size. |
| **A-14** | Builds against the new S-28 endpoints (was: "depends on S-23", which had no staff endpoint). Panel on the existing Quick Speak page, with a "Pro" badge on slots 4-6. | Needs a backend to talk to. |
| **X-08** | Becomes "write the four docs after approval" (this file is the planning output). Adds the hand-off doc update (§5). | The proposal said X-08 depends on §5 answers; the assumptions in §3 unblock it. |

### REMOVED tasks
None. All of S-19..S-24, A-13, A-14 survive (some narrowed).

### Not tasks (proposals only, need a separate yes)
- Mount `boards/` and `quick-speak-slots/` under `/api/caregiver/` too, like the lightweight content views (`server/apps/caregiver/urls.py:14-17`). Not promised to the mobile developer; skip unless they ask.
- `PATCH /api/dashboard/admin/boards/<key>/` for `title` / `is_active` / `order`. Not in the brief.
- Translating `Board.title` (Q-C11).
- Phase 2 items from the brief (per-profile boards, grid sizes, progressive reveal, caregiver layout editing, category-first option, more pages).

---

## 5. Hand-off doc (`mobile-integration-batch3.md` v0.2): every difference

Apply these in X-08 and bump the doc to 0.3 with a change-log row. The shared Claude Doc must get the same edits.

| § | v0.2 says | This plan | Kind |
|---|---|---|---|
| 5.1 | item payload `{id, word, color, image_icon, speak}` | adds `order` (same shape as `categories/<id>/items/`, exactly as §5.1's own table says) | additive clarification |
| 5.1 | `buddy_mode` query "when omitted, the profile setting is used" | accepted and echoed as `is_buddy_mode`; **does not change the slots** in Phase 1 (Q-C5) | clarification |
| 5.1 | `config_version` and board `version` both 4 | `config_version` = max of the board versions; boards can differ | clarification |
| 5.3 | `can_edit` true for "a connected caregiver or staff" | also true for a communicator with **no** caregiver (Q-C7). Communicators with a caregiver stay read-only | behaviour change |
| 5.3 | `version: 7` (small counter) | unix-seconds integer (for example `1765102530`); still "newer than cache" | clarification |
| 5.3 | `is_pro` not defined | `communicator.is_pro` **or** any connected caregiver's Pro (Q-C9) | new rule |
| 5.4 | 403 "caller is not a connected caregiver" | same, plus the no-caregiver communicator exception; message text fixed: "Only a connected caregiver can edit Quick Speak slots." | behaviour change |
| 5.4 | 404 "item or Quick Speak is not on this communicator's board" | defined: default rows or rows owned by the communicator, active, not deleted (same set `search/` returns) | clarification |
| 5.4 | — | the first edit copies the default template into the profile (other slots keep their current values); invisible to the app | note |
| 5.5 | payload always has `communicator_id` | present only for a per-communicator Quick Speak edit; board edits and default-template edits are broadcasts without it | shape change (additive key becomes optional) |
| 5.5 | "staff publish a new board version, to all users" | staff slot saves bump the version at once; the broadcast push is coalesced and may arrive up to about 60 s later; also sent when staff change the Quick Speak **defaults** (scope `quick_speak_slots`, no `communicator_id`) | clarification |
| 5.5 | — | APNs headers `apns-push-type: background`, `apns-priority: 5`, `content-available: 1`; Android priority high | detail the app needs for background handling |
| 6 | slot maps | unchanged; add "Core Words" as the category that holds the seeded words, and that People / Food / Things / Places are matched by English name | note |
| 9 #8 | "A communicator sees no Edit button and the API returns 403" | true only when the communicator has a caregiver; a solo communicator sees Edit (Q-C7) | test change |
| 10 | 5 open questions | add Q-C9 (whose Pro), Q-C10 (visible seed categories), Q-C11 (board titles English only); mark Q-C2..Q-C8 with the assumed defaults | list change |
| Stage 1 exit | — | the test accounts: one Basic pair, one Pro pair where the **caregiver** is Pro and the communicator is not (to exercise D-C7) | note |

Nothing promised in v0.2 is removed; two behaviours change (`can_edit` for solo communicators, optional `communicator_id` in the push), both before the endpoints are live.

---

## 6. Summary

- **Tasks:** server 8 (S-19, S-20, S-21, S-22, S-23, S-24, S-27, S-28), admin-panel 3 (A-13, A-14, A-15), shared 2 (X-08, X-09). Run order: backend S-19, S-24, S-20, S-21, S-22, S-23, S-27, S-28; dashboard A-13, A-15, A-14 (starts at once against the contract).
- **New endpoints:** 9. Mobile: `GET boards/`, `GET boards/<key>/`, `GET quick-speak-slots/`, `PUT quick-speak-slots/<slot>/`. Staff: `GET admin/boards/`, `GET admin/boards/<key>/`, `PUT admin/boards/<key>/slots/<slot>/`, `GET admin/quick-speak-slots/defaults/`, `PUT admin/quick-speak-slots/defaults/<slot>/`. Plus one silent push type `board_updated`. No existing endpoint changes.
- **New models:** 3 (`Board`, `BoardSlot`, `QuickSpeakSlot`) in `dashboard`; migrations `0002`, `0003`, `0004` (data). New settings: `QUICK_SPEAK_SLOTS_BASIC`, `QUICK_SPEAK_SLOTS_PRO`, `BOARD_SYNC_PUSH_DELAY_SECONDS`. No new dependency.
- **Open questions:** Q-C2..Q-C8 with the requested defaults, plus new Q-C9 (whose Pro sets `max_slots`), Q-C10 (visible seed categories on current builds), Q-C11 (board titles English only). All marked "ASSUMED, needs user answer".
- **Mobile compat:** additive only. Two things current builds can notice: up to five new default root categories after `seed_core_boards` (Q-C10) and a new silent data push type (confirm live builds ignore it).
- **Hand-off doc:** 15 differences listed in §5; bump to 0.3 after approval.
