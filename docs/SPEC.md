# ChatterBee — System Specification (as-built)

Status: documents the system **as it exists today** (read from code on 2026-12-06). It is not a redesign.
Text marked "Batch 2 (planned)" describes approved changes (`docs/TASKS.md` Batch 2) that are **not implemented yet**. The marker is removed once a task is reviewed and set to `[x]`.
Text marked "Batch 3 (planned)" describes the core-first AAC redesign approved on 2026-12-07 (`docs/TASKS.md` Batch 3; design in `docs/proposals/batch3-plan.md`, client brief analysis in `docs/proposals/batch3-core-first.md`, mobile hand-off in `docs/proposals/mobile-integration-batch3.md`). Summary in §4.3 / §4.4 / §4.6, rules in §6 items 14-23, questions in §0 (Q-C2..Q-C11), settings and deploy notes in §10.
Companion docs: `docs/API_CONTRACT.md`, `docs/DB_SCHEMA.md`, `docs/TASKS.md`.
All `file:line` references are relative to the repo root.

---

## 0. Open questions (answer these first; defaults are used until answered)

| # | Question | Default used until answered |
|---|---|---|
| Q1 | Which endpoints does the shipped mobile app actually call? There is no mobile code in this repo. | Treat **every non-admin endpoint** (everything outside `/api/dashboard/admin/*` and `/api/notification/admin*`) as mobile-used and backward-compat sensitive. |
| Q2 | `/api/auth/social-auth/` accepts a bare email and issues JWTs without verifying any Google/Apple/Facebook token (see K-S1). Which providers does the mobile app use, and can it send an ID token? | Keep the endpoint as-is until the mobile team confirms; any fix that **requires** a new field is a breaking change and needs a coordinated mobile release. |
| Q3 | Is `/api/auth/create_bulk_users/` (anonymous, creates superusers) used by anyone? | Assume it is a leftover dev tool and not used by the mobile app or admin panel. |
| Q4 | Intended free-tier caregiver limit: 1 connected communicator or 2? Code disagrees with itself (K-B11). | 1 (what `/api/auth/connections/` reports). |
| Q5 | Should a RevenueCat `CANCELLATION` (auto-renew turned off) remove Pro immediately, or only at `EXPIRATION`? | **Answered 2026-12-06:** Pro is kept until the paid period ends. Planned in S-16 (Batch 2, see §3.9). Current behaviour (immediate) stays until S-16 ships. |
| Q6 | Should the admin-panel Notifications page be wired to the existing admin notification endpoints (send-immediate, schedule, unified list)? It currently shows mock data. | **Answered 2026-12-06:** yes. These pushes reach the same devices as the voice notifications (content/sentence pressed), so take extra care. Planned in S-14, S-15, A-11 and A-12 (Batch 2, see §3.8). |
| Q7 | Is the admin-panel `/register` page meant to exist? It only simulates a signup. | **Answered 2026-12-06:** no; delete it (A-03, Batch 2). |
| Q8 | Which languages must be editable from the admin panel? Backend supports `en`, `es`, `fr`; admin forms offer `en`/`es` for content and only `en` for legal pages/FAQ. | No change. |
| Q9 | Is a RevenueCat webhook Authorization secret configured in the RevenueCat dashboard? Backend does not check one (K-S3). | Unknown; must be confirmed before adding a check (adding a check without the secret configured would drop all webhook events). |
| Q10 | Is `POST /api/auth/connections/switch/` supposed to let a **communicator** obtain a **caregiver's** tokens? (K-S10) | **Answered 2026-12-06 (decision 1, strict, no grace period):** no. A communicator can never switch to a caregiver. A caregiver can switch into a connected communicator and back to their own caregiver account. Denials return 403 Envelope A. Planned in S-17 (Batch 2, see §3.1). Current behaviour stays until S-17 ships. |
| Q11 | Security hold on `admin-panel/init` and `admin-panel/postcss.config.mjs` — when is it lifted? | **Answered 2026-12-06:** the hold is lifted. Run the CLAUDE.md pre-run check before any npm/next command. A clean reinstall is planned in X-04. |
| Q12 | Two plan seeders disagree. `manage.py seed_subscription_plans` uses monthly entitlement `ChaterBee_Pro`, product `chatterbee_monthly_sub:monthly`, and `max_profiles` 1/5/10. `POST /api/subscription/revenuecat/setup/plans/` (`server/apps/subscription/revenuecat_views.py:271-337`) uses `premium` / `chatterbee_pro_monthly` and leaves `max_profiles` at 1. Which values are live in production and in RevenueCat? | Treat the management command as the source of truth. Do not run the setup endpoint. |
| Q13 | Which `app_user_id` does the mobile app send to RevenueCat and to `link-user` (the Django user id, the email, or a RevenueCat anonymous id)? The code cannot answer this. | Observe mode: S-10 checks ownership and logs the outcome by category but does not enforce it (`REVENUECAT_ENFORCE_OWNERSHIP=False`). The S-18 report counts the stored id types. Turn enforcement on only once the live ids are known to be Django ids or emails. |
| Q14 | How does the mobile app handle pushes with data `{"type": "notification"}` (admin broadcasts and scheduled sends)? Are they spoken aloud on communicator devices the way voice notifications (`event: content_spoken|sentence_built`) are? | Non-blocking for Batch 2 work. **Must be answered before the first real broadcast** to users (A-12 tests use a staff test account only). Batch 3 adds a second data-push type, `{"type": "board_updated"}` (silent, §3.7); confirm live builds ignore it too (X-09). |

Batch 3 questions (core-first AAC redesign). Every default below is **assumed 2026-12-07, confirm**: the user approved the plan with these defaults so work can start; a different answer changes the task named in the last column. Q-C1 (the client brief itself) is answered by the approval.

| # | Question | Default used until answered (assumed 2026-12-07, confirm) | Changes if answered differently |
|---|---|---|---|
| Q-C2 | Do the 53 core words exist in the library with artwork and audio? | They may be missing. `seed_core_boards` (S-20) reuses matching default items by English word, creates the missing ones with the `en` word only, and prints the list of words without image or audio. It never blocks. Artwork and audio are uploaded later through the existing items page. | If the client supplies a media pack first, S-20 gets an optional `--media-dir` flag (small addition). |
| Q-C3 | Basic = 3, Pro = 6 Quick Speak slots? | Yes (`QUICK_SPEAK_SLOTS_BASIC=3`, `QUICK_SPEAK_SLOTS_PRO=6`). Enforced only on the new slots endpoints; `quick_speaks` in `categories/` stays unlimited for old builds. Slots 4-6 are kept, not deleted, when Pro lapses. | Different numbers = env change only. "No limit" = set both to 6. |
| Q-C4 | Where do favorites and history live? | On the device. No backend work in this batch. | A server-side store would be a new model and endpoints (new tasks). |
| Q-C5 | Buddy-mode profiles: same core boards? | Same default boards. `buddy_mode` is accepted and echoed (`is_buddy_mode`) but does not filter slots (S-21). | Separate buddy boards = `Board.buddy_mode` flag + a second seeded set (S-19 / S-20 / S-21 change). |
| Q-C6 | One default board set for everyone in Phase 1? | Yes (D-C3). Per-communicator item copies still apply through slot resolution. | Per-profile boards = Phase 2 (`Board.user`). |
| Q-C7 | Can a communicator without a caregiver edit their own Quick Speak slots? | Yes. With at least one active caregiver connection, only the caregiver (or staff) can edit; `can_edit` tells the app which button to show (S-23, S-27). | "Never" = drop the no-caregiver branch in `can_edit` and S-27 (one condition). |
| Q-C8 | Seed the brief's word list now or wait for AAC-specialist validation? | Seed now; staff edit later from the Core Boards page (A-13 / A-15). Staff edits are protected from re-seeding by `BoardSlot.staff_edited_at`. | Waiting only delays running S-20 in production; the code is the same. |
| Q-C9 | Whose Pro status sets `max_slots`: the communicator's, or also a connected caregiver's? | Either (D-C7): `communicator.is_pro or any active connected caregiver.is_pro`. Today the paywall checks the caller only, which would make the two devices disagree. | "Communicator only" = one-line change in `quick_speak_max_slots`. |
| Q-C10 | May the seed create visible default categories ("Core Words", People, Food, Things, Places) when they do not exist? | **Answered 2026-12-07: hidden.** `seed_core_boards` creates "Core Words" and any missing "Things" / "Places" root categories with `is_active=False` (the only "not listed" mechanism the `Category` model has; DB_SCHEMA §4.2), so they do not appear in `categories/` or `content/` on live builds. Boards still resolve: word slots never check the item's category, category slots ignore the category's `is_active` (only `is_deleted` empties them), and `categories/<id>/items/` / `sub-categories/<id>/items/` open a hidden default category that an active board slot references. "People" / "Food" are expected to exist; if missing they are created visible (confirmed 2026-12-07). Existing categories are never modified. | Done in S-20 (seed) and S-21 (resolution, item endpoints). |
| Q-C11 | Board titles: English only, or translated (`es`, `fr`)? | English only in Phase 1 (`Board.title` plain CharField). The app shows tiles, not titles. | Translated = make `Board` a parler `TranslatableModel` in S-19 before the migration is committed. |

### 0.1 Batch 2 decisions (approved 2026-12-06)

| # | Decision |
|---|---|
| Decision 1 | Account switch is **strict**, with no grace period (Q10, S-17). Caregivers who are switched into a communicator when S-17 deploys get one 403 on switch-back and must log in again. |
| D5 | No unique constraint on `UserSubscription.revenuecat_user_id`. Races are handled with row locks in S-10. |
| D6 | OTP lockout uses the Django cache (no model field): 5 failed attempts, then 900 s, returned as 400 `errors.otp` (S-13). |
| D7 | The email change stores the pending address in a new nullable field `UserProfile.temp_email` (S-12). |
| D8 | The admin-panel `/register` page and its component are deleted (A-03). |
| D9 | The admin panel stores the refresh token in a JS-set cookie (`SameSite=Strict`, `Secure` on https), next to the access token (A-04). There are no HttpOnly cookies, because the API returns tokens in JSON. |
| D10 | The subscription stat cards read `GET /api/dashboard/admin/users/stats/`. The "Paid" card becomes "Canceled" (A-07). |
| D11 | Secret rotation (for example the `VERCEL_OIDC_TOKEN` from K-S15, and any credential present on a machine that ran the removed admin-panel payload) is an ops action. It is on the deploy checklist (§9.2), not in TASKS.md. |
| D12 | The admin panel gets no test runner in Batch 2. Checks are lint, build and manual steps. |

### 0.2 Batch 3 design decisions (approved 2026-12-07, `docs/proposals/batch3-plan.md` §0)

| # | Decision |
|---|---|
| D-C1 | New models `Board`, `BoardSlot`, `QuickSpeakSlot` live in `server/apps/dashboard/models.py` (tables `boards`, `board_slots`, `quick_speak_slots`), migrations `dashboard/0002`..`0004`. Mobile read views go in `server/apps/communicatior/`, staff views in `server/apps/dashboard/` (where every staff content API already lives). `communicatior` keeps having no models. |
| D-C2 | Slots reference **default** `Item` / `Category` rows (`user IS NULL`). At read time a slot resolves to the communicator's **active, non-deleted** copy (`parent_item` / `parent_category`) when one exists, as the content API does; a deleted or inactive copy falls back to the default (S5, approved 2026-12-07, same rule for words and categories). A missing or deleted default, or an inactive default **item**, resolves to `type: "empty"` in the same position; neighbours never shift. An inactive default **category** still resolves (Q-C10: `is_active=False` hides a category from the list, not from boards). |
| D-C3 | One default board set for everyone in Phase 1 (Q-C6). No `Board.user`; Phase 2 adds a nullable `user` FK + `unique(user, key)`. |
| D-C4 | `Board.version` bumps on every real staff slot change and on every Django-admin save that changes a board field (`is_active`, `title`, `order`, `columns`, `rows`), each with a `boards` push; a no-change save does nothing, a new board only pushes (B1, approved 2026-12-07). The app-facing `config_version` is the SUM of the versions of all boards (active and inactive), so it only increases and any board edit changes it; the board `ETag` includes every board's `key:version:is_active`; the `boards` push carries the sum. Boards are deactivated, never deleted. The `board_updated` broadcast push is coalesced (at most one per `BOARD_SYNC_PUSH_DELAY_SECONDS`, default 60 s). Per-communicator Quick Speak pushes go out immediately. No draft/publish state. |
| D-C5 | Quick Speak defaults use the `user IS NULL` pattern: `QuickSpeakSlot.communicator IS NULL` rows are the staff-managed template (A-14 / S-28). A communicator with no slot rows follows the template; the first edit copies the template into the communicator's rows (copy-on-write) and then applies the change. |
| D-C6 | Quick Speak `version` = `int(max(updated_at).timestamp() * 1000)` (unix **milliseconds**, S2, approved 2026-12-07; was seconds) over the resolved slot rows (0 when none): a monotonic integer, no extra model. |
| D-C7 | The Pro check for Quick Speak slots is per communicator: `is_pro = communicator.is_pro or any active connected caregiver.is_pro` (Q-C9), so both devices agree on `max_slots`. |
| D-C8 | The silent sync push is a new Celery task sending an FCM **data-only** message (no `notification` block, APNs `content-available: 1`, `apns-push-type: background`) and never creates a `Notification` row. `send_push_notification` cannot be reused because it always needs a row and builds an alert. |
| D-C9 | New settings in `server/config/settings/base.py` with env defaults: `QUICK_SPEAK_SLOTS_BASIC=3`, `QUICK_SPEAK_SLOTS_PRO=6`, `BOARD_SYNC_PUSH_DELAY_SECONDS=60` (§10.1). |
| D-C10 | Tests as Batch 1 and 2: `python manage.py test` on in-memory SQLite, Celery eager, `firebase_admin.messaging.send_each_for_multicast` mocked, `NotificationService` untouched. Partial unique constraints are supported on SQLite and PostgreSQL. |

---

## 1. Product summary

ChatterBee is an AAC-style (augmentative and alternative communication) app. A **communicator** taps picture buttons ("items") arranged in **categories / sub-categories**, plus a strip of **quick-speak** phrases; the app speaks the word (device TTS or an uploaded audio file per language). A **caregiver** connects to one or more communicators (invitation flow), customises their boards, schedules **activities**, and receives push notifications when the communicator presses buttons or builds sentences. A paid tier (**ChatterBee Pro**, via RevenueCat in-app purchases) unlocks custom image uploads and more connected profiles. Staff manage the default content, users, subscriptions and legal pages from a **super-admin panel**.

Repo contents:
- `server/` — Django 5.2 + DRF REST API at `https://api.chatterbeeapp.com` (Docker, Gunicorn, Nginx, PostgreSQL 15, Redis, Celery worker + beat).
- `admin-panel/` — Next.js 16 App Router super-admin dashboard (JavaScript, Tailwind 4, Mantine 5), deployed on Vercel. Base URL is hard-coded to `https://api.chatterbeeapp.com` (`admin-panel/src/components/lib/api.js:6`). Vercel is no longer used: once all work is done, the panel will be self-hosted on a Hostinger VPS (CLAUDE.md). Batch 2 (planned, A-02): base URL from `NEXT_PUBLIC_API_BASE_URL`, with the current URL as fallback.
- The mobile app (iOS/Android) is **not** in this repo but uses the same API.

---

## 2. User roles

| Role | How it is represented | Can do |
|---|---|---|
| Anonymous | no JWT | Register, login, OTP flows, social-auth, read legal pages / FAQ list / support info / plans, register an FCM token, call the RevenueCat webhook. (Also several endpoints that should not be anonymous — see Known issues.) |
| Communicator (end user) | `UserProfile.role = 'communicator'` (`server/apps/accounts/models.py:135-138`) | Use boards (categories/items/quick-speaks; default + own copies), buddy mode, speech mode, activities, accept/reject caregiver invitations, notification preferences, subscription (Pro). |
| Caregiver | `UserProfile.role = 'caregiver'` | Everything a user can do, plus: invite communicators, list/disconnect connections, view/customise a connected communicator's board, create own content, create activities for a communicator, switch into a connected communicator's account (receives that user's tokens), update a communicator's `buddy_mode`/`speech_mode`. Batch 2 (planned, S-17): only caregivers can start a switch; a caregiver who has switched into a communicator can switch back to their own account. A communicator can never switch to a caregiver (§3.1). |
| Staff / super-admin | `User.is_staff = True` (DRF `IsAdminUser`) — superusers are also staff | All `/api/dashboard/admin/*` endpoints, admin notification endpoints, Django admin at `/admin/`. Exempt from the per-user throttle (`server/apps/core/throttling.py:4-12`). Login returns `role: "superadmin"` when the request looks like it comes from the admin portal (`server/apps/accounts/views/auth_views.py:162-182`). A superuser may switch into any account (`server/apps/accounts/views/inviation_views.py:375`). |

Notes:
- `role` is nullable; staff accounts typically have `role = null`.
- There is no separate "admin" role model; admin-ness is only `is_staff`.
- "Pro" is a computed flag `User.is_pro` → `UserSubscription.is_pro` (`server/apps/accounts/models.py:62-66`, `server/apps/subscription/models.py:69-76`): true when status is `active`/`trialing` and the plan is monthly/yearly or entitlements are non-empty.

---

## 3. Cross-cutting behaviour

### 3.1 Auth flow (JWT)
- Auth class: SimpleJWT `JWTAuthentication`, header `Authorization: Bearer <access>` (`server/config/settings/base.py:124-128`, `:108`).
- Lifetimes: access **7 days**, refresh **30 days**, refresh rotation on, blacklist after rotation on, `UPDATE_LAST_LOGIN = False` (`server/config/settings/base.py:99-113`).
- Default permission is **AllowAny** (`server/config/settings/base.py:148-150`); every view sets its own permission or is public.
- Registration: `POST /api/auth/communicator/register/` or `/caregiver/register/` creates an **inactive** user + profile with role, sends a 4-digit OTP by email (Mailgun), valid 10 min (`server/apps/accounts/serializers.py:48-86`). `POST /api/auth/verify-email/` activates the user and returns tokens.
- Login: `POST /api/auth/login/` (email + password, case-insensitive email). Blocked → 403; soft-deleted with correct password → 401 "deactivated"; inactive with correct password → 401 "verify your email" (`server/apps/accounts/views/auth_views.py:111-208`).
- Password reset: `reset-request` → OTP email → `reset-verify-otp` (checks only) → `reset-confirm` (sets password, marks OTP used, **re-activates and un-deletes** soft-deleted users) (`server/apps/accounts/serializers.py:351-397`).
- Logout: blacklists the posted `refresh` token.
- Token refresh: SimpleJWT `TokenRefreshView` at `/api/auth/token/refresh/`.
- dj-rest-auth / allauth (incl. `allauth.socialaccount.providers.google`) are installed (`server/config/settings/base.py:43-48`) but **none of their URLs are routed**. Social login is the custom `POST /api/auth/social-auth/` which trusts the client-supplied email (see K-S1).
- Account switching: `POST /api/auth/connections/switch/` returns fresh tokens for a connected user.
  - **Batch 2 (planned, S-17; decision 1, strict, no grace period):**
    - Caregiver → communicator: allowed only with an active `ProfileConnection(caregiver=caller, communicator=target)`. The issued refresh and access tokens carry the claim `acting_caregiver_id`.
    - Switch back: allowed only to the caregiver named in the caller's `acting_caregiver_id` claim. Plain caregiver tokens are issued, and no active connection is needed.
    - A token with the claim may also switch to another communicator connected to that caregiver; the claim is kept.
    - Every other combination returns 403 Envelope A (`error_code: "PERMISSION_DENIED"`), including communicator → caregiver with the communicator's own login token.
    - Superuser behaviour and the success shape are unchanged.
- OTP lockout (**Batch 2, planned, S-13**): after 5 wrong codes for one user and purpose, unused OTPs are burned and every code (including the correct one) is refused for 900 s. The counter is in the Django cache. Settings `OTP_MAX_FAILED_ATTEMPTS` and `OTP_LOCKOUT_SECONDS`.
- Email change (**Batch 2, planned, S-12**): `profile/update/` with a new email stores it in `UserProfile.temp_email` and mails a 4-digit OTP to the **new** address via Mailgun. `profile/verify-email-change/` applies it and notifies the old address.
- API docs (`/api/schema/`, `/api/docs/swagger/`, `/api/docs/redoc/`, `/`, `/api/`) are behind HTTP Basic auth with `DOCS_USERNAME`/`DOCS_PASSWORD` (`server/config/urls.py:43-86`, `server/config/utils/decorators.py`).

### 3.2 Response envelopes (there are several — clients must handle each)
1. **Envelope A** — `apps/setting/utils/mixins.py` `BaseResponseMixin` (most mobile endpoints and admin content endpoints):
   `{"success": true, "message": "...", "timestamp": "<iso>", "status_code": 200, "data": ...}`; errors add `error_code` and `errors`.
2. **Envelope B** — a second `BaseResponseMixin` re-defined inside `server/apps/dashboard/views.py:804-825`, used by admin stats/users/subscriptions views: `{"success": true, "message": "...", "data": ...}` (no `timestamp`/`status_code`); errors `{"success": false, "message": "...", "errors": ...}`.
3. **Envelope C** — hand-built in `apps/setting/views.py`: `{"success": ..., "message": "...", "data": ...}`.
4. **Raw** — no envelope: notification admin function views, `verify-email`, `profile/update/`, `profile/verify-email-change/`, `token/refresh/`, `create_bulk_users/`, `revenuecat/setup/plans/`, RevenueCat webhook (plain text).
5. **DRF default errors** `{"detail": "..."}` — for views declared `class X(APIView, BaseResponseMixin)` the DRF `APIView.handle_exception` wins in the MRO, so auth failures and uncaught errors are DRF-style, not Envelope A (see K-B10).

### 3.3 Throttling
`StaffExemptUserThrottle` (user 1000/day, staff exempt) + `AnonRateThrottle` (anon 20/min) globally (`server/config/settings/base.py:129-136`); auth endpoints override with anon-only throttle. Cache backend is Redis.

### 3.4 Translations (django-parler)
- `PARLER_LANGUAGES`: `en`, `es`, `fr`; fallback `en`; `hide_untranslated = False` (`server/config/settings/base.py:205-215`).
- Translated fields: `Category.name/speak`, `Item.word/speak`, `QuickSpeak.word/speak`, `AppSetting.title/content` (audio files are per-language).
- Clients pass `lang` as query param (GET) or form/body field (writes). Serializers collapse `translations` to the requested language with prefix/first-available fallback (`server/apps/dashboard/serializers.py:74-91`). Lightweight content endpoints return flat `name`/`word` strings instead.

### 3.5 Files / media
Uploaded images (`image_icon`, `avatar`) and audio (`speak`) are stored under `MEDIA_ROOT` and served by Nginx at `/media/` (`server/nginx/sites-available/chatterbee.conf:74-85`). Nginx `client_max_body_size 50M`. Serializers return absolute URLs and return `null` when the file is missing on disk (`server/apps/dashboard/utils.py:4-16`).

### 3.6 Celery / beat
- Broker and result backend: Redis (`REDIS_URL`) (`server/config/settings/base.py:237-255`). Worker and beat run as separate containers (`server/docker-compose-prod.yml:19-44`).
- Beat schedule (static, in code): `process-scheduled-notifications` every minute (`server/config/celery.py:16-21`). `django_celery_beat` is installed but the code-defined schedule is used (no `DatabaseScheduler` configured).
- Tasks (`server/apps/notificaiton/tasks.py`): `send_push_notification` (Firebase multicast, de-duplicated tokens per device type, deactivates failed tokens), `send_email_notification` (Mailgun — currently broken, K-B5), `process_scheduled_notifications`, `send_scheduled_notification`.
- If the broker is unreachable, `NotificationService` falls back to running the push task synchronously (`server/apps/notificaiton/services/notification_service.py:55-66`).

### 3.7 Firebase push
Firebase Admin initialised at task-module import from `FIREBASE_CREDENTIALS_JSON` (raw or base64) or `FIREBASE_CREDENTIALS_PATH` (`server/apps/notificaiton/tasks.py:19-102`). Devices register tokens via `POST /api/notification/fcm-tokens/`. iOS gets an APNs alert payload with `badge=1`, `sound=default`.

**Batch 3 (planned, S-24): silent sync push `board_updated`.** A second, separate push path: Celery task `send_board_sync_push(user_ids, data)` behind the helper `notify_board_updated(scope, communicator_id=None, version=None, user_ids=None)` (`server/apps/notificaiton/services/sync_push.py`). It sends a **data-only** FCM message (`{"type": "board_updated", "scope": "boards" | "quick_speak_slots", "version": "<int>"}`, plus `"communicator_id"` only for a per-communicator Quick Speak edit), with no `notification` block, APNs `content-available: 1` / `apns-push-type: background` / `apns-priority: 5`, Android priority high. It creates no `Notification` row, is never spoken, and is not counted in the admin history. Users with `push_enabled=False` are skipped; failed tokens are deactivated as today. Per-communicator pushes are immediate; broadcasts (staff board or default-template edits) are coalesced to at most one per scope every `BOARD_SYNC_PUSH_DELAY_SECONDS` (60 s). On receipt the app refetches boards or Quick Speak slots with `If-None-Match`. Contract: API_CONTRACT §9.6.

### 3.8 Notification pipeline
`NotificationService.send_notification(user_id, title, message, notification_types, data)` (`server/apps/notificaiton/services/notification_service.py:11-86`): filters channels by `UserNotificationPreference.<type>_enabled`, de-duplicates identical title+message to the same user within 2.5 s (Redis cache), creates **one** `Notification` row (type `in_app` if requested), queues push and/or email.
Triggers in code: invitation sent/accepted/rejected, profile updated, content pressed, sentence built, activity created/status changed, admin send-immediate, admin scheduled.

"Voice notifications" are the `content/pressed/` and `sentence/pressed/` pushes. Their data carries `event: content_spoken|sentence_built`, and the app speaks them on the device; there is no audio field. Admin broadcasts and scheduled sends go through the same `NotificationService` and the same Celery queue, to the same devices.

**Batch 2 (planned, S-14 and S-15): admin campaigns.**
- Every admin send is a `ScheduledNotification` campaign:
  - send-immediate creates one with `is_immediate=True` and `scheduled_at=now`, then enqueues `send_scheduled_notification`;
  - schedule creates one that beat picks up every minute.
  - The request never runs the fan-out. If the broker is down, the campaign stays `pending` and beat sends it.
- The fan-out calls `NotificationService.send_notification(..., scheduled_notification=<campaign>, push_queue=settings.ADMIN_NOTIFICATION_QUEUE)` once per target user:
  - one inbox row per user;
  - preferences and the 2.5 s dedup apply;
  - `sent_count` counts users who got an inbox row.
  The new keyword arguments default to today's behaviour, so other callers (including the voice notifications) are unchanged.
- Recipient types: `all`, `specific`, and (new) `caregivers` and `communicators` (by `profile.role`).
- Admin `data` must not contain the voice-event keys `event`, `word`, `sentence`, `communicator_id`, `communicator_name`, `content_type`, `content_id` (400). The admin panel sends no custom data. Pushes carry data `{"type": "notification"}`.
- History (unified list) shows each campaign once with real counts and creator. Stats count only admin campaigns, plus legacy rows whose `created_by` is staff.
- Delete endpoints are unchanged; the admin panel does not expose them (they remove rows from users' inboxes).

Notification risks recorded for Batch 2 (reviewer checks each):
1. `NotificationService` is shared by every push path. The new keyword arguments must be optional, with byte-identical default behaviour (S-14 regression tests on the pressed endpoints).
2. Queue contention: a large broadcast shares the Celery queue with voice pushes and can delay them. Mitigation: `ADMIN_NOTIFICATION_QUEUE` plus an optional separate worker (deploy checklist).
3. Today's send-immediate loops over users inside the request, and production runs a single sync Gunicorn worker (`server/docker-compose-prod.yml:17`), so a broadcast can block the whole API. S-15 moves it to Celery.
4. Spoofing: an admin `data` payload could imitate a voice event. Reserved keys are rejected (S-15).
5. Communicator devices may speak broadcasts aloud (Q14). A-12 asks for confirmation on non-specific targets; no real broadcast before Q14 is answered.
6. The 2.5 s dedup in `NotificationService` may skip a user who just got an identical message. Skipped users are not counted as failed.
7. The email channel is broken (K-B5). A-12 offers push and in_app only.
8. `delete/` and `bulk-delete/` remove inbox rows and mix the id spaces of scheduled and inbox ids. They are kept as-is and not used by the panel.
9. The JSON `__contains` filter (unified list, type filter) cannot be tested on SQLite.
10. Fewer duplicate inbox rows (K-B6, K-B7), so users may see a lower unread count after the change. This is intended.

### 3.9 RevenueCat subscriptions
- Plans in `SubscriptionPlan`; public list at `GET /api/subscription/revenuecat/plans/`.
- The mobile app pushes RevenueCat customer info to `POST/PUT /api/subscription/revenuecat/link-user/`; server trusts `has_active_subscription`, `period_type`, `product_id` from the client (K-S4).
- Webhook `POST /api/subscription/webhooks/revenuecat/` (CSRF-exempt, no auth): `INITIAL_PURCHASE`/`RENEWAL`/`NON_RENEWING_PURCHASE` → active/trialing; `CANCELLATION`/`EXPIRATION` → `canceled`, entitlements cleared; `UNCANCELLATION` → active. Other event types are ignored. Matches user by `revenuecat_user_id`, then numeric Django user id, then email; otherwise stores an anonymous `UserSubscription(user=NULL)` that `link-user` later claims (`server/apps/subscription/revenuecat_views.py:356-577`).
- Pro gates: custom image upload (`/api/caregiver/content/create-item/` with image, `/content/upload-custom-image/`), activity image upload, number of connected profiles (`SubscriptionPlan.max_profiles`, `-1` = unlimited).
- **Batch 2 (planned, S-16; Q5): cancellation keeps Pro until the paid period ends.**
  - `CANCELLATION` sets `canceled_at`, updates `current_period_end` from `expiration_at_ms`, and keeps `status` and entitlements. A CANCELLATION whose expiry is already past (refund) is treated as `EXPIRATION`.
  - `EXPIRATION` is unchanged.
  - `UNCANCELLATION` clears `canceled_at` and keeps entitlements when the event carries none.
  - Purchase and renewal events clear `canceled_at`.
  - `is_pro` is also false when `canceled_at` is set and `current_period_end` has passed. Subscriptions that were never cancelled keep the current rule, so a missed RENEWAL webhook does not remove Pro.
  - The status endpoint adds `canceled_at`.
- **Batch 2 (planned, S-10; Q13): `link-user` ownership check.**
  - With `REVENUECAT_API_KEY` set, the server checks that the RevenueCat subscriber belongs to the caller: the requested id, `original_app_user_id` or an alias matches the caller's Django id or email, or the caller already stores the id.
  - `REVENUECAT_ENFORCE_OWNERSHIP=False` (default, observe mode) only logs the outcome by category. When `True`, an unproven id is not linked (`linked: false`).
  - All modes: the ownership check and row creation run under a lock on the caller's `User` row (no IntegrityError on the first link).
  - S-18 adds a read-only `revenuecat_id_report` command to measure the id types in production before enforcement is turned on.

### 3.10 Email
Mailgun HTTP API (`server/apps/accounts/utils/mailgun_service.py`) for OTP emails (templates `server/templates/accounts/otp_email.{txt,html}`). The email-change flow uses Django `send_mail` with `DEFAULT_FROM_EMAIL`, but no SMTP settings are configured (K-B2). Batch 2 (planned, S-12): the email change uses Mailgun only (OTP to the new address, notice to the old one), and `send_mail` is removed from that flow.

---

## 4. Features per Django app (`server/apps/`)

### 4.1 `accounts` (routed at `/api/auth/`)
- Custom `User` (email login, soft delete, block), `OTP`, `UserProfile` (role, names, profile_type child/adult, buddy_mode, speech_mode, voice_type, avatar, is_profile_completed), `ProfileConnection` (caregiver↔communicator), `Invitation`.
- Profile auto-created by `post_save` signal (`server/apps/accounts/models.py:199-209`).
- Endpoints: register (2 roles), verify email, resend OTP, login, logout, token refresh, password reset (3 steps), change password, soft delete account, permanent delete account, profile get/update (2 variants), email change + verify, social auth, bulk test-user seeding, invitations (send/accept/reject/list), connections (list/disconnect/stats/switch), caregiver updates a communicator's settings.
- Business rules:
  - Email is unique, stored lower-case.
  - Only caregivers send invitations; target must be an existing communicator; no duplicate pending invite; no invite if already connected; plan limit on active connections (`server/apps/accounts/serializers.py:769-836`).
  - Only the invited communicator (by email match) can accept; accept creates/reactivates `ProfileConnection` and links it to the invitation.
  - Only the caregiver can disconnect; disconnect sets `is_active=False` and invitation status `disconnected`.
  - `ListConnectionsView` only returns connections whose invitation is `accepted` (`server/apps/accounts/views/inviation_views.py:232-236`), so seeded connections without an invitation are hidden.
  - Soft delete sets `is_deleted`, `is_active=False`; password reset restores.
  - Permanent delete hard-deletes the user (cascades).

### 4.2 `caregiver` (routed at `/api/caregiver/`; no models)
- Mounts the 4 lightweight content endpoints (same views as communicator).
- Customization: copy all defaults (admin + caregiver-authored) into per-communicator copies (`parent_*` links), repair mode with `force`/`repair`; get a communicator's combined board (normal / buddy mode); edit a copied category/item/quick-speak; reset (hard-delete all of a communicator's copies).
- Caregiver-authored content: list own content; create root category, sub-category, item (auto-files into an "All Categories" root when `category_id` is missing), quick-speak — optionally for a connected communicator via `communicator_id`; update/delete (soft) own content by type; Pro custom image upload.
- Every endpoint checks `profile.role == 'caregiver'` and, when acting on another user, an active `ProfileConnection`.

### 4.3 `communicatior` (routed at `/api/communicator/`; folder name misspelled on purpose; no models)
- Lightweight content API (`content_views.py`): categories list with counts + quick-speaks + ETag/`304` support; category items + sub-categories; sub-category items; server-side search. Caller may be the communicator, a connected caregiver (`communicator_id`), or staff (`resolve_content_target_user`, `server/apps/dashboard/utils.py:213-265`). `buddy_mode` resolved from query param, path, or profile.
- Legacy full-tree content (`content/`, `content/buddy-mode/`, `category/<id>/`).
- Own profile get/update, usage stats.
- "Content pressed" and "sentence pressed" events → push + in-app notification to the communicator, all connected caregivers and the caller, gated by `button_alerts` / `sentence_alerts` preferences and speech mode; 2 s debounce.
- Pro custom image upload into an auto-created "All Categories" root.
- Same 4 lightweight content endpoints are also mounted at `/api/categories/...`, `/api/sub-categories/...`, `/api/search/` (`server/config/urls.py:74-77`).

Content resolution rules (`server/apps/dashboard/utils.py:18-210`):
- A board = user's own non-deleted active rows + system defaults (`user=NULL`) **minus** defaults the user has a copy of (`parent_*_id`).
- Buddy mode filters to `buddy_mode=True` rows and falls back to normal content if nothing matches.
- A default category id resolves to the user's copy if one exists; another user's category resolves to "not found".

**Batch 3 (planned, S-21, S-23, S-27): core boards and Quick Speak slots for the app.** Still no models in this app; new view modules `board_views.py` and `quick_speak_slot_views.py`, four new routes, nothing existing changes (API_CONTRACT §5.14-§5.17):
- `GET boards/` and `GET boards/<key>/`: every active default `Board` with all `columns × rows` slots resolved for the target communicator (word → item or the communicator's active copy, category → category or active copy; a deleted or inactive copy falls back to the default, S5; nav → target + label; missing/deleted default → `empty` in place; a hidden (`is_active=False`) default category still resolves, Q-C10). `config_version` (SUM of all board versions, B1), `home_board`, `ETag` / 304 that also changes when a word or category is edited, when any board's slot changes and when a board is (de)activated. `categories/<id>/items/` and `sub-categories/<id>/items/` additionally open a hidden default category referenced by an active board slot (Q-C10). Same target-user rules as the content API; `buddy_mode` echoed only (Q-C5).
- `GET quick-speak-slots/`: exactly `max_slots` slots (Basic 3 / Pro 6, D-C7), from the communicator's rows or the staff template (D-C5); `is_pro`, `locked_slots`, `can_edit` (staff, connected caregiver, or a solo communicator, Q-C7), `version` (unix milliseconds, D-C6 / S2), `ETag` / 304. A deleted or inactive user copy in a slot falls back to the default (S5). The existing `quick_speaks` / `quickspeaks` arrays in `categories/` are unchanged for old builds.
- `PUT quick-speak-slots/<slot>/`: one of `item_id` / `quick_speak_id` / `clear`; editor rule checked first (403 "Only a connected caregiver can edit Quick Speak slots."); `slot > max_slots` → 403 with the paywall `data` (`feature: "quick_speak_slots"`); reference must be a default row or one owned by the communicator (404 otherwise); copy-on-write of the template; immediate silent push to the communicator and all connected caregivers (§3.7).

### 4.4 `dashboard` (routed at `/api/dashboard/`)
- Models: `Category` (root when `main_category` is NULL, sub-category otherwise), `Item`, `QuickSpeak` — all parler-translated; `user=NULL` means system default.
- Staff CRUD for default root categories, sub-categories, items, quick-speaks (soft delete), translation listing per object, paginated flat lists with search.
- Admin stats (users, roles, subscriptions, 12-month user growth and "revenue"), user stats with recent users.
- User management: list (filter role/status/subscription/search, paginated), detail, block, unblock, soft delete, restore. Batch 2 (planned, S-08): optional `include_deleted=true` on list and detail, so deleted users can be found and restored.
- Subscriptions list (filter status/plan_type/search, paginated).
- Management commands: `import_chatterbee_symbols` (import default symbol library from a folder/zip), `repair_customized_items` (re-copy missing items for customised users).
- **Batch 3 (planned, S-19, S-20, S-22, S-23, S-28): core boards and Quick Speak slot models, seed and staff APIs.**
  - Models (DB_SCHEMA §4.5-§4.7, not translatable): `Board` (`key`, `title`, `columns` × `rows`, `version`, `order`, `is_active`), `BoardSlot` (`board`, `slot`, `slot_type` word / category / nav / empty, `item`, `category`, `nav_target`, `label`, `staff_edited_at`; `unique(board, slot)`), `QuickSpeakSlot` (`communicator` NULL = staff template, `slot` 1..6, `item` or `quick_speak`, `updated_by`; `unique(communicator, slot)`, partial unique on template slots, at most one reference). Django admin registers all three.
  - Management command `seed_core_boards` (S-20, idempotent, `--dry-run`): finds or creates the 53 core words as default items in a default root category "Core Words" and the four shortcut root categories People / Food / Things / Places (matched by English name; "Core Words" and missing "Things" / "Places" are created hidden, `is_active=False`, Q-C10 answered), builds `home_1` (24 words, 4 category shortcuts, nav "Categories", nav "More" → `home_2`) and `home_2` (29 words, nav "Back") from the brief's slot maps (`docs/proposals/mobile-integration-batch3.md` §6), never overwrites a slot with `staff_edited_at`, never modifies an existing item or category, and prints the words that lack an image or `en` audio (Q-C2) plus every inactive default item or category it reuses.
  - Staff APIs (API_CONTRACT §6.3): `GET admin/boards/`, `GET admin/boards/<key>/`, `PUT admin/boards/<key>/slots/<slot>/` (assign word / category / nav / empty; validation; `staff_edited_at`; version bump and one coalesced `board_updated` push only on a real change); `GET admin/quick-speak-slots/defaults/`, `PUT admin/quick-speak-slots/defaults/<slot>/` (the template, default rows only; coalesced push). Used by the admin-panel pages in §5 (A-13, A-14, A-15).
  - Data migration `dashboard/0004_seed_quick_speak_slots`: template rows from the current default Quick Speak order; per-communicator rows only for communicators who already own Quick Speak rows (from their combined order); everyone else follows the template.

### 4.5 `activity` (routed at `/api/activity/`)
- `Activity` (name, datetime, optional image, status `done`/`hold`/`in_progress`).
- List (filters `status`, `date_from`, `date_to`, `limit` default 50, `communicator_id`), create, detail, update, delete, stats (last N days).
- Visibility: caregiver sees own + all connected communicators' activities (or one with `communicator_id`); communicator sees own + all linked caregivers' activities (`server/apps/activity/views.py:21-56`).
- Create: image upload requires Pro (403); caregiver with `communicator_id` creates for that communicator; caregiver with exactly one connection and no id creates for that communicator.
- Notifications on create and on status change, gated by `schedule_alerts`.

### 4.6 `notificaiton` (routed at `/api/notification/`; folder name misspelled on purpose)
- Models: `Notification` (inbox), `ScheduledNotification`, `UserNotificationPreference`, `FCMToken`.
- User endpoints: inbox list/detail/update/delete, unread count, mark one/all read, clear all; FCM token register/list/update/delete; preferences get/update.
- Admin endpoints: send immediate (all or specific users), schedule, cancel scheduled, delete one/bulk, unified history with filters + stats, notification stats, creators list.
- Also `send/` (any authenticated user) and `users/` (anonymous) — see Known issues.
- Batch 2 (planned, S-14 and S-15):
  - `ScheduledNotification` gains `is_immediate`, status `processing`, and recipient types `caregivers` and `communicators`;
  - send-immediate becomes a queued campaign;
  - the unified history and stats count campaigns correctly.
  See §3.8.
- Batch 3 (planned, S-24): new Celery task `send_board_sync_push` and helper `notify_board_updated` (`services/sync_push.py`) for the silent `board_updated` data push; no model change, no inbox row, not visible in the admin history. New setting `BOARD_SYNC_PUSH_DELAY_SECONDS`. See §3.7.

### 4.7 `setting` (routed at `/api/settings/`)
- `AppSetting` (parler `title`, `content`; `settings_type` privacy/terms/about_us/faq; optional `user` FK, unused by views).
- Public GET for all settings, terms, privacy, about, FAQ list, support info (static text, `support@chatterbeeapp.com`); FAQ detail (auth); writes for legal pages and FAQs (see K-S6 for permission problems); `update/<type>/`.
- `guide/` serves an HTML API guide template.

### 4.8 `subscription` (routed at `/api/subscription/`)
- `SubscriptionPlan`, `UserSubscription` (one per user, nullable user for unlinked RevenueCat ids).
- Endpoints: plans, link-user, status, setup plans, webhook. Management command `seed_subscription_plans`.
- Batch 2 (planned): cancellation semantics (S-16), link-user ownership check in observe mode and race fixes (S-10), and a read-only management command `revenuecat_id_report` (S-18). See §3.9.

### 4.9 `core` (not routed; no models)
- `StaffExemptUserThrottle` only.

---

## 5. Admin panel (`admin-panel/`)

Auth: login stores the **access** token only in a non-HttpOnly cookie `token` (30 days) (`admin-panel/src/components/lib/apiClient.js:24-29`, `:95-107`). No refresh token is stored. Any 401 from `apiCall` clears the cookie and redirects to `/`. There is no route guard: `src/app/middleware.js` is fully commented out (and is not at a path Next.js loads). Login does not check `is_staff`; a non-staff user can enter the panel and will get 403s.

**Batch 2 (planned) admin-panel auth and routing:**
- A-04:
  - login sends `source: "admin"` in the JSON body (decision 2026-12-06: body field instead of the `X-Client-Type` header, no CORS change needed) and refuses non-staff users (`user.is_staff !== true`);
  - access and refresh tokens are stored in `token` and `refresh_token` cookies (`SameSite=Strict`, `Secure` on https; 30 days with "remember me", otherwise session);
  - logout posts `{"refresh": ...}`;
  - a failed login shows an error instead of redirecting.
- A-05: `src/proxy.js` (Next 16) guards `/admin/*` and `src/app/middleware.js` is deleted. Every API client sends a 401 to one shared `handleUnauthorized()`, which clears the cookies and redirects to `/`.
- A-02: base URL from `NEXT_PUBLIC_API_BASE_URL`; dead `api.js` keys are removed.
- A-03: `/register` and the dead files are removed; only `next.config.mjs` remains.

Public pages (`src/app/(site)/`):
| Route | File | What it does |
|---|---|---|
| `/` | `src/app/(site)/page.js` → `components/Home/Login/LoginPage.jsx` | Email/password login via `POST /api/auth/login/`. |
| `/forgot-password` | `components/Home/Forgot-Password/ForgotPasswordPage.jsx` | Sends OTP via `POST /api/auth/resend-otp/` (`purpose=password_reset`), verifies via `reset-verify-otp`, sets password via `reset-confirm`. |
| `/register` | `components/Home/Register/RegisterPage.jsx` | **Simulated** signup only (no API call; logs the password to the console, `RegisterPage.jsx:111`). Batch 2 (planned, A-03): deleted. |

Admin pages (`src/app/admin/*`, layout with Sidebar + Topbar; Topbar loads `GET /api/auth/profile/`):
| Route | Main component | What it does / API |
|---|---|---|
| `/admin` | `components/MetricCard.jsx`, `EarningSummaryChart.jsx`, `RegistrationTable.jsx` | KPI cards (active users, "Caregiver Alerts" = caregiver count, total earning), user-growth chart, recent registrations. `GET /api/dashboard/admin/dashboard/stats/`, `GET /api/dashboard/admin/users/stats/`. |
| `/admin/user-management` | `components/UserManagement/UserManagements.jsx` | User table, block/unblock/delete. `GET /api/dashboard/admin/users/` (first page only), `POST .../block|unblock|delete/`. Batch 2 (planned): server-side pagination and search (A-06); "Deleted" status filter using `include_deleted=true` (A-10). |
| `/admin/user-management/[id]` | `src/app/admin/user-management/[id]/page.js` | User detail, block/unblock/delete/restore. `GET /api/dashboard/admin/users/<id>/`, `POST .../restore/`. Batch 2 (planned, A-10): fetches with `include_deleted=true` so restore works. |
| `/admin/button-categoary/category` | `src/app/admin/button-categoary/category/_components/*` | Root category list (paginated), add/edit (name, color, image, audio, active, language, buddy mode), delete. `/api/dashboard/admin/categories/…` |
| `/admin/button-categoary/sub-cetegoary` | `.../sub-cetegoary/_components/*` | Sub-category list (all, page_size 5000), add/edit/delete. `/api/dashboard/admin/subcategories/…`, `POST /api/dashboard/admin/categories/<id>/subcategories/`. |
| `/admin/button-categoary/items` | `.../items/_components/*` | Item list (paginated), add (into sub-category or category), edit (incl. re-parenting), delete. `/api/dashboard/admin/items/…`, `POST /api/dashboard/admin/subcategories/<id>/items/`. |
| `/admin/quick-speak` | `components/QuickSpeak/QuickSpeak.jsx` | Quick-speak list/add/edit/delete. `/api/dashboard/admin/quickspeaks/…` (field-shape mismatch, K-A5). Batch 2 (planned, A-08): reads `translations`, sends `lang` and `buddy_mode`. |
| `/admin/subscriptions` | `components/Subscriptions/SubscriptionManagementPage.jsx` | Subscription table (first page only). `GET /api/dashboard/admin/subscriptions/`. Batch 2 (planned, A-07): server-side pagination; stat cards from `GET /api/dashboard/admin/users/stats/`; "Canceled, Pro until <date>" label. |
| `/admin/settings` | `components/Setting/SettingsPage.jsx`, `Faqsection.jsx` | Edit Privacy / Terms / About (rich text, `en` only), FAQ CRUD. `/api/settings/...`. Batch 2 (planned, A-09): legal save keeps the existing title. |
| `/admin/notifications` | `components/Notification/NotificationPage.jsx` | Shows **mock** data from `components/lib/notificationData.js`; no API. Also opened from the Topbar bell. Batch 2 (planned): real history, stats, filters, pagination and cancel (A-11); compose / send now / schedule, push and in_app only, recipients specific / caregivers / communicators / all, with confirmation (A-12). No delete action. API in API_CONTRACT §9.5. |
| `/admin/profile` | `components/Profile/ProfilePage.jsx`, `ChangePasswordForm.jsx` | View/update own profile (full_name, avatar) via `PUT /api/auth/profile/` (multipart); change password via `POST /api/auth/password/change/`. |

Total: 11 admin routes + 3 public routes. Sidebar nav: `admin-panel/src/components/Sidebar.jsx:21-38`.

**Batch 3 (planned) admin-panel pages** (API_CONTRACT §6.3, §11.2; codes against the contract before the backend is live):
| Route | Main component | What it does / API |
|---|---|---|
| `/admin/core-boards` (new, A-13, A-15) | `components/CoreBoards/CoreBoardsPage.jsx`, `BoardGrid.jsx`, `SlotTile.jsx`, `SlotEditor.jsx`, `WordPicker.jsx`, `CategoryPicker.jsx`, `NavPicker.jsx`; `lib/coreBoardsApiClient.js` | Board switcher (`key`, `title`, `version`, `updated_at`); `columns × rows` grid in slot order with visually distinct word / category / nav / empty tiles (not colour alone), slot numbers, inactive marks. Slot editor: word (A-13, item search via `GET /api/dashboard/admin/items/?search=`), empty (A-13), category incl. sub-categories and nav with label (A-15). `GET /api/dashboard/admin/boards/`, `PUT /api/dashboard/admin/boards/<key>/slots/<n>/`; the grid redraws from the response. Note on the page: devices refresh within about a minute. New sidebar entry "Core Boards" after "Quick Speak". |
| `/admin/quick-speak` (extended, A-14) | `components/QuickSpeak/DefaultSlotsPanel.jsx` above the existing list; `lib/quickSpeakApiClient.js` | Panel "Default Quick Speak slots": six tiles (4-6 with a "Pro" badge), picker with tabs "Quick Speak phrases" / "Library words", "Clear". `GET /api/dashboard/admin/quick-speak-slots/defaults/`, `PUT …/defaults/<slot>/`. Note: applies to profiles whose caregiver has not customised their slots. |

After Batch 3: 12 admin routes.

**Batch 4 (planned) shared pagination** (A-21..A-24, approved 2026-12-07): every admin list (Users, Subscriptions, Notifications, Categories, Sub-categories, Items, Quick Speak) uses one shared `components/shared/Pagination.jsx` with a "Showing X–Y of Z" label and a rows-per-page control: presets 10/20/30/50/100 plus a custom number, max 500 (one shared constant). The choice is remembered per page in `localStorage`. Defaults stay as today (Users 10, Subscriptions 10, Notifications 20, Categories 20, Sub-categories 20, Items 200 shown as a custom value, Quick Speak 10). Quick Speak keeps client-side paging; the other lists send the size as `page_size` (`per_page` for notifications). No endpoint change; search stays as it is today. Optional server hardening of bad paging values: S-29 (API_CONTRACT §0.5).

---

## 6. Business rules (summary)

1. One `UserProfile` per user, created automatically; `role` set at registration and never changed through the API.
2. Content ownership: `user=NULL` = system default (staff-managed); `user=X` = X's own or copied content. Copies keep a `parent_*` pointer to the original; defaults overridden by a copy are hidden from that user's board.
3. Deletes of content are soft (`is_deleted=True`) except caregiver "reset", which hard-deletes all copies of a communicator.
4. A caregiver may act on a communicator only with an active `ProfileConnection`.
5. Connection limits: paid plan `max_profiles` (`-1` unlimited); free users limited (value disputed, Q4).
6. Pro-only: custom images on items (caregiver create-item, upload-custom-image) and on activities.
7. Notification channels respect per-user preferences; button/sentence/schedule alerts have their own toggles.
8. Soft-deleted users are hidden from admin user list/detail; blocked users cannot log in with password. Batch 2 (planned, S-08): they are shown when `include_deleted=true` is passed.
9. Legal pages are single rows per type (first row wins); FAQs are one row per question.
10. Batch 2 (planned, S-17): only a caregiver can start an account switch (into a connected communicator), and only the switched session can return to that caregiver. A communicator can never switch to a caregiver.
11. Batch 2 (planned, S-16): a cancelled subscription keeps Pro until `current_period_end`.
12. Batch 2 (planned, S-13): 5 wrong OTPs lock that OTP purpose for the user for 15 minutes.
13. Batch 2 (planned, S-15): admin notifications never carry voice-event data keys, and are fanned out by Celery, one inbox row per user.
14. Batch 3 (planned, D-C1 / D-C3): core boards (`home_1`, `home_2`) are staff-managed configuration in `dashboard`, one default set for everyone in Phase 1; they are not a second content library.
15. Batch 3 (planned, D-C2, S5, Q-C10): a board slot references a default item or category only. For a given communicator it resolves to that communicator's active, non-deleted copy when one exists; if the copy is deleted or inactive, the slot shows the default again (same for words and categories). A missing or deleted default, or an inactive default word, shows as `empty` in the same slot and never shifts its neighbours. A hidden (`is_active=False`) default category still shows on the board; staff remove a tile by setting the slot to empty. New library words never move slots.
16. Batch 3 (planned, D-C4, B1): every real staff slot change bumps `Board.version` and marks the slot `staff_edited_at`; `seed_core_boards` never overwrites such a slot. A no-op save bumps nothing and sends nothing. Changing a board's `is_active`, `title`, `order`, `columns` or `rows` in the Django admin also bumps that board's version and sends the `boards` push (a no-change save does nothing). Boards are never deleted. The app-facing `config_version` is the sum of all board versions, so it only grows.
17. Batch 3 (planned, D-C4 / D-C8): devices learn about board or Quick Speak changes through the silent `board_updated` data push; it is never spoken, creates no inbox row, and broadcasts are coalesced (about one per minute at most). Per-communicator Quick Speak pushes are immediate.
18. Batch 3 (planned, Q-C3 / D-C7): Quick Speak has fixed slots: Basic 3, Pro 6 (`QUICK_SPEAK_SLOTS_BASIC` / `QUICK_SPEAK_SLOTS_PRO`). "Pro" for this purpose = the communicator is Pro **or** any active connected caregiver is Pro. Slots 4-6 are kept, not deleted, when Pro lapses. The old `quick_speaks` arrays stay unlimited for old builds.
19. Batch 3 (planned, Q-C7): a Quick Speak slot may be edited by staff, by a connected caregiver, or by a communicator who has **no** active caregiver; a communicator with a caregiver is read-only (`can_edit: false`, 403 on write). Slots never reorder on their own.
20. Batch 3 (planned, D-C5): the staff default Quick Speak template (`QuickSpeakSlot.communicator IS NULL`) applies to every communicator with no slot rows; the first edit copies the template into the communicator's rows (copy-on-write), so later template changes do not touch customised profiles.
21. Batch 3 (planned, S-27 / S-28, S5): a communicator's slot may reference a default row or a row the communicator owns; the staff template may reference default rows only. A default reference shows the communicator's active copy when one exists; if that copy is deleted or inactive, the default is shown again (same rule as boards). Only a missing, deleted or inactive default gives `empty`.
22. Batch 3 (planned, D-C6, S2): Quick Speak `version` is the unix time in milliseconds of the newest slot change; the app treats it as "newer than cache", never as a counter.
23. Batch 3 (planned, Q-C5 / Q-C11): buddy mode does not change boards in Phase 1 (`buddy_mode` is echoed only), and board titles are English-only.

---

## 7. Out of scope (for this documentation pass)

- The mobile app code and its release process.
- Any redesign, refactor or rename (renames such as `communicatior`→`communicator`, `notificaiton`→`notification`, `button-categoary`→`button-category`, `sub-cetegoary`, `inviation_views.py`, `parmanent` are **proposals only** and would change import paths / admin routes; URL paths `/api/communicator/` and `/api/notification/` are already spelled correctly).
- Running `npm`/`node`/`next` in `admin-panel/` (security hold). The hold was lifted on 2026-12-06; run the CLAUDE.md pre-run check before any npm/next command.
- Infrastructure changes (Docker, Nginx, CI) — orchestrator-owned.

---

## 8. Known issues / observations

Facts read from code; severity is the planner's assessment. IDs are referenced from other docs. "Unverified" means it was not executed.

### 8.1 Security

| ID | Sev | Finding | Reference |
|---|---|---|---|
| K-S1 | Critical | `POST /api/auth/social-auth/` issues access+refresh tokens for **any email** without verifying a provider token; it also creates the account, re-activates inactive users, and does not check `is_blocked`/`is_deleted`. Anyone can log in as any user, including staff (→ full admin API). Fixed in S-02 (Batch 1): provider tokens are verified when sent; blocked/deleted/inactive users get 403; staff/superuser accounts always need a verified token. **For non-staff users, tokenless email-only sign-in stays possible until ops sets `SOCIAL_AUTH_REQUIRE_TOKEN=True`** (default `False`; mobile must send tokens first, see API_CONTRACT §3.16 and §12). | `server/apps/accounts/serializers.py:674-710`, `server/apps/accounts/views/auth_views.py:407-434` |
| K-S2 | Critical | `/api/auth/create_bulk_users/` has its permission commented out (default AllowAny). Anonymous `POST` creates N users **including superusers** with the fixed password `Test12345`; anonymous `GET` lists every non-deleted user's id/email/name. Advertised in the public guide template. Fixed in S-01 (Batch 1). | `server/apps/accounts/views/seed_data.py:17`, `:33`, `:123-137`, `:200-262`; `server/apps/accounts/urls.py:51`; `server/templates/guide/api-guide.html:355` |
| K-S3 | Critical | RevenueCat webhook has no authentication (no Authorization header check). A forged `INITIAL_PURCHASE` with `app_user_id` = a user id or email grants Pro. Fixed in S-03 (Batch 1). **Protection is active only once ops sets `REVENUECAT_WEBHOOK_AUTH`** (and the same value in the RevenueCat dashboard); while it is empty, webhooks are still accepted unauthenticated and a warning is logged (see Q9). | `server/apps/subscription/revenuecat_views.py:356-382`, `:385-494` |
| K-S4 | High | `link-user` trusts client-sent `has_active_subscription` / `period_type` / `product_id`; any authenticated user can self-grant Pro. Fixed in S-04 (Batch 1). | `server/apps/subscription/revenuecat_views.py:54-165` |
| K-S5 | High | `revenuecat/setup/plans/` is documented "Admin only" but uses `IsAuthenticated`; any user can create/rename/re-price plans. Fixed in S-05 (Batch 1). | `server/apps/subscription/revenuecat_views.py:271-273`, `:333-336` |
| K-S6 | High | Legal-page writes are anonymous: `POST/PUT` on `terms/`, `terms-and-conditions/`, `terms-of-service/`, `privacy/`, `privacy-policy/`, `about/`, `about-us/` use `AllowAny`; `POST faq/` is anonymous; `PUT/DELETE faq/<id>/` and `update/<type>/` need only any login (not staff). Fixed in S-05 (Batch 1). | `server/apps/setting/views.py:113-114,165-169,172-173,224-228,231-232,283-287,290-291,338,382-383,430,476,96-98` |
| K-S7 | High | `POST /api/notification/send/` lets any authenticated user push/email arbitrary text to arbitrary user ids. Fixed in S-05 (Batch 1). | `server/apps/notificaiton/views.py:103-133` |
| K-S8 | High | `GET /api/notification/users/` has no permission (anonymous) and is meant to list user emails. (It currently crashes, K-B8, which limits the leak.) Fixed in S-06 (Batch 1). | `server/apps/notificaiton/views.py:208-235` |
| K-S9 | High | `content/pressed/` and `sentence/pressed/` accept any `communicator_id` without a connection check and any display name (`communicator_name`/`name`/`full_name`), so any user can send "X said something" pushes to any user and that user's caregivers. Fixed in S-06 (Batch 1). | `server/apps/communicatior/views.py:352-408` |
| K-S10 | Medium | `connections/switch/` returns full tokens for the other side of a connection in **both** directions (a communicator can obtain its caregiver's tokens), and a superuser can obtain tokens for any user. Planned fix: S-17 (Batch 2, strict switch rule; superuser behaviour unchanged). | `server/apps/accounts/views/inviation_views.py:345-391` (`:369-376`) |
| K-S11 | Medium | OTPs are 4 digits with no attempt counter or lockout; only the anon throttle (20/min/IP) limits guessing for verify-email, password reset verify/confirm. Planned fix: S-13 (Batch 2). | `server/apps/accounts/serializers.py:75,151,165-198,319-397`; `server/config/settings/base.py:133-136` |
| K-S12 | Medium | `POST /api/notification/fcm-tokens/` is anonymous; an authenticated caller who knows a token string re-binds that device to their own account. | `server/apps/notificaiton/views.py:65-95` |
| K-S13 | Medium | Many error paths return raw exception text to clients (`str(e)`). | `server/apps/setting/views.py:49,105,159,...`; `server/apps/notificaiton/views.py:275,319,389,465,733,833,870`; `server/apps/subscription/revenuecat_views.py:350,382`; `server/apps/accounts/views/seed_data.py:197,267` |
| K-S14 | Medium | Admin panel: access token in a JS-readable cookie, no route guard, no staff check on login, 7-day access token that logout cannot revoke (no refresh sent). Planned fix: A-04, A-05 (Batch 2). The access token stays JS-readable (D9). | `admin-panel/src/components/lib/apiClient.js:24-29,177-187`; `admin-panel/src/app/middleware.js:1-60` (all commented); `admin-panel/src/components/Home/Login/LoginPage.jsx:93-109`; `server/config/settings/base.py:100` |
| K-S15 | Medium | `admin-panel/.gitignore` has no `.env*` rule (comment only at line 33) and ignores itself (line 45); `admin-panel/.env.local` exists and contains a `VERCEL_OIDC_TOKEN` key. Whether it is tracked in git was not checked. The same `.gitignore` lists `config.bat`, `temp_auto_push.bat`, `temp_interactive_push.bat`. | `admin-panel/.gitignore:33-45`; `admin-panel/.env.local:2` |
| K-S16 | Hold | **Security hold:** `admin-panel/init` and `admin-panel/postcss.config.mjs` contain obfuscated code hidden after long whitespace runs; `npm run dev/build/start` executes `node init` (`admin-panel/package.json:6-8`). Not opened or analysed further here. Do not run npm/node/next in `admin-panel/`. `admin-panel/next.config.mjs:1-3` imports `createRequire` without using it (worth reviewing during the cleanup). **Update 2026-12-06:** cleaned (commit 13dabc0) and the hold was lifted. The code is still in git history. Clean reinstall planned in X-04 (Batch 2). | `CLAUDE.md` (Security hold) |
| K-S17 | Low | Production CORS allows `http://localhost:3000/3001`; CSRF trusts plain-`http` origins. | `server/config/settings/production.py:27-36,46-54` |
| K-S18 | Low | Communicators see **all** activities of every linked caregiver, including activities the caregiver created for other communicators. | `server/apps/activity/views.py:49-56` |
| K-S19 | Low | Basic-auth decorator crashes (500) on a malformed base64 header instead of returning 401. | `server/config/utils/decorators.py:15-16` |

### 8.2 Bugs

| ID | Sev | Finding | Reference |
|---|---|---|---|
| K-B1 | High | `ResendOTPView` catches `serializers.ValidationError` but `serializers` is not imported → `NameError` → 500 for blocked users and already-verified emails. Planned fix: S-11 (Batch 2), which returns 400. | `server/apps/accounts/views/auth_views.py:1-43`, `:246-255` |
| K-B2 | High | Email change is broken: `ProfileUpdateSerializer` sets `instance.temp_email` (not a model field, never saved) and sends mail via `send_mail`/`DEFAULT_FROM_EMAIL` with no SMTP config; `VerifyEmailChangeSerializer` reads `user.profile.temp_email` → `AttributeError`. Planned fix: S-12 (Batch 2), with the new field `UserProfile.temp_email` and Mailgun. | `server/apps/accounts/serializers.py:582-605`, `:629`, `:651-660`; `server/config/settings/development.py:33-38` (SMTP commented) |
| K-B3 | High | Social auth returns `user.profile.name`, which is not a field; works only when the request includes `name` (set as an unsaved attribute), otherwise 500. Fixed in S-02 (Batch 1). | `server/apps/accounts/serializers.py:706-708`; `server/apps/accounts/views/auth_views.py:428` |
| K-B4 | High | `forbidden_response(...)` is called with a `data=` kwarg it does not accept → `TypeError` → 500 instead of the intended 403 paywall response (caregiver create-item with image for non-Pro; upload-custom-image for non-Pro). Planned fix: S-11 (Batch 2). | `server/apps/setting/utils/mixins.py:226`; `server/apps/caregiver/views.py:863-871`; `server/apps/communicatior/views.py:588-596` |
| K-B5 | High | Email notifications always fail: task imports `apps.core.utils.mailgun_service` (does not exist; service lives in `apps/accounts/utils/`) and reads `user.profile.name`. Retries 3 times. | `server/apps/notificaiton/tasks.py:253`, `:304` |
| K-B6 | Medium | Scheduled-notification task sets status `'processing'` (not in choices) and creates one inbox row **per channel** (push + in_app → 2 rows), unlike `NotificationService` (1 row). Planned fix: S-14 (Batch 2). | `server/apps/notificaiton/tasks.py:393`, `:417-441`; `server/apps/notificaiton/models.py:11-16` |
| K-B7 | Medium | Admin "send immediate" creates duplicate inbox rows: `NotificationService` creates 1 row, then the view creates 1 more per channel. Planned fix: S-15 (Batch 2). | `server/apps/notificaiton/views.py:433-451`; `server/apps/notificaiton/services/notification_service.py:46-52` |
| K-B8 | Medium | `GET /api/notification/users/` always 500s once any user exists (`profile.name` / `profile__name` do not exist). Fixed in S-06 (Batch 1). | `server/apps/notificaiton/views.py:216-229` |
| K-B9 | Medium | `dashboard/views.py` re-defines `BaseResponseMixin` at line 804; every admin view after it (stats, users, subscriptions) returns Envelope B (no `timestamp`/`status_code`), unlike admin content views (Envelope A). | `server/apps/dashboard/views.py:804-825` |
| K-B10 | Medium | Views declared `(APIView, BaseResponseMixin)` get DRF's `handle_exception` (MRO), so `except Exception: return self.handle_exception(exc)` re-raises non-DRF errors as bare 500s and auth errors come back as `{"detail": ...}` instead of Envelope A. Affects invitations/connections, caregiver, communicator, activity, admin stats/users views. | e.g. `server/apps/accounts/views/inviation_views.py:24`, `server/apps/caregiver/views.py:23`, `server/apps/communicatior/content_views.py:33`, `server/apps/activity/views.py:67`, `server/apps/dashboard/views.py:828` |
| K-B11 | Medium | Free-tier invite limit: `SendInvitationSerializer` blocks only when `current_connections > 1` (allows 2) while `ListConnectionsView` reports `max_profiles: 1`; the paid branch ignores subscription status (a canceled sub keeps its plan limit). | `server/apps/accounts/serializers.py:786-807`; `server/apps/accounts/views/inviation_views.py:241-254` |
| K-B12 | Medium | Admin cannot restore users from the panel: user list and detail exclude `is_deleted=True` (the `is_deleted` filter can never return deleted users). Planned fix: S-08 and A-10 (Batch 2). | `server/apps/dashboard/views.py:960`, `:975-976`, `:1021` |
| K-B13 | Medium | RevenueCat `CANCELLATION` is handled like `EXPIRATION` (status `canceled`, entitlements cleared) → Pro removed as soon as auto-renew is turned off. Planned fix: S-16 (Batch 2, Q5). | `server/apps/subscription/revenuecat_views.py:373-374`, `:497-531` |
| K-B14 | Medium | Webhook plan matching falls back to "first monthly plan" and uses `icontains` on product id; seeded plan ids differ between the management command and the setup endpoint (`ChaterBee_Pro` / `chatterbee_monthly_sub:monthly` vs `premium` / `chatterbee_pro_monthly`); setup endpoint does not set `max_profiles` (defaults to 1 for Pro). | `server/apps/subscription/revenuecat_views.py:462-484`, `:279-337`; `server/apps/subscription/management/commands/seed_subscription_plans.py:9-48` |
| K-B15 | Low | Revenue figures are estimates: sum of plan price of `active` subscriptions by `current_period_start`; `total_revenue` is a placeholder equal to this month. Admin "Total Earning" card shows it. | `server/apps/dashboard/views.py:862-873`, `:1147-1152`; `admin-panel/src/components/MetricCard.jsx:97-98` |
| K-B16 | Low | `last_login` is never updated by API logins (`UPDATE_LAST_LOGIN=False`, custom LoginView), so admin user lists show `null`. | `server/config/settings/base.py:104`; `server/apps/accounts/views/auth_views.py:151-203` |
| K-B17 | Low | `UserProfile.save()` overwrites `full_name` from first/last name whenever either is set, so editing only `full_name` (admin profile page, communicator profile update) is lost for such users. | `server/apps/accounts/models.py:188-191` |
| K-B18 | Low | `UploadCustomImageView` serializes with `apps.caregiver.serializers.ItemSerializer`, a plain `ModelSerializer` listing parler fields `word`/`speak`; `speak` becomes a read-only `FieldFile` which the JSON encoder is likely unable to serialize (unverified). | `server/apps/communicatior/views.py:585`, `:686`; `server/apps/caregiver/serializers.py:127-147` |
| K-B19 | Low | Caregiver `customization/item` and `customization/quickspeak` accept `image_icon` from `request.data` (string path) instead of `request.FILES`. | `server/apps/caregiver/views.py:493-495`, `:556-558` |
| K-B20 | Low | `admin_notifications_unified`: immediate rows have placeholder `created_by` (`admin@system.com`); `created_by` filter not applied to immediate rows; `admin_notifications_stats` counts **all** notifications (not only admin-sent) as "immediate". Planned fix: S-15 (Batch 2). | `server/apps/notificaiton/views.py:616-622`, `:671-675`, `:764-769`, `:796-798` |
| K-B21 | Low | `NotificationPreferencesView.put` passes `serializer.errors` as the `message` argument. | `server/apps/notificaiton/views.py:156` |
| K-B22 | Low | `Notification.mark_as_sent` sets a non-existent `is_sent` attribute. | `server/apps/notificaiton/models.py:99-102` |
| K-B23 | Low | `DELETE` responses from Envelope-A views use status 204 **with** a JSON body (`deleted_response`). | `server/apps/setting/utils/mixins.py:202-207` |
| K-B24 | Low | Content-type for `profile/` PUT is multipart/form only (`MultiPartParser, FormParser`); JSON bodies get 415. | `server/apps/accounts/views/profile_views.py:20` |
| K-B25 | Low | Caregiver role checks return 400 ("Only caregivers…") rather than 403. | e.g. `server/apps/caregiver/views.py:33-36` |

### 8.3 Dead code / inconsistencies

| ID | Finding | Reference |
|---|---|---|
| K-D1 | Unrouted views: `UserProfileGenericView`, `AllUsersView`, `UserDetailView`, `Block/Unblock/DeleteUserView`, `AccountRestoreView` in accounts (the routed versions live in dashboard); they reference non-existent fields (`event_admin`, `shop_admin`, `shopper`, `GENDER_CHOICES`). | `server/apps/accounts/views/auth_views.py:437-637` (`:478`, `:512-517`) |
| K-D2 | Unrouted `DashboardStatsView` uses a wrong relation name (`user.subscription`). | `server/apps/dashboard/views.py:736-799` (`:780-782`) |
| K-D3 | Unrouted `send_notification_to_all`, `scheduled_notifications_list`. Planned: S-09 (Batch 2) deletes `send_notification_to_all`. | `server/apps/notificaiton/views.py:173-205`, `:470-503` |
| K-D4 | Duplicate `VerifyEmailSerializer` class definition. Planned: S-13 (Batch 2) removes the duplicate. | `server/apps/accounts/serializers.py:165-233` |
| K-D5 | `apps/caregiver/serializers.py` duplicates activity/content serializers (only `ItemSerializer` is used, by K-B18). `apps/accounts/local_email.py` is an unused SMTP OTP sender. | `server/apps/caregiver/serializers.py`; `server/apps/accounts/local_email.py` |
| K-D6 | One-off source-patching scripts committed at server root: `add_tests.py`, `patch_fixes.py`, `update_auth_views.py` (they rewrite `apps/*` files). Also `server/10-11-26.jpeg`. | `server/add_tests.py`, `server/patch_fixes.py`, `server/update_auth_views.py` |
| K-D7 | `config/urls.py` imports `from config import settings` (shadows `django.conf.settings`); the `DEBUG` if/else branches are identical. | `server/config/urls.py:20`, `:28`, `:89-92` |
| K-D8 | `CHANNEL_LAYERS` configured but Channels is not installed; `CELERY_BROKER_URL` defined twice; `rest_framework.authtoken`, `dj_rest_auth.registration`, allauth Google provider installed but unused. | `server/config/settings/base.py:217-218`, `:227-238`, `:39-48` |
| K-D9 | API root HTML/basic-auth realm say "MySportsNest" (copy-paste from another project). | `server/config/api_view.py:98`; `server/config/utils/decorators.py:22` |
| K-D10 | `caregiver` and `communicatior` apps have empty `models.py` and no migrations; `core` has no migrations folder. | `server/apps/caregiver/models.py`, `server/apps/communicatior/models.py` |
| K-D11 | Admin panel `api.js` lists endpoints that do not exist on the backend: `SUBSCRIPTION.GET_SUBSCRIPTION_DETAILS` (`/api/dashboard/admin/subscriptions/<id>/`), `EVENTS.*` (`/api/shopadmin/...`), `LEGAL.*` (`/api/core/settings/...`). `SUB_CATEGORIES.GET_ALL` lacks a trailing slash (relies on a 301 redirect). Planned fix: A-02 (Batch 2). | `admin-panel/src/components/lib/api.js:49-50`, `:125-131`, `:136-139`, `:81` |
| K-D12 | Admin panel dead files: `app/admin/button-categoary/sub-cetegoary/_components/shared/Subcategoriesapiclient.jsx` imports a non-existent `@/components/lib/authHelpers` and calls `GET_ALL(...)` as a function; `components/Button-Categoary/Button/SubCetegoryManagementApp.jsx`, `components/EarningsTables/*` are not imported; `src/app/middleware.js` is all comments. Two Next configs exist (`next.config.js`, `next.config.mjs`). Planned fix: A-03 (dead files, `next.config.js`) and A-05 (`middleware.js`) (Batch 2). | `.../shared/Subcategoriesapiclient.jsx:3`, `:19`; `admin-panel/next.config.js`, `admin-panel/next.config.mjs` |
| K-D13 | Admin panel unused helpers with wrong payloads: `verifyEmail` sends no `otp`; `userProfileApiClient.changePassword` sends `confirm_password` (backend expects `new_password2`). Planned: A-03 (Batch 2) deletes both. | `admin-panel/src/components/lib/apiClient.js:159-163`; `admin-panel/src/components/lib/userProfileApiClient.js:117-121` |

### 8.4 Admin panel ↔ backend contract mismatches

| ID | Finding | Reference |
|---|---|---|
| K-A1 | Logout posts no `refresh` → backend returns 400 "Refresh token is required"; token is not blacklisted (UI still clears cookie). Planned fix: A-04 (Batch 2). | `admin-panel/src/components/lib/apiClient.js:177-187`; `server/apps/accounts/views/auth_views.py:216-221` |
| K-A2 | User list and subscriptions list request only page 1 (backend default `page_size=20`) and have no pagination → admins see at most 20 rows. Planned fix: A-06, A-07 (Batch 2). | `admin-panel/src/components/UserManagement/UserManagements.jsx:123`; `admin-panel/src/components/Subscriptions/SubscriptionManagementPage.jsx:251`; `server/apps/dashboard/views.py:997-998`, `:1210-1211` |
| K-A3 | Restore button cannot be reached for deleted users (K-B12). Planned fix: A-10 (Batch 2). | `admin-panel/src/app/admin/user-management/[id]/page.js:275` |
| K-A4 | Login redirects regardless of role (`response.data?.is_admin` does not exist in the login response). Planned fix: A-04 (Batch 2). | `admin-panel/src/components/Home/Login/LoginPage.jsx:106` |
| K-A5 | Quick-speak UI reads top-level `word` and `speak`, but the backend returns them only inside `translations` → list shows "—", edit form starts empty, audio preview missing; create/update send no `lang` or `buddy_mode`. Planned fix: A-08 (Batch 2). | `admin-panel/src/components/lib/quickSpeakApiClient.js:268-290`, `:111-121`; `admin-panel/src/components/QuickSpeak/QuickSpeak.jsx:145`, `:565`; `server/apps/dashboard/serializers.py:323-348` |
| K-A6 | Item create/update send `speak_as`, which the backend ignores. Profile update sends `phone`, which does not exist. | `admin-panel/src/components/lib/categoryItemsApiClient.js:245`, `:363-365`; `admin-panel/src/components/Profile/ProfilePage.jsx:128` |
| K-A7 | Legal-page save sends `title: ""`, overwriting any existing title; only `en` is editable. Planned fix: A-09 (Batch 2, title only; still `en` only). | `admin-panel/src/components/lib/settingsApiClient.js:61`, `:93-101`; `server/apps/setting/views.py:69-83` |
| K-A8 | Notifications page is mock data; none of the admin notification endpoints are consumed. Planned fix: A-11, A-12 (Batch 2, Q6). | `admin-panel/src/components/Notification/NotificationPage.jsx:14`; `admin-panel/src/components/lib/notificationData.js` |
| K-A9 | Dashboard "Caregiver Alerts" card shows the caregiver **count**. | `admin-panel/src/components/MetricCard.jsx:66` |
| K-A10 | API base URL is hard-coded (no env var), so the panel cannot target staging/local. Planned fix: A-02, X-05 (Batch 2). | `admin-panel/src/components/lib/api.js:6` |

### 8.5 Tests

- 41 test methods: accounts 13, caregiver 4, communicatior 10, core 2, dashboard 8, setting 4 (`server/apps/*/tests.py`).
- **No tests** for `activity`, `notificaiton`, `subscription` (incl. webhook and link-user), invitations/connections, social auth, admin user management, admin stats.
- Tests run on in-memory SQLite (`server/config/settings/development.py:13-20`), not PostgreSQL; JSONField `__contains` queries (notifications) are not covered.
- `admin-panel` has no test runner and no tests. Build not run — security hold.
- No `.env.example` exists for either app.
- Update 2026-12-06:
  - Both `.env.example` files now exist (X-02).
  - The security hold is lifted, and X-04 / X-07 report that `npm ci` and `npm run build` pass.
  - Batch 2 (planned) adds server tests for `notificaiton` (S-14, S-15), `subscription` (S-10, S-16, S-18), the account switch (S-17), the OTP lockout (S-13), the email change (S-12) and admin user `include_deleted` (S-08).
  - The admin panel still has no test runner (D12).

---

## 9. Batch 2 (planned) operational notes

### 9.1 Rollout order and flags
- `REVENUECAT_ENFORCE_OWNERSHIP` stays `False` (observe mode) until the S-18 report and the observe-mode logs answer Q13.
- S-17 (switch rule) has a one-time effect: caregivers who are switched into a communicator at deploy time must log in again to get back to their caregiver account.
- No admin broadcast to real users before Q14 is answered.

### 9.2 Deploy checklist additions (deploy is deferred until all work is done)
- Set `REVENUECAT_API_KEY` in production, so `link-user` runs in observe mode (S-10).
- Check in the RevenueCat dashboard that webhooks are delivered (S-16 relies on `CANCELLATION` / `EXPIRATION` events), together with `REVENUECAT_WEBHOOK_AUTH` (Q9).
- Optional: run a separate Celery worker for `ADMIN_NOTIFICATION_QUEUE`, so broadcasts never delay voice notifications (S-15).
- Run the migrations `accounts/0005_userprofile_temp_email` and `notificaiton/0003_…`.
- Set the new env vars (X-06): `OTP_MAX_FAILED_ATTEMPTS`, `OTP_LOCKOUT_SECONDS`, `REVENUECAT_ENFORCE_OWNERSHIP`, `ADMIN_NOTIFICATION_QUEUE`. Set `NEXT_PUBLIC_API_BASE_URL` for the admin panel (X-05).
- Rotate exposed secrets (D11).

---

## 10. Batch 3 (planned) operational notes

### 10.1 New settings (`server/config/settings/base.py`, env defaults; listed in `server/.env.example` by X-09)
| Setting | Default | Used by |
|---|---|---|
| `QUICK_SPEAK_SLOTS_BASIC` | `3` | S-23 / S-27: `max_slots` for a communicator without Pro (D-C7). |
| `QUICK_SPEAK_SLOTS_PRO` | `6` | S-23 / S-27 / S-28: `max_slots` with Pro; also the upper bound of `QuickSpeakSlot.slot` and the size of the staff template. |
| `BOARD_SYNC_PUSH_DELAY_SECONDS` | `60` | S-24: coalescing window for broadcast `board_updated` pushes (staff board edits, default-template edits). |

Changing the two slot numbers is an env change only; "no limit" = set both to 6.

### 10.2 Rollout order and deploy checklist additions (deploy is deferred until all work is done; X-09)
- Run the migrations in order: `dashboard/0002_board_boardslot`, `dashboard/0003_quickspeakslot`, `dashboard/0004_seed_quick_speak_slots` (data: template + rows for already-customised communicators).
- Run `python manage.py seed_core_boards --dry-run`, read the report, then run it without the flag. Keep the missing-media report (words without image or `en` audio) for the client (Q-C2); staff upload artwork and audio through the existing items page.
- Q-C10 is answered (hidden): after the seed, check its report for the hidden categories it created and for any **inactive** default items it reused (those word slots show `empty` until staff activate the item).
- Confirm with the mobile developer that live builds ignore `{"type": "board_updated"}` data pushes **before** the first staff board edit in production (Q14 sibling).
- Set the three env vars above.
- Stage 1 hand-over to the mobile developer (`docs/proposals/mobile-integration-batch3.md`): test server URL plus two account pairs: one Basic communicator + caregiver, and one pair where the **caregiver** is Pro and the communicator is not (exercises D-C7). Confirm that API_CONTRACT §5.14-§5.17 / §9.6 match what is live; any difference goes out as a new version of the hand-off doc and the shared Claude Doc.
- Backend deploys before the store release of the new app build (additive changes; old builds keep working).
