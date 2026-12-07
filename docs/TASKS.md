# ChatterBee — Tasks

Source of truth for the work batches. Specs: `docs/SPEC.md`, `docs/API_CONTRACT.md`, `docs/DB_SCHEMA.md`.

## Rules
- Only `planner` proposes task changes (new / removed / changed). They are written here **only after explicit user approval**.
- Dev agents may only tick the checkboxes of tasks assigned to them. Extra work goes under "Requests / proposed tasks" in their report.
- One task = one focused session (one Django app feature, or one admin page).
- Task line format: `- [ ] S-01 (server) Short title — depends on: S-00` (use `depends on: —` when none). ID prefixes: S-xx server, A-xx admin-panel, X-xx shared.
- Task IDs are global, never reused, never renumbered.
- Changes to existing endpoints must stay backward compatible with the mobile app (see `docs/API_CONTRACT.md` §12). Breaking changes need explicit user approval.
- Run the CLAUDE.md pre-run check before any npm/next command.
- Two dev sessions may run at once in separate windows. Each may only flip its own task boxes from `[ ]` to `[~]`; only the orchestrator sets `[x]`, and only after review.

## Status legend
| Mark | Meaning |
|---|---|
| `- [ ]` | Open (approved, not started) |
| `- [~]` | In progress |
| `- [x]` | Done (app checks pass, happy-path test where a runner exists, reviewed) |
| `- [!]` | Blocked (reason noted on the line) |
| `- [-]` | Dropped (approved removal; kept for history) |

---

## server

### Batch 1: critical/high security fixes (approved 2026-12-06)
Known-issue IDs refer to `docs/SPEC.md` §8. Line numbers were read on 2026-12-06.
These tasks need no model change and no migration.
Every task ships with tests for the happy path and the rejected case. Tests must run under `python manage.py test` with the in-memory SQLite DB (`server/config/settings/development.py:13-20`). Add every new setting to `server/config/settings/base.py` with an env default, so tests need no extra env vars. Mock network calls (Google, Apple, Facebook, RevenueCat) and `NotificationService.send_notification`. Where a view uses the cache, use `@override_settings(CACHES=<LocMemCache>)`. Redis, Celery and Firebase are not available in tests.

- [x] S-01 (server) Lock down seed endpoint `create_bulk_users` (K-S2) — depends on: —
  - Goal: anonymous users and normal users can no longer create users (including superusers) or list all users through the seed tool.
  - Endpoint: `GET|POST /api/auth/create_bulk_users/`.
  - Files: `server/apps/accounts/views/seed_data.py:11-17` (permission commented out at `:17`), `:27` (post), `:33` (fixed password), `:123-137` (creates superusers), `:200` (get); `server/apps/accounts/urls.py:51`; `server/templates/guide/api-guide.html:355` (public guide advertises it).
  - Acceptance:
    - The view allows superusers only (`is_superuser=True`). Anonymous callers get 401 and authenticated non-superusers (staff included) get 403, on both GET and POST.
    - The route is registered only when `django.conf.settings.DEBUG` is True, so production returns 404. Use `django.conf.settings`, not `config.settings` (K-D7).
    - The entry is removed from the public guide template at `api-guide.html:355`.
  - Tests: anonymous GET and POST return 401. A normal user and a staff non-superuser get 403. A superuser POST with small counts returns 201 and a superuser GET returns 200.
  - Mobile compat: none. This is a dev/seed tool and no client uses it.

- [x] S-02 (server) Verify provider tokens in social auth and fix the `profile.name` 500 (K-S1, K-B3) — depends on: —
  - Goal: social auth logs a user in only with an email proven by Google, Apple or Facebook. Shipped builds keep working until `SOCIAL_AUTH_REQUIRE_TOKEN` is switched on.
  - Endpoint: `POST /api/auth/social-auth/`.
  - Files: `server/apps/accounts/serializers.py:672-710` (`SocialAuthSerializer`; re-activation at `:688-690`, `profile.name` at `:706-708`); `server/apps/accounts/views/auth_views.py:407-434` (`SocialAuthView`; `profile.name` at `:428`); `server/apps/accounts/models.py:26` (`SOCIAL_AUTH_PROVIDERS`), `:34-47` (`is_active`/`is_deleted`/`is_blocked`); `server/config/settings/base.py` (new settings).
  - New settings (env, in `base.py`): `SOCIAL_AUTH_REQUIRE_TOKEN` (bool, default False), `GOOGLE_CLIENT_IDS` (list, default []), `APPLE_CLIENT_IDS` (list, default []), `FACEBOOK_APP_ID` (default ""), `FACEBOOK_APP_SECRET` (default "").
  - Request: two new OPTIONAL fields, `id_token` (Google and Apple) and `access_token` (Facebook). `email` stays required when no token is sent. When a token is sent, `email` is optional; if it is present, it must match the verified email (case-insensitive).
  - Acceptance:
    - Google: verify `id_token` with google-auth (`google.oauth2.id_token`). `aud` must be in `GOOGLE_CLIENT_IDS`, `iss` must be Google, and `email_verified` must be true.
    - Apple: verify `id_token` with PyJWT, RS256 and Apple's JWKS (`https://appleid.apple.com/auth/keys`). `aud` must be in `APPLE_CLIENT_IDS`, `iss` must be `https://appleid.apple.com`, and `exp` is checked.
    - Facebook: with `requests`, call Graph `debug_token` using `FACEBOOK_APP_ID|FACEBOOK_APP_SECRET`. The response must have `is_valid` true and `app_id` equal to `FACEBOOK_APP_ID`. Then read the email from `/me?fields=id,email`. Set a timeout on every outbound call.
    - When a token is sent, login and account creation use the verified email only.
    - Error responses (all Envelope A):
      - 401: the token is invalid, expired, or has the wrong audience or issuer; a provider call fails; or a token is sent for a provider whose client IDs or app credentials are not configured (log an error).
      - 400 `VALIDATION_ERROR`: the sent `email` does not match the verified email (`errors.email`), or the verified token carries no email.
      - 400 when `SOCIAL_AUTH_REQUIRE_TOKEN=True` and the token is missing (`errors.id_token`, or `errors.access_token` for Facebook), or the provider is `email`/`other`, which cannot be verified.
    - When `SOCIAL_AUTH_REQUIRE_TOKEN=False` and no token is sent, the legacy behaviour stays (email-only login) and a warning is logged.
    - In all modes, an existing user who is blocked, soft-deleted or inactive is never re-activated or logged in. They get 403 Envelope A with the blocked-user message used by `LoginView` (`auth_views.py:153-157`).
    - Tokenless social auth is refused for accounts with `is_staff` or `is_superuser`: when no token is sent and the matching user is staff or superuser, the response is 403 Envelope A (`PERMISSION_DENIED`) and no tokens are issued, regardless of `SOCIAL_AUTH_REQUIRE_TOKEN` (approved by the user 2026-12-06).
    - K-B3: the response `user.name` comes from `profile.full_name` (`""` when empty). When `name` is sent and `profile.full_name` is empty, `name` is saved to `profile.full_name`. A request without `name` no longer returns 500.
    - No new dependencies. Use google-auth, PyJWT, cryptography and requests, which are already in `server/requirements.txt` (`:35`, `:66`, `:18`, `:72`).
  - Tests (verifiers mocked):
    - Valid Google, Apple and Facebook tokens each return 200 with tokens for the verified email.
    - An invalid token returns 401. An email mismatch returns 400.
    - A missing token with `SOCIAL_AUTH_REQUIRE_TOKEN=True` returns 400. A missing token with the flag False returns 200 (legacy).
    - Blocked, deleted and inactive users each get 403 and stay inactive.
    - A tokenless request for a staff user and for a superuser each returns 403 with `SOCIAL_AUTH_REQUIRE_TOKEN=False`.
    - A request without `name` returns 200.
  - Mobile compat: additive only. Path, method, the `email`/`provider`/`name` fields and the success body (`refresh`, `access`, `user.{id,email,name,social_auth_provider}`) do not change. Two behaviours do change for existing builds:
    - Inactive users (for example, unverified email sign-ups) are now refused with 403 instead of being re-activated.
    - Turning on `SOCIAL_AUTH_REQUIRE_TOKEN` breaks every build that sends no token. Switch it on only after all live builds send tokens.

- [x] S-03 (server) Authenticate the RevenueCat webhook (K-S3) — depends on: —
  - Goal: forged webhook calls cannot grant Pro once the secret is configured, and production keeps working before that.
  - Endpoint: `POST /api/subscription/webhooks/revenuecat/`.
  - Files: `server/apps/subscription/revenuecat_views.py:355-382` (`revenuecat_webhook`); `server/apps/subscription/urls.py:9`; `server/config/settings/base.py` (new setting).
  - New setting: `REVENUECAT_WEBHOOK_AUTH` (env, default "").
  - Acceptance:
    - When the setting is non-empty, the `Authorization` request header must equal it exactly, compared with `hmac.compare_digest`. A missing or different header returns 401 (plain-text body) before the body is parsed or any subscription is touched.
    - When the setting is empty, the request is processed as today and a warning is logged on each call.
    - The non-POST response (405) and the success response (200 `OK`) stay the same.
  - Tests:
    - Secret set and correct header: 200 and the subscription is activated.
    - Secret set and wrong or missing header: 401 and no DB change.
    - Secret unset: 200 and the warning is logged (`assertLogs`).
  - Mobile compat: none. Only RevenueCat calls this endpoint. Ops action: set the same value as the webhook "Authorization header" in the RevenueCat dashboard, then set the env var.

- [x] S-04 (server) Stop trusting client-sent subscription state in `link-user` (K-S4) — depends on: S-03
  - Goal: a client cannot grant itself Pro. Entitlement comes from stored webhook state, or from the RevenueCat REST API when `REVENUECAT_API_KEY` is configured.
  - Endpoint: `POST|PUT /api/subscription/revenuecat/link-user/`.
  - Files: `server/apps/subscription/revenuecat_views.py:54-221`:
    - client fields read at `:64-76`
    - anonymous-record claim at `:82-88`
    - status from the client at `:112-119`
    - dates at `:121-128` and `:148-155`
    - plan from `product_id` at `:130-146`
    - payment status at `:157-162`
    - response at `:168-209`
  - Also `server/apps/subscription/models.py:69-76` (`is_pro` depends on `status`, `subscription_plan` and `active_entitlements`) and `server/config/settings/base.py` (new setting).
  - New setting: `REVENUECAT_API_KEY` (env, default "").
  - Acceptance:
    - These client fields no longer write `status`, `active_entitlements`, `subscription_plan`, `current_period_*`, `trial_*`, `payment_status` or `last_payment_date`: `has_active_subscription`, `status`, `active_entitlements`, `entitlement_id`, `product_id`, `expiration_date`, `period_type`.
    - Without `REVENUECAT_API_KEY`, the endpoint only links: it stores `revenuecat_user_id` and `revenuecat_original_transaction_id`, and claims an anonymous webhook record as today. Entitlement fields keep their stored (webhook) values. A client-sent "inactive" no longer downgrades a stored active subscription.
    - With `REVENUECAT_API_KEY`, call `GET https://api.revenuecat.com/v1/subscribers/{revenuecat_user_id}` (Bearer key, with a timeout). From the response, derive the following, reusing the plan-matching logic of the webhook handler:
      - active entitlements: `expires_date` null or in the future
      - `status`: `trialing` / `active` / `free`
      - `current_period_end`
      - the plan
    - If the RevenueCat call fails, log it, keep the stored state and still return 200.
    - A `revenuecat_user_id` that is already bound to another user's `UserSubscription` grants the caller no entitlement and does not move or alter the other user's record.
    - The request and response shapes are unchanged. Response `has_active_subscription` and `status` now reflect the server-side state (`status in ('active', 'trialing')`) instead of echoing the client. These fields still echo the request: `entitlements.entitlement_id`, `subscription_status.will_renew`, `subscription_status.period_type`, `dates.first_seen` and `metadata.*`.
  - Tests:
    - A client sending `has_active_subscription: true` with no stored subscription gets `status: "free"` and `is_pro` false.
    - A webhook-activated anonymous record is claimed and `is_pro` is true.
    - With the API key set: a mocked active subscriber becomes active, a mocked inactive subscriber becomes free, and a mocked API error keeps the stored state with 200.
    - A `revenuecat_user_id` owned by another user grants nothing.
    - An anonymous caller gets 401.
  - Mobile compat: same path, method, request fields and response keys. Behaviour change: Pro appears only after the webhook has arrived, or immediately when `REVENUECAT_API_KEY` is set. Before deploying, make sure the production webhook delivers (S-03) or that `REVENUECAT_API_KEY` is set, or paying users will see "free" until the next webhook event.

- [x] S-05 (server) Make plan-setup, legal/FAQ writes and `notification/send/` staff-only (K-S5, K-S6, K-S7) — depends on: —
  - Goal: only staff (`IsAdminUser`) can change plans, legal pages and FAQs, or send arbitrary notifications. Public reads stay as they are.
  - Methods that change (all to `IsAdminUser`):

    | Method(s) | Path | Today | File:line |
    |---|---|---|---|
    | POST | `/api/subscription/revenuecat/setup/plans/` | user | `subscription/revenuecat_views.py:271-273` |
    | POST, PUT | `/api/settings/terms/`, `terms-and-conditions/`, `terms-of-service/` | anon | `setting/views.py:113-114`, `:165-169` |
    | POST, PUT | `/api/settings/privacy/`, `privacy-policy/` | anon | `setting/views.py:172-173`, `:224-228` |
    | POST, PUT | `/api/settings/about/`, `about-us/` | anon | `setting/views.py:231-232`, `:283-287` |
    | POST | `/api/settings/faq/` | anon | `setting/views.py:290-291`, `:338` |
    | PUT, DELETE | `/api/settings/faq/<faq_id>/` | user | `setting/views.py:382-383`, `:430`, `:476` |
    | PUT, POST | `/api/settings/update/<settings_type>/` | user | `setting/views.py:96-98` |
    | POST | `/api/notification/send/` | user | `notificaiton/views.py:103-105`; `notificaiton/urls.py:13` |

  - Unchanged: GET on `terms*`, `privacy*`, `about*` and `faq/` stays anon, GET `faq/<faq_id>/` stays user, and `/api/settings/`, `support/`, `guide/` and `revenuecat/plans/` stay anon. Use per-method `get_permissions()` on the class-based views.
  - Acceptance: for every row above, anonymous callers get 401, authenticated non-staff callers get 403, and staff callers get the current success response. Bodies and envelopes on success do not change.
  - Tests: for each changed endpoint group, anonymous returns 401, a normal user returns 403, and staff returns 200 (201 for `faq/` POST). Each GET listed under Unchanged still works anonymously. For `notification/send/` staff success, mock `NotificationService.send_notification`.
  - Mobile compat: none expected, because the mobile app only reads these. The new 401/403 apply to write methods only. The admin panel keeps working because it sends a staff Bearer token on these writes (`admin-panel/src/components/lib/settingsApiClient.js:21-27`, `:93-105`, `:185-211`).

- [x] S-06 (server) Auth and connection checks for `notification/users/` and the push-triggering "pressed" endpoints (K-S8, K-B8, K-S9) — depends on: —
  - Goal: no anonymous user listing, and no push to users the caller is not connected to.
  - Endpoints and files:
    - `GET /api/notification/users/`: `server/apps/notificaiton/views.py:208-235` (no permission; crash at `:216-229`), `server/apps/notificaiton/urls.py:15`.
    - `POST /api/communicator/content/pressed/` and `POST /api/communicator/sentence/pressed/`: `server/apps/communicatior/views.py:352-408` (`resolve_speaker_and_targets`, unchecked `communicator_id` at `:362-371`), `:411-507` (`ContentPressedView`), `:510-569` (`SentencePressedView`), `server/apps/communicatior/urls.py:72`, `:74`.
  - Acceptance for `notification/users/`:
    - Requires authentication (`IsAuthenticated`); anonymous callers get 401.
    - Staff see all active, unblocked users as today.
    - Non-staff callers see only themselves and the users they share an active `ProfileConnection` with, in either direction.
    - K-B8: uses `profile__full_name` / `profile.full_name` instead of the non-existent `name`, with no 500. Response keys `users[].{id,email,name,display_name}` and `total` are unchanged; for non-staff, `total` counts the scoped set.
  - Acceptance for both pressed endpoints:
    - When `communicator_id` is sent and differs from the caller, the caller must be staff or share an active `ProfileConnection` with that user, in either direction. Otherwise the response is 403 Envelope A via `self.forbidden_response(message=...)` (no `data=` kwarg, K-B4) and no notification is sent. A non-existent id gets the same 403.
    - The check runs before the debounce and before any `NotificationService` call.
    - Omitting `communicator_id` behaves as today.
  - Other push paths (audited, no change): `notification/send/` becomes staff-only in S-05. Activity create/update (`activity/views.py:160-193`, `:240-274`) already notifies only connected users. Invitations (`accounts/views/inviation_views.py:62`, `:116`, `:156`) notify the invite counterpart. Profile update (`accounts/views/profile_views.py:51`) notifies only the caller.
  - Tests:
    - `users/`: anonymous 401; a non-staff user sees only connected users; staff sees all; a user with a profile no longer causes a 500.
    - Pressed endpoints: a connected caregiver gets 200; an unconnected user gets 403 and `send_notification` is not called; a communicator without `communicator_id` gets 200.
  - Mobile compat: request and response shapes unchanged. New 403 when a client sends a `communicator_id` it is not connected to; this used to succeed, or silently fall back to the caller when the id did not exist. Shipped builds should only send connected ids. Verify with the mobile team (SPEC Q1).

### Batch 2: bug fixes, notifications, subscriptions, account switch (approved 2026-12-06)
Run order (backend-dev, one task at a time): **S-07, S-08, S-09, S-14, S-15, S-16, S-17, S-10, S-18, S-11, S-12, S-13.**
Known-issue IDs refer to `docs/SPEC.md` §8. Line numbers were read on 2026-12-06.
The mobile app is live (Play Store, App Store) and RevenueCat is live: every change must be additive and backward compatible.
Same test rules as Batch 1: `python manage.py test` on in-memory SQLite (`server/config/settings/development.py:13-35`). Every new setting goes in `server/config/settings/base.py` with an env default. Mock Mailgun, RevenueCat, Firebase and `NotificationService` network effects. Use LocMem cache where a view uses the cache.
Migrations in this batch: S-12 (`accounts/0005_userprofile_temp_email`) and S-14 (`notificaiton/0003_…`). No new dependencies.

- [x] S-07 (server) Local-dev settings: load `.env` before reading `DEBUG`, ASCII-only startup output, UTF-8 file log — depends on: —
  - Goal: `DEBUG` in `server/.env` picks `development.py` locally. Settings import never crashes on a cp1252 console. The production file log writes UTF-8.
  - Files:
    - `server/config/settings/__init__.py:5-15` (`DEBUG` read at `:8` before any `.env` load; emoji print at `:10`); `base.py` loads `.env` only later (`:12-15`).
    - `server/config/settings/development.py:3` (emoji print).
    - `server/config/settings/production.py:3` (emoji print) and `:104-108` (`file` handler).
  - Acceptance:
    - `__init__.py` reads `BASE_DIR/.env` with `environ.Env.read_env` before `env.bool("DEBUG")` (`BASE_DIR` as in `base.py:10`). Existing process env vars still win.
    - The three startup prints are removed or ASCII-only.
    - The production `file` handler has `'encoding': 'utf-8'`.
    - No other behaviour change.
  - Tests:
    - The full suite passes.
    - Manual: with `DEBUG` unset in the shell and `DEBUG=True` in `server/.env`, `python manage.py diffsettings` shows `DEBUG = True`.
    - Manual: `python manage.py check > out.txt 2>&1` exits 0 on Windows without `PYTHONIOENCODING`.
  - Mobile compat: none.
  - Migration: no. New dependency: no.

- [x] S-08 (server) Admin user list/detail: additive `include_deleted` query param (K-B12) — depends on: —
  - Goal: the admin panel can list and open soft-deleted users so it can restore them.
  - Files:
    - `server/apps/dashboard/views.py:946-1012` (`AllUsersView`; base queryset excludes deleted at `:960`, so the `is_deleted` filter at `:975-976` never matches).
    - `server/apps/dashboard/views.py:1015-1028` (`UserDetailView`, `:1021`).
    - `server/apps/dashboard/urls.py:50-51`.
  - Acceptance:
    - New optional `include_deleted=true|false` (default false) on `GET /api/dashboard/admin/users/` and `GET /api/dashboard/admin/users/<id>/`. Without it, both endpoints behave as today.
    - `include_deleted=true` on the list starts from all users; the existing `is_deleted` filter then works (`include_deleted=true&is_deleted=true` returns deleted users only).
    - `include_deleted=true` on detail returns a deleted user in the same Envelope B shape.
    - Staff only, as today.
  - Tests:
    - Default list excludes a deleted user; with the param it is included; with `is_deleted=true` added, only deleted users are returned.
    - Detail: 404 by default, 200 with the param.
    - Non-staff: 403.
    - Round trip: delete, list with the param, restore (`admin/users/restore/`), user is back in the default list.
  - Mobile compat: none (staff-only `/api/dashboard/admin/*`).
  - Migration: no. New dependency: no.

- [x] S-09 (server) Hygiene: delete unrouted `send_notification_to_all`, webhook logs event type only, mock Mailgun in accounts tests — depends on: —
  - Files:
    - `server/apps/notificaiton/views.py:172-205` (unrouted `send_notification_to_all`, K-D3; keep the imports at `:162-170`).
    - `server/apps/subscription/revenuecat_views.py:480-481` (prints the full event payload); other prints at `:493`, `:585`, `:588`, `:622`, `:625`, `:668`, `:671`.
    - `server/apps/accounts/tests.py:64-77` (registration reaches real Mailgun through `send_otp_email` → `server/apps/accounts/utils/mailgun_service.py:74-80`).
    - `server/apps/accounts/utils/mailgun_service.py:86-103`, `:130-140` (emoji prints).
  - Acceptance:
    - `send_notification_to_all` is deleted and nothing references it.
    - The webhook logs the event type only (`logger.info`). It never logs the payload, `app_user_id` or emails.
    - The other prints in `revenuecat_views.py` become logger calls using ids, not emails.
    - Webhook status codes and bodies are unchanged.
    - `accounts/tests.py` patches `MailgunEmailService.send_transactional_email` at module level, so no test makes a real HTTP call.
    - Mailgun prints become logger calls with no emoji, no API key and no full response body.
  - Tests:
    - `assertLogs` on a webhook call: event type present, `app_user_id` value absent.
    - The registration test asserts the Mailgun mock was called with the new user's email.
    - The full suite passes with no network access.
  - Mobile compat: none.
  - Migration: no. New dependency: no.

- [x] S-14 (server) Notification fan-out: one inbox row per user, role targeting, campaign flag (K-B6) — depends on: S-09
  - Goal: scheduled and broadcast sends behave like the voice-notification path (one inbox row per user, preferences and dedup respected), without changing anything for existing callers.
  - Files:
    - `server/apps/notificaiton/models.py:5-57` (`ScheduledNotification`).
    - `server/apps/notificaiton/tasks.py:376-473` (`send_scheduled_notification`: one row per channel at `:417-441`; status `'processing'` at `:393` is not a choice).
    - `server/apps/notificaiton/services/notification_service.py:11-86`.
    - new `server/apps/notificaiton/migrations/0003_…`.
    - `server/apps/notificaiton/tests.py`.
  - Acceptance:
    - `send_scheduled_notification` calls `NotificationService.send_notification(user.id, title, message, notification_types=<list>, data=…, scheduled_notification=<campaign>)` once per target user.
    - `NotificationService.send_notification` gets optional keyword arguments `scheduled_notification=None` and `push_queue=None`. With the defaults, behaviour is byte-identical for every existing caller (content/sentence pressed, activity, invitations, profile).
    - Model changes (one migration):
      - `ScheduledNotification.is_immediate = BooleanField(default=False)`;
      - `('processing', 'Processing')` added to `STATUS_CHOICES`;
      - `RECIPIENT_CHOICES` gains `caregivers` and `communicators`.
    - `get_target_users()` filters active users by `profile__role` for the two new types; `all` and `specific` are unchanged.
    - `sent_count` = users who got an inbox row. Users skipped by preferences or dedup are not counted as failed. A second task run for the same campaign sends nothing.
  - Tests (Celery eager, `send_push_notification` mocked):
    - A push + in_app scheduled send creates exactly 1 row per user, linked to the campaign.
    - A user with `push_enabled=False` gets no push.
    - `caregivers` / `communicators` targeting.
    - A second run of the same campaign sends nothing.
    - Regression: `content/pressed/` and `sentence/pressed/` still create one row with the same title, message and `data` keys, and queue the push once.
  - Mobile compat: voice pushes ("<name> said something", `event: content_spoken|sentence_built`) are unchanged. Scheduled sends now create 1 inbox row per user instead of 1 per channel, so users see fewer duplicates and a lower unread count.
  - Migration: yes (additive field plus choice changes). New dependency: no.

- [x] S-15 (server) Admin send-immediate via Celery campaign, reserved data keys, accurate history and stats (K-B7, K-B20) — depends on: S-14
  - Goal: an admin broadcast never blocks the API (production runs a single sync Gunicorn worker, `server/docker-compose-prod.yml:17`), never duplicates inbox rows, cannot imitate a voice event, and shows up once in the admin history.
  - Files:
    - `server/apps/notificaiton/views.py:344-412` (`schedule_notification`), `:415-488` (`send_immediate_notification`: in-request loop plus extra per-channel rows at `:463-473`).
    - `server/apps/notificaiton/views.py:567-756` (`admin_notifications_unified`: placeholder creator at `:693-697`; `created_by` filter not applied to immediate rows at `:637-645`).
    - `server/apps/notificaiton/views.py:759-856` (`admin_notifications_stats` counts every notification as immediate at `:786-791`, `:818-820`).
    - `server/config/settings/base.py`; `server/apps/notificaiton/tests.py`.
  - New setting: `ADMIN_NOTIFICATION_QUEUE` (env, default `""` = default Celery queue). Campaign pushes use it, so ops can later move broadcasts off the queue that carries voice pushes.
  - Acceptance:
    - send-immediate:
      - Validation as today.
      - Creates `ScheduledNotification(is_immediate=True, scheduled_at=now, status='pending', created_by=<admin>, …)` and enqueues `send_scheduled_notification`. The fan-out never runs in the request.
      - If the broker is unavailable, the row stays `pending` (beat retries it).
      - Response keeps `message`, `sent_count` (0 when queued) and `total_users`, and adds `queued` (bool) and `notification_id`.
    - `admin/schedule/` and send-immediate both accept `recipient_type` `caregivers` and `communicators`.
    - Both endpoints reject these reserved `data` keys with 400 `{"error": "…"}`: `event`, `word`, `sentence`, `communicator_id`, `communicator_name`, `content_type`, `content_id`.
    - Unified list:
      - `is_immediate` campaigns are listed once as `type: "immediate"` with real target, sent and failed counts and the real `created_by`;
      - legacy per-recipient immediate rows are still listed as today;
      - the `created_by` filter also applies to them.
    - Stats: "immediate" counts only admin campaigns plus legacy rows whose `created_by` is staff. Voice notifications are never counted.
    - `delete/` and `bulk-delete/` are unchanged.
  - Tests:
    - send-immediate to specific users and to `all`: one campaign, one inbox row per user, response keys present (`message`, `sent_count`, `total_users`, `queued`, `notification_id`).
    - Reserved key: 400. Non-staff: 403.
    - Unified list shows the campaign once with the real creator.
    - Stats ignore content/sentence-pressed notifications.
    - Cancelling a pending scheduled campaign still works.
    - The JSON `__contains` type filter cannot run on SQLite; document it in the test file.
  - Mobile compat: admin-only endpoints. Users receive broadcast pushes with data `{"type": "notification"}`, as the current code sends. Before the first real broadcast, confirm SPEC Q14 (how the app handles these pushes).
  - Migration: no. New dependency: no.

- [x] S-16 (server) RevenueCat CANCELLATION keeps Pro until the paid period ends (K-B13, Q5) — depends on: S-09
  - Goal: turning off auto-renew keeps Pro until the expiration date. Only `EXPIRATION`, or the expiry date passing on a cancelled subscription, removes Pro.
  - Files:
    - `server/apps/subscription/revenuecat_views.py:483-488` (`CANCELLATION` and `EXPIRATION` share a handler).
    - `:591-625` (`_handle_subscription_cancelled` clears entitlements and sets `canceled` at `:616-619`).
    - `:628-671` (`_handle_subscription_reactivated` overwrites entitlements, possibly with `[]`).
    - `:497-588` (activation never clears `canceled_at`).
    - `:112-158` (link-user derive step always sets `canceled_at=None` at `:146`).
    - `:323-367` (`subscription_status`).
    - `server/apps/subscription/models.py:69-76` (`is_pro`).
    - `server/apps/subscription/tests.py`.
  - Acceptance:
    - `CANCELLATION` has its own handler. It:
      - sets `canceled_at` (event timestamp, else now);
      - updates `current_period_end` from `expiration_at_ms` when present;
      - keeps `status` and `active_entitlements`.
      If the expiration is at or before now (refunds arrive as CANCELLATION with an immediate expiry), it behaves like `EXPIRATION`.
    - `EXPIRATION` behaves as today (`status='canceled'`, entitlements cleared).
    - `UNCANCELLATION` clears `canceled_at` and replaces entitlements only when the event carries a non-empty list.
    - Activation events (`INITIAL_PURCHASE`, `RENEWAL`, `NON_RENEWING_PURCHASE`) clear `canceled_at`.
    - `is_pro` also returns False when `canceled_at` is set and `current_period_end` is in the past. Subscriptions that were never cancelled keep today's rule (no expiry check), so a missed RENEWAL webhook cannot remove Pro.
    - The link-user derive step sets `canceled_at` from RevenueCat `subscriptions[product].unsubscribe_detected_at` when present.
    - `GET /api/subscription/revenuecat/status/` adds `canceled_at` (ISO string or null) to the with-subscription body. All other keys are unchanged.
  - Tests:
    - CANCELLATION with a future expiry: `is_pro` true, status unchanged, `canceled_at` set, `current_period_end` updated. A following EXPIRATION: `is_pro` false.
    - CANCELLATION with a past expiry: `is_pro` false immediately.
    - Cancelled with a past `current_period_end` and no EXPIRATION: `is_pro` false.
    - Never cancelled with a past `current_period_end`: still Pro (unchanged).
    - UNCANCELLATION without `entitlement_ids` keeps entitlements and clears `canceled_at`.
    - A re-purchase clears `canceled_at`.
    - Status endpoint returns `canceled_at`.
    - The existing EXPIRATION test (`server/apps/subscription/tests.py:317-320`) still passes.
  - Mobile compat: this is the requested behaviour change. After cancelling, `is_pro` stays true and `status` stays `active`/`trialing` until expiry. One additive response key (`canceled_at`). No other shape change.
  - Migration: no. New dependency: no.

- [x] S-17 (server) Account-switch direction rule (K-S10, Q10) — depends on: —
  - Goal:
    - A communicator signed in as a communicator can never switch to a caregiver.
    - A caregiver can switch into a communicator they are connected to, and from there back to their own caregiver account.
    - User decision 2026-12-06: strict, no grace period.
  - Endpoint: `POST /api/auth/connections/switch/`.
  - Files:
    - `server/apps/accounts/views/inviation_views.py:345-393` (`SwitchAccountView`: connection checked in both directions at `:369-373`; superuser bypass at `:375`; denial is 400 at `:376`).
    - `server/apps/accounts/urls.py:72`; `server/apps/accounts/tests.py`.
  - Acceptance:
    - Caregiver → communicator: allowed only when the caller's `profile.role == 'caregiver'` and an active `ProfileConnection(caregiver=caller, communicator=target)` exists. The issued refresh and access tokens carry the signed claim `acting_caregiver_id=<caregiver id>`. SimpleJWT copies refresh claims into access tokens and keeps them on rotation.
    - Back to the caregiver: allowed only when `request.auth["acting_caregiver_id"] == target_user_id`. Plain caregiver tokens (no claim) are issued. The connection does not need to be active any more.
    - A token carrying the claim may switch to another communicator connected to that same caregiver; the new tokens keep the claim.
    - Every other combination is denied, including a communicator using its own login token to reach its caregiver.
    - Superuser behaviour (`:375`) is unchanged.
    - Unchanged errors: missing id 400, inactive/blocked/deleted target 400, unknown id 404. The success response is unchanged.
    - Denial is 403 Envelope A via `self.forbidden_response`, same message as today:
      ```json
      {"success": false, "message": "You do not have permission to switch to this linked profile.", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 403, "error_code": "PERMISSION_DENIED"}
      ```
  - Tests:
    1. Communicator → caregiver: 403, no tokens.
    2. Caregiver → connected communicator: 200, token has the claim.
    3. Caregiver-in-communicator → own caregiver: 200.
    4. Caregiver → unconnected communicator: 403.
    5. Caregiver-in-communicator → a different caregiver: 403.
    6. Caregiver-in-communicator → a second connected communicator: 200.
    7. `token/refresh/` on a switched refresh token keeps the claim, and switch-back still works.
    8. Success keys `access`, `refresh`, `user_id`, `role`, `is_active`, `user` unchanged.
  - Mobile compat:
    - Denials change from 400 to 403 (same envelope and message).
    - Communicator → caregiver switching now fails.
    - Switched JWTs carry one extra claim.
    - One-time effect at deploy: a caregiver who is switched into a communicator at that moment holds a token without the claim. Their switch-back gets 403 and they must log in again.
  - Migration: no. New dependency: no.

- [x] S-10 (server) RevenueCat `link-user`: subscriber-ownership check (observe mode by default) and race fixes — depends on: —
  - Goal: no client can link another user's RevenueCat id, and no live paying user loses Pro. Ownership enforcement stays off until the id types in production are known (SPEC Q13, task S-18).
  - Endpoint: `POST|PUT /api/subscription/revenuecat/link-user/`.
  - Files: `server/apps/subscription/revenuecat_views.py`:
    - `:161-320` (`link_revenuecat_user`);
    - `:194` (ownership check runs before the lock);
    - `:200-202` (row created outside the lock);
    - `:206-216` (RevenueCat lookup);
    - `:220-262` (transaction; first-link race on the OneToOne `user` at `:232-234`, `server/apps/subscription/models.py:49`);
    - `:72-85` (`_revenuecat_id_owned_by_other_user`);
    - `:88-103` (`_fetch_revenuecat_subscriber`).
    Also `server/config/settings/base.py` and `server/apps/subscription/tests.py`.
  - New setting: `REVENUECAT_ENFORCE_OWNERSHIP` (env bool, default False).
  - Acceptance:
    - Ownership is proven when any of these holds ("the caller" = `str(user.id)` or `user.email`, case-insensitive):
      1. the requested id equals the caller's id or email;
      2. `subscriber.original_app_user_id` matches the caller;
      3. a `subscriber.aliases` list matches the caller, if the response has one (treat missing as empty; check RevenueCat's docs);
      4. the caller's own `UserSubscription` already stores this id.
    - Key set, enforcement off (observe mode): ownership is evaluated and logged by category only (`requested-id`, `original`, `alias`, `stored-binding`, `not-proven`; no ids or emails). State is applied as in S-04.
    - Key set, enforcement on, ownership not proven: `linked: false`, no entitlement applied, anonymous webhook row not claimed, caller's binding unchanged, 200 with stored state. A RevenueCat error on a new binding fails closed (no binding change); existing bindings stay.
    - No key: S-04 behaviour (link plus anonymous-record claim) and a warning log on each call.
    - Races, in all modes:
      - The RevenueCat HTTP call stays outside the transaction.
      - Inside `transaction.atomic()`: lock the caller's `User` row first, then run `_revenuecat_id_owned_by_other_user` (moved from `:194`), then lock the subscription rows.
      - A missing caller row is created with `get_or_create(user=user)` under the lock, including on the "owned by other user" path.
      - The claim path survives a concurrent webhook `get_or_create(user=…)` (`:528`): no IntegrityError, no 500, at most one row per user.
    - Request and response shapes unchanged.
  - Tests (SQLite cannot run real concurrency; races are simulated via mock side effects):
    - Enforcement on:
      - `original_app_user_id == str(user.id)`: Pro.
      - Unrelated original: `linked: false`, no Pro, anonymous row not claimed.
      - Alias match: Pro.
      - RevenueCat error on a new id: no binding change.
    - Enforcement off and not proven: still Pro, `not-proven` logged without ids.
    - No key: claim works and the warning is logged.
    - The mocked fetch binds the id to another user: `linked: false` (proves the check runs under the lock).
    - The mocked fetch creates the caller's row: 200 and exactly one row.
    - Anonymous caller: 401.
  - Mobile compat: none with the defaults. Do not set `REVENUECAT_ENFORCE_OWNERSHIP=True` until S-18 shows that live ids are Django ids or emails (SPEC Q13).
  - Migration: no. New dependency: no.

- [x] S-18 (server) Read-only `revenuecat_id_report` management command (Q13) — depends on: —
  - Goal: measure which RevenueCat id types the live app sends, without exposing personal data.
  - Files: new `server/apps/subscription/management/commands/revenuecat_id_report.py`; `server/apps/subscription/tests.py`.
  - Acceptance:
    - `python manage.py revenuecat_id_report` prints counts only (no ids or emails) of stored `UserSubscription.revenuecat_user_id` values, split into: equal to the owner's Django id; equal to the owner's email (case-insensitive); `$RCAnonymousID:` prefix; other; empty.
    - Linked and unlinked (`user` NULL) rows are reported separately.
    - Read-only.
  - Tests: one row of each kind; `call_command` output has the right counts and contains no email.
  - Mobile compat: none.
  - Migration: no. New dependency: no.

- [x] S-11 (server) Fix resend-otp NameError (K-B1) and paywall `forbidden_response` 500 (K-B4) — depends on: —
  - Files:
    - `server/apps/accounts/views/auth_views.py:1-45` (no `from rest_framework import serializers`, but `:253` catches `serializers.ValidationError`).
    - `server/apps/accounts/serializers.py:250-285` (`send_otp` raises at `:260`, `:266`).
    - `server/apps/setting/utils/mixins.py:226-232` (`forbidden_response` takes no `data`).
    - Callers passing `data=`: `server/apps/caregiver/views.py:863-871` (`CreateCaregiverItemView`), `server/apps/communicatior/views.py:628-636` (`UploadCustomImageView`).
  - Acceptance:
    - K-B1 (`POST /api/auth/resend-otp/`):
      - blocked user: 400 Envelope A "Your account has been suspended. Please contact support.";
      - already verified with `purpose=verification`: 400 "Email is already verified";
      - unknown email: still 200.
    - K-B4:
      - `forbidden_response(message=…, data=None)` adds `data` to the body when given. Existing callers are unchanged.
      - Non-Pro `content/create-item/` with an image, and non-Pro `upload-custom-image/`, return 403 Envelope A with `error_code: "PERMISSION_DENIED"` and `data: {"requires_subscription": true, "is_pro": false, "feature": "custom_image_upload"}`.
  - Tests:
    - resend-otp: blocked 400, already verified 400, unknown 200 (Mailgun mocked).
    - Both paywall endpoints: 403 with `data.requires_subscription` true.
    - An existing `forbidden_response(message=…)` caller (S-06 pressed endpoints) is unchanged.
  - Mobile compat: 500 becomes 400/403. Envelope A; `data` is additive.
  - Migration: no. New dependency: no.

- [x] S-12 (server) Working email-change flow (K-B2) — depends on: —
  - Endpoints: `PUT|PATCH /api/auth/profile/update/` and `POST /api/auth/profile/verify-email-change/`.
  - Files:
    - `server/apps/accounts/serializers.py:556-619` (`ProfileUpdateSerializer`: case-sensitive compare at `:567`/`:582`; unsaved `temp_email` at `:587`; `send_mail` at `:599-605`).
    - `server/apps/accounts/serializers.py:622-670` (`VerifyEmailChangeSerializer`: `:629`, `:651`, `:659`; `send_mail` at `:662-668`).
    - `server/apps/accounts/models.py:132-196` (`UserProfile`).
    - `server/apps/accounts/utils/send_otp_email.py:7-30` (always mails `user.email` at `:25`; subject at `:10-12`).
    - `server/apps/accounts/views/auth_views.py:366-406`.
    - new `server/apps/accounts/migrations/0005_userprofile_temp_email.py`.
  - Acceptance:
    - New field `UserProfile.temp_email = EmailField(null=True, blank=True)`.
    - The new email is normalised (lower/strip) and compared case-insensitively with the current one; the same email in a different case is a no-op. Uniqueness is checked with `email__iexact` against other users.
    - On a change:
      - store `temp_email`;
      - invalidate earlier unused `email_change` OTPs;
      - create an OTP (10 min);
      - send it via Mailgun to the **new** address (`send_otp_email` gets an optional `to_email` and an "Email Change Code" subject).
    - On verify with a valid OTP:
      - re-check uniqueness;
      - set `user.email` to `temp_email` and clear `temp_email`;
      - mark the OTP used;
      - send a best-effort Mailgun notice to the old address (a mail failure is logged, never a 500).
    - No `send_mail` / `DEFAULT_FROM_EMAIL` remains.
    - Response shapes unchanged: the raw serializer body plus `email_verification_pending` and `message`; `{"detail": "Email successfully updated."}`; DRF-style 400s.
  - Tests:
    - Change request: `temp_email` set, OTP created, Mailgun mock called with the new address, `email_verification_pending: true`, and `email` still shows the old address.
    - Correct OTP: email changed, notice sent to the old address.
    - Wrong OTP: 400. No pending change: 400.
    - Email taken by another user (case-insensitive) at request time and at verify time: 400 and no change.
    - Same email in a different case: no OTP sent.
  - Mobile compat: paths, fields and response keys unchanged. Both endpoints used to 500 on any email change; payloads that resend the current email in a different case used to 500 and now succeed.
  - Migration: yes (`accounts/0005`, additive nullable field). New dependency: no.

- [x] S-13 (server) OTP brute-force lockout (K-S11) — depends on: S-12
  - Files: OTP checks in `server/apps/accounts/serializers.py`:
    - `:165-198` and the duplicate `:200-233` (`VerifyEmailSerializer`; the second definition wins, K-D4; remove the duplicate);
    - `:319-348` (reset-verify-otp);
    - `:351-397` (reset-confirm);
    - `:622-644` (verify-email-change, after S-12).
    Also `server/config/settings/base.py`.
  - No model change: codes are looked up by value, so a wrong guess finds no row to count against. The counter lives in the Django cache (Redis in production, LocMem in tests).
  - New settings (env, `base.py`): `OTP_MAX_FAILED_ATTEMPTS` (default 5), `OTP_LOCKOUT_SECONDS` (default 900).
  - Acceptance:
    - Each wrong code for an existing user increments `otp_fail:<purpose>:<user_id>`; the TTL is set to `OTP_LOCKOUT_SECONDS` at the first failure.
    - At the limit, every unused OTP of that user and purpose is marked `is_used=True`.
    - While locked, every code is rejected, including the correct one: 400 with `errors.otp` "Too many incorrect attempts. Request a new code and try again later.", in the endpoint's existing error shape.
    - A success clears the counter. Resending an OTP does not reset it.
    - reset-verify-otp and reset-confirm share the `password_reset` counter.
  - Tests (`@override_settings` with LocMem):
    - 5 wrong codes, then the correct code: rejected, and the user stays inactive. Outstanding OTPs are burned.
    - After the cache entry is cleared, a new OTP works.
    - 4 wrong codes then the correct one: success, counter reset.
    - Another user is unaffected.
    - verify-email-change is covered.
  - Mobile compat: same 400 shape with `errors.otp`. Behaviour change: after 5 wrong tries the user must wait and request a new code; even the right code is refused during the lockout.
  - Migration: no. New dependency: no.

### Batch 2 follow-up: pre-deploy fixes (approved 2026-12-06)
Run order (backend-dev, one task at a time): **S-25, S-26.**
Found in the Batch 2 server review. IDs S-19 to S-24 were reserved for the Batch 3 proposal, approved 2026-12-07 (see the Batch 3 section below).
Same test rules as Batch 2: `python manage.py test` on in-memory SQLite, and mock Mailgun, RevenueCat, Firebase and other external services.
Migrations in this block: S-25 (`subscription/0005_clear_stale_canceled_at`, data only). No new dependencies.

- [x] S-25 (server) Clear stale `canceled_at` on active subscriptions (data migration) — depends on: S-16
  - Why:
    - Before S-16, the activation webhook set `status='active'` without clearing `canceled_at`. Users who cancelled or expired and later re-subscribed can be `active` with an old `canceled_at`.
    - Under S-16's `UserSubscription.is_pro` rule (`server/apps/subscription/models.py`), they would lose Pro when `current_period_end` passes before a RENEWAL webhook arrives.
    - `GET /api/subscription/revenuecat/status/` would show them a non-null `canceled_at`.
  - Files: new `server/apps/subscription/migrations/0005_clear_stale_canceled_at.py`; `server/apps/subscription/tests.py`.
  - Acceptance:
    - A data migration (`RunPython`, models via `apps.get_model`).
    - It sets `canceled_at = NULL` only where all of these hold:
      - `status IN ('active', 'trialing')`;
      - `canceled_at IS NOT NULL`;
      - `current_period_start IS NOT NULL`;
      - `canceled_at < current_period_start`.
    - A cancellation inside the current period (`canceled_at >= current_period_start`, the legit S-16 case) is never touched.
    - Rows with `current_period_start IS NULL` are left as they are.
    - Uses `.update()` on the filtered queryset, not per-row saves. `.update()` does not bump `auto_now` (`updated_at`); the migration docstring says so. No other change to `updated_at` semantics.
    - Reverse = no-op.
    - Prints one ASCII line with the number of rows cleared and the number skipped because `current_period_start` is null. No user ids or emails.
    - `makemigrations --check` is clean, and no committed migration is edited.
  - Tests (run the migration function against fixture rows):
    - An active row with `canceled_at` before the period start is cleared.
    - An active row with an in-period `canceled_at` is kept.
    - `canceled` and `expired` rows are untouched.
    - A row with null `current_period_start` is untouched.
    - The full suite passes.
  - Mobile compat: none in shape. Affected users keep Pro as intended, and `revenuecat/status/` shows `canceled_at: null` for them.
  - Migration: yes (data only, `subscription/0005`). New dependency: no.

- [x] S-26 (server) Batch 2 hardening — depends on: S-15
  - Files:
    - `server/apps/notificaiton/views.py` (`schedule_notification`, `send_immediate_notification`);
    - `server/apps/notificaiton/tasks.py` (logs around `:158`, `:168`, `:260`, `:317`, `:320`; push data at `:177`; dead `_should_send_to_user` around `:465`);
    - `server/config/settings/base.py` (`SPECTACULAR_SETTINGS['DESCRIPTION']` around `:155`);
    - `server/apps/accounts/views/inviation_views.py` (line endings);
    - `server/apps/notificaiton/tests.py`.
  - Acceptance:
    1. `POST /api/notification/admin/send-immediate/` and `admin/schedule/` return 400 when `data` is present and not a JSON object. Use the raw `{"error": "…"}` shape these views already use, for example `{"error": "data must be an object"}`. Today a non-dict `data` makes every per-user push fail at `notificaiton/tasks.py:177` (`notification.data.items()`).
    2. Logs in `server/apps/notificaiton/tasks.py` (around `:158`, `:168`, `:260`, `:317`, `:320`) contain user emails and FCM token prefixes. Log user ids only, and no token fragments.
    3. Delete the dead `_should_send_to_user` in `server/apps/notificaiton/tasks.py` (around `:465`) after confirming nothing references it.
    4. `SPECTACULAR_SETTINGS['DESCRIPTION']` in `server/config/settings/base.py` (around `:155`) is ASCII-only, so `manage.py diffsettings > file` works on Windows. The wording stays.
    5. Line endings of `server/apps/accounts/views/inviation_views.py` go back to what the file used at HEAD (git shows about 900 changed lines, only about 64 real). Acceptance: `git diff --stat` for that file shows roughly the real change size.
  - Tests:
    - Both endpoints: a non-object `data` (for example a list or a string) returns 400 `{"error": …}`.
    - A send (external services mocked) does not log an email address.
    - The full suite passes.
  - Mobile compat: no API shape change. The only new behaviour is the 400 for a non-object `data` on two staff-only endpoints, an input that already failed at send time.
  - Migration: no. New dependency: no.

### Batch 3: core-first AAC redesign (approved 2026-12-07)
Run order (backend-dev, one task at a time): **S-19, S-24, S-20, S-21, S-22, S-23, S-27, S-28.** S-24 runs second on purpose: it is self-contained (task + helper, no board dependency), so S-22, S-27 and S-28 call the helper instead of being patched later.
Source: `docs/proposals/batch3-plan.md` (design decisions D-C1..D-C10 in its §0, assumed answers Q-C2..Q-C11 in its §3; both copied into `docs/SPEC.md`). Line numbers were read on 2026-12-07.
The mobile app is live and the mobile developer builds against `docs/proposals/mobile-integration-batch3.md`: every change is additive; existing endpoints, fields and behaviour do not change. Same test rules as Batch 2: `python manage.py test` on in-memory SQLite, Celery eager, mock Firebase (`firebase_admin.messaging.send_each_for_multicast`), Mailgun and RevenueCat. Every new setting goes in `server/config/settings/base.py` with an env default. Migrations in this batch: S-19 (`dashboard/0002_board_boardslot`), S-23 (`dashboard/0003_quickspeakslot`, `dashboard/0004_seed_quick_speak_slots`, data). No new dependencies.
Contract: `docs/API_CONTRACT.md` §5.14-§5.17 (mobile), §6.3 (staff), §9.6 (silent push); schema `docs/DB_SCHEMA.md` §4.5-§4.7.
Contract changes approved 2026-12-07 after the server code review (task text below updated; no task added or removed): **B1** `config_version` = SUM of all board versions, ETag includes every board's `key:version:is_active`, a Django-admin change to any board field (`is_active`, `title`, `order`, `columns`, `rows`) bumps its version and pushes (S-21, S-22, S-24); **S2** Quick Speak `version` in unix milliseconds (S-23, S-27, S-28, S-24); **S5** a deleted / inactive user copy of a word or category on a board, or of a word or Quick Speak in a Quick Speak slot, falls back to the default (S-21, S-23, S-27); **S7 / Q-C10** "hidden": the seed creates "Core Words" and missing "Things" / "Places" with `is_active=False` and reports reused inactive rows (S-20), board category slots ignore `is_active` and the existing category item endpoints open a board-referenced hidden category (S-21). Mobile hand-off doc v0.7.

```
S-19 ──┬── S-20
       ├── S-21
       ├── S-22 ──── (uses S-24 helper)
       ├── S-23 ──── S-27 ──── S-28
       └── S-24
```

- [x] S-19 (server) Core board models `Board` and `BoardSlot` with migration and Django admin — depends on: —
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

- [x] S-24 (server) Silent `board_updated` sync push: Celery task and helper — depends on: —
  - Goal: a data-only FCM push that tells the app to refetch boards or Quick Speak slots. No `Notification` row, no alert, never spoken. Writers in S-22, S-27 and S-28 call one helper.
  - Endpoints: none.
  - Files:
    - `server/apps/notificaiton/tasks.py` (new task after `send_push_notification`, `:105-241`; reuse the token selection at `:141-156` and `_handle_failed_tokens` at `:328`);
    - new `server/apps/notificaiton/services/sync_push.py` (helper `notify_board_updated(scope, communicator_id=None, version=None, user_ids=None)`);
    - `server/config/settings/base.py` (new setting `BOARD_SYNC_PUSH_DELAY_SECONDS`, env int, default 60);
    - `server/apps/notificaiton/tests.py`.
  - Acceptance:
    - Task `send_board_sync_push(user_ids, data)` (`bind=True, max_retries=3`): `user_ids=None` means every active, unblocked, non-deleted user; otherwise the given ids. Collects the latest active token per `ios` / `android` device plus other tokens per user (same rule as `:141-156`), de-duplicates, and sends `messaging.MulticastMessage(data=data, android=AndroidConfig(priority='high'), apns=APNSConfig(headers={'apns-push-type': 'background', 'apns-priority': '5'}, payload=APNSPayload(aps=Aps(content_available=True))), tokens=chunk)` in chunks of 500 with `messaging.send_each_for_multicast`. **No `notification` block.** Failed tokens go through `_handle_failed_tokens`. Logs user counts only (no emails, no token fragments, S-26 rule).
    - `data` is always `{"type": "board_updated", "scope": <"boards" | "quick_speak_slots">, "version": "<int>"}` plus `"communicator_id": "<id>"` only when the push is for one communicator. All values are strings. `version` (approved 2026-12-07): for `boards`, the SUM of the versions of all boards (B1, the same `config_version` as S-21); for `quick_speak_slots`, the slot `version` in unix **milliseconds** (S2, S-23). The helper passes through the value its caller computes; the coalescing compare (`version` still equals the cached value) works for both because both only increase.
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

- [x] S-20 (server) Idempotent seed command `seed_core_boards` — depends on: S-19
  - Goal: find or create the 53 core words as default items, find or create the four shortcut categories, and build `home_1` and `home_2` from the brief's slot maps (hand-off doc §6). Never overwrite a slot staff have edited. Report words without artwork or audio instead of blocking (Q-C2 assumption).
  - Endpoints: none.
  - Files: new `server/apps/dashboard/management/commands/seed_core_boards.py` (next to `import_chatterbee_symbols.py`, `repair_customized_items.py`); `server/apps/dashboard/tests.py`.
  - Acceptance:
    - Word list and slot maps are module constants, exactly the hand-off doc §6: `home_1` slots 1-24 words, 25-28 categories People / Food / Things / Places, 29 `nav` → `categories` (label "Categories"), 30 `nav` → `home_2` (label "More"); `home_2` slots 1-29 words, 30 `nav` → `back` (label "Back"). Slot 19 of `home_1` is the **word** "more".
    - Default root category "Core Words" (`user=None`, `main_category=None`, `en` name) is found by `translations__name__iexact` or created. When created, it is created **hidden** (`is_active=False`, Q-C10 answered 2026-12-07), so it does not appear in `categories/` / `content/` on live builds. An existing "Core Words" is reused as is (its `is_active` is never changed).
    - Each word is looked up among default items (`user=None`, `is_deleted=False`) by `translations__word__iexact` and `translations__language_code='en'`; when several match, prefer one in "Core Words", else the lowest id; when none, create it in "Core Words" with the `en` word only. Existing items are never modified.
    - Each shortcut category is a default root category found by `en` name (iexact) or created empty. A missing "Things" or "Places" is created **hidden** (`is_active=False`, Q-C10); a missing "People" or "Food" is created visible (confirmed 2026-12-07; both are expected to exist already). Found categories are reused as is, active or not (board category slots ignore `is_active`, S-21).
    - Boards: `home_1` (`title` "Core vocabulary", `order` 1), `home_2` (`title` "Vocabulary page 2", `order` 2), 6 × 5, created when missing. For each slot in the maps: if the `BoardSlot` row is missing, create it; if it exists and `staff_edited_at IS NULL`, update it to the map; if `staff_edited_at` is set, leave it and report "kept staff edit". `version` is bumped once per board, only when at least one slot changed.
    - Output (ASCII, one line each): counts of items found / created, categories found / created (and how many were created hidden), slots created / updated / kept; then one line per word missing `image_icon` and one per word missing `en` `speak`, plus totals; then one line per **inactive** default item it reused (`Reused inactive item: <word> (id <n>)`: that word slot shows `empty` until staff activate the item) and one per inactive default category it reused (`Reused inactive category: <name> (id <n>)`), plus totals. Exit code 0 in every case. `--dry-run` prints the same report and writes nothing.
    - Running the command twice changes nothing on the second run (no version bump, same counts, zero created).
  - Tests: fresh DB → 2 boards, 60 slots (53 word, 4 category, 3 nav), 53 default items, 5 categories, of which "Core Words", "Things" and "Places" have `is_active=False` and "People", "Food" `is_active=True`; `GET /api/communicator/categories/` for a communicator does not list the three hidden ones; second run → identical rows and versions; a slot with `staff_edited_at` set is not changed; `--dry-run` on a fresh DB creates nothing; the missing-media report lists a word created without an image; an inactive pre-existing default item matching a core word is reused and reported.
  - Mobile compat: none (the new rows are only visible through the new endpoints). Existing categories and items are not modified. Q-C10 answered **hidden** (2026-12-07): "Core Words" and any newly created "Things" / "Places" are `is_active=False`, so the category list of current builds does not change (unless "People" / "Food" are missing, which is not expected). The core words are active items and can appear in `search/` with `category_name` "Core Words".
  - Migration: no. New dependency: no.

- [x] S-21 (server) Board read API for the app: `GET /api/communicator/boards/` and `GET /api/communicator/boards/<key>/` — depends on: S-19
  - Goal: the app loads every default board with slots resolved for the target communicator, with `ETag` / `304` and a `config_version` for the offline cache. Additive; no existing endpoint changes.
  - Endpoints: `GET /api/communicator/boards/?lang=&communicator_id=&buddy_mode=`, `GET /api/communicator/boards/<key>/` (same params). Contract: API_CONTRACT §5.14 and §5.15.
  - Files:
    - new `server/apps/communicatior/board_views.py` (`BoardsListView`, `BoardDetailView`, both `(APIView, BaseResponseMixin)` with `IsAuthenticated`, as `content_views.py:33-44`);
    - `server/apps/dashboard/utils.py` (new `resolve_board_slot(slot, target_user, lang, request)` and `serialize_board(board, target_user, lang, request)`; reuse `serialize_item_simple` `:268-288`, `resolve_category_for_user` `:185-210`, `get_safe_file_url` `:4-16`);
    - `server/apps/communicatior/urls.py` (two new paths next to the lightweight content APIs, `:26-41`);
    - `server/apps/communicatior/content_views.py` (`CategoryItemsView`, `SubCategoryItemsView`: hidden-board-category exception, Q-C10) or the category lookup they call in `server/apps/dashboard/utils.py`;
    - `server/apps/communicatior/tests.py`.
  - Acceptance:
    - Target user via `resolve_content_target_user` (`server/apps/dashboard/utils.py:213-265`): same 400 / 403 / 404 rules and messages as the content API. `lang` default `en`; `buddy_mode` via `resolve_buddy_mode` (`content_views.py:24-30`), **echoed** as `is_buddy_mode` but not used to filter slots in Phase 1 (Q-C5).
    - Boards: `Board.objects.filter(is_active=True).order_by('order', 'id')`, each with every slot `1..slot_count` in order; a missing `BoardSlot` row is `{"slot": n, "type": "empty"}`.
    - Slot resolution:
      - `word`: the slot's default item must exist, be `is_active` and not deleted, else empty. If the target has an **active, non-deleted** copy (`Item(user=target, parent_item=slot.item, is_active=True, is_deleted=False)`, lowest id) → use the copy; a deleted or inactive copy is ignored and the **default** is shown (S5, approved 2026-12-07; was "empty"). The item's category `is_active` is not checked. Payload `item` = `serialize_item_simple(...)` (includes `order`).
      - `category`: the slot's default category must exist and not be deleted, else empty; its `is_active` is **ignored** (Q-C10: hidden categories still resolve on boards). If the target has an active, non-deleted copy (`parent_category`) → use the copy; a deleted or inactive copy → the **default** (S5, same rule as words). Do not call `resolve_category_for_user` for the default here, because it filters `is_active=True`. Payload `category = {id, kind, name, color, image_icon}` with `kind` `category` when `main_category_id` is null, else `sub_category`.
      - `nav`: `{slot, type: "nav", target: nav_target, label}`.
      - `empty` or a slot whose reference is missing: `{slot, type: "empty"}`.
    - `categories/<id>/items/` and `sub-categories/<id>/items/` (existing, API_CONTRACT §2.2 / §2.3, Q-C10): a default category with `is_active=False`, `is_deleted=False` that is referenced by a `category` slot of an **active** board resolves (200, same shape; a user's active copy still wins) instead of 404. Every other inactive category keeps the 404. `categories/`, `content/` and `category/<id>/` are unchanged, so hidden categories stay unlisted.
    - `config_version` (B1, approved 2026-12-07) = **SUM** of `Board.version` over **all** boards, active and inactive (0 when none); was max over active boards. `home_board` = key of the first active board by `order`. `updated_at` = max of active board `updated_at`.
    - `ETag` = `"<md5>"` of `target.id`, `lang`, `buddy_mode`, `config_version`, the `key:version:is_active` of **every** board (ordered by `id`, B1), `items_max`, `cats_max`, where `items_max` / `cats_max` are the max `updated_at` of the default and the target's rows of `Item` / `Category` (so a user edit or an admin item edit changes the tag). `If-None-Match` equal → `304` with `ETag` header, empty body (same code shape as `content_views.py:93-99`, `:115-118`). `etag` is also in `data`.
    - Detail: `data` = one board object plus `config_version` (same SUM), `updated_at`, `etag` (list inputs plus `key`), `lang`, `is_buddy_mode`. Unknown or inactive key → 404 Envelope A `RESOURCE_NOT_FOUND` "Board not found".
    - Query count is bounded: prefetch slots with `item__translations`, `category__translations`; load all user copies for the referenced ids in two queries (not per slot).
  - Tests (seed two boards with the S-20 constants or a fixture): communicator gets 30 slots per board in slot order; a user copy of a default word replaces id / word; a deleted default item gives `empty` in the same slot; a deleted copy and an inactive copy of a word both give the **default** word (S5); category slot resolves to the user's copy id, and to the default when that copy is deleted or inactive (S5); a category slot pointing at a hidden (`is_active=False`) default category resolves, and `categories/<id>/items/` returns 200 for it while an unreferenced hidden category still returns 404 (Q-C10); B1 regression: edit `home_2` (v1→v2), then `home_1` (v1→v2) → `config_version` goes 2 → 3 → 4 and the `ETag` changes each time; toggling a board's `is_active` changes the `ETag`; connected caregiver with `communicator_id` gets the communicator's view; unconnected caregiver 403; caregiver without connection and without id 400; anonymous 401; `If-None-Match` round trip returns 304; unknown key 404; detail payload matches the list entry.
  - Mobile compat: additive (two new routes). The only change to an existing route is the Q-C10 exception on `categories/<id>/items/` / `sub-categories/<id>/items/` (a former 404 becomes 200 for a board-referenced hidden category; current builds never request those ids). No shape change.
  - Migration: no. New dependency: no.

- [x] S-22 (server) Board admin API (staff): list, detail, slot assignment with version bump and coalesced push — depends on: S-19, S-24
  - Goal: staff edit any slot of any board from the admin panel. Every change bumps `Board.version`, marks the slot as staff-edited (so `seed_core_boards` keeps it) and schedules one coalesced `board_updated` push to all users.
  - Endpoints: `GET /api/dashboard/admin/boards/?lang=`, `GET /api/dashboard/admin/boards/<key>/?lang=`, `PUT /api/dashboard/admin/boards/<key>/slots/<int:slot>/`. Contract: API_CONTRACT §6.3.1-§6.3.3.
  - Files:
    - `server/apps/dashboard/views.py` (new `AdminBoardListView`, `AdminBoardDetailView`, `AdminBoardSlotView`, `BaseResponseMixin` + `IsAdminUser`, after `AdminQuickSpeakDetailView` `:582-625`);
    - `server/apps/dashboard/serializers.py` (admin slot shape; see API_CONTRACT §6.3.1);
    - `server/apps/dashboard/urls.py` (three paths after the quick-speak routes, `:37-40`);
    - `server/apps/dashboard/admin.py` (`BoardAdmin`: a change to any board field bumps the version and pushes; no delete, B1);
    - `server/apps/dashboard/tests.py`.
  - Acceptance:
    - Admin shape shows the **raw default** references (not user copies): each slot `{slot, type, item: {id, word, color, image_icon, speak, is_active, category_id, category_name} | null, category: {id, kind, name, color, image_icon, is_active} | null, nav_target, label, staff_edited_at}`; board `{key, title, columns, rows, version, order, is_active, updated_at, slots: [...]}` always with `slot_count` entries.
    - `PUT .../slots/<slot>/` body is one of: `{"type": "word", "item_id": 501}`, `{"type": "category", "category_id": 12}`, `{"type": "nav", "nav_target": "home_2", "label": "More"}`, `{"type": "empty"}`. Validation (400 `VALIDATION_ERROR` with `errors`): unknown `type`; `slot` outside `1..slot_count`; `item_id` not a default (`user IS NULL`), non-deleted item; `category_id` not a default non-deleted category; `nav_target` not `back` / `categories` / an active board key; `label` longer than 100. 404 `RESOURCE_NOT_FOUND` "Board not found" for an unknown key.
    - On success, inside `transaction.atomic()` with `select_for_update()` on the board: upsert the `BoardSlot`, set `staff_edited_at=now`, `bump_version()` **only when the slot actually changed**, then call `notify_board_updated(scope="boards", version=<new config_version>)` (coalesced broadcast, S-24), where `config_version` is the **SUM** of `Board.version` over all boards, active and inactive (B1, approved 2026-12-07; the same helper as S-21, so the push `version` equals what the app then reads). Response 200: the full board in admin shape (so the panel redraws from it) with message "Board slot updated successfully".
    - Unchanged PUT (same values) returns 200 without a version bump and without a push.
    - `BoardAdmin` (Django admin, B1): saving a board that changed any of `is_active`, `title`, `order`, `columns`, `rows` calls `bump_version()` on it and `notify_board_updated(scope="boards", version=<new config_version>)`; a save with no change does nothing; creating a new board sends the push only (no bump, it starts at 1); `has_delete_permission` returns False (boards are deactivated, never deleted, so the sum never decreases).
    - Staff only (`IsAdminUser`): anonymous 401, non-staff 403, as every other `/api/dashboard/admin/*` route.
  - Tests (`notify_board_updated` mocked): list and detail shapes; each of the four PUT types updates the row and bumps the version by one; the second identical PUT does not bump and does not push; invalid item (another user's copy) 400; bad nav target 400; slot 31 400; unknown key 404; non-staff 403; `seed_core_boards` run after a PUT keeps the edited slot (integration with S-20 when it is done; otherwise assert `staff_edited_at` is set); the push `version` after a PUT on `home_2` and then on `home_1` is the sum (both boards at v1 → pushes carry 3, then 4); changing `is_active` (or `title` / `order` / `columns` / `rows`) in the Django admin bumps that board's version and calls the helper, a no-change save does neither, a new board only pushes; the Django admin offers no delete for `Board`.
  - Mobile compat: none directly (staff only). Indirect: edits change `config_version` (now the sum of all board versions, B1), and current builds that do not use boards see nothing.
  - Migration: no. New dependency: no.

- [x] S-23 (server) `QuickSpeakSlot` model, migrations (schema + data), default template and `GET /api/communicator/quick-speak-slots/` — depends on: S-19 (migration order only)
  - Goal: fixed Quick Speak slots per communicator with a staff default template, a plan limit (Basic 3, Pro 6) and a read endpoint for the app. Existing `quick_speaks` / `quickspeaks` arrays stay exactly as they are.
  - Endpoints: `GET /api/communicator/quick-speak-slots/?lang=&communicator_id=`. Contract: API_CONTRACT §5.16.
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
    - Slot payload (slots `1..max_slots` only, in order; missing rows → `empty`): `item` → `{"slot", "type": "item", "item": serialize_item_simple(copy-or-default)}`; `quick_speak` → `{"slot", "type": "quick_speak", "quick_speak": serialize_quickspeak_simple(copy-or-default)}`; copy resolution via `parent_item` / `parent_quick_speak` for the communicator: an active, non-deleted copy replaces the default; a deleted or inactive copy is ignored and the **default** is shown (S5, extended to Quick Speak slots, approved 2026-12-07). Only a missing, deleted or inactive default reference (or another user's row) → `empty`. A reference owned by the communicator (not a default) that is deleted or inactive → `empty` (there is no default to fall back to).
    - Response `data`: `communicator_id`, `is_pro` (D-C7 value), `max_slots`, `locked_slots = QUICK_SPEAK_SLOTS_PRO - max_slots`, `can_edit`, `version` (D-C6 as changed by S2, approved 2026-12-07: unix **milliseconds**, `int(max(updated_at).timestamp() * 1000)`, 0 when no rows; was seconds), `etag`, `slots`. `can_edit` is true for staff, for a connected caregiver, and for a communicator who has **no** active caregiver connection (Q-C7 assumption); false for a communicator who has one.
    - `ETag` from `f"{communicator.id}:{lang}:{max_slots}:{version}:{refs_max_updated}"`; `If-None-Match` → `304` as in S-21. Target user via `resolve_content_target_user` (same 400 / 403 / 404).
    - Rows for slots 4-6 are **kept** when Pro lapses; they are just not returned (`max_slots` 3).
  - Tests: migration function against fixture rows (template from defaults; a customised communicator gets rows from the combined order; a non-customised communicator gets none); Basic → 3 entries, Pro → 6 (`UserSubscription(status='active', active_entitlements=['pro'])` on the communicator, then on a caregiver only); lapse → rows 4-6 still in DB, response has 3; template fallback; user copy resolution; deleted default ref → `empty`; a deleted copy and an inactive copy of a default item / quick speak both give the default (S5); `can_edit` for the four caller cases; 304 round trip; anonymous 401; `version` is in milliseconds (equals `int(row.updated_at.timestamp() * 1000)` of the newest row).
  - Mobile compat: additive (one new route, two new settings). `categories/` and `search/` are unchanged. Behaviour note for new builds only: Basic communicators see 3 slots (Q-C3).
  - Migration: yes, `dashboard/0003_quickspeakslot` (table) and `dashboard/0004_seed_quick_speak_slots` (data). New dependency: no.

- [x] S-27 (server) `PUT /api/communicator/quick-speak-slots/<slot>/`: replace one slot (caregiver, paywall, copy-on-write, push) — depends on: S-23, S-24
  - Goal: the edit half of Quick Speak slots. Only an allowed editor can change a slot; the plan limit is enforced with the existing paywall shape; the communicator's other slots are preserved; linked devices get a silent push.
  - Endpoints: `PUT /api/communicator/quick-speak-slots/<int:slot>/?communicator_id=`. Contract: API_CONTRACT §5.17.
  - Files: `server/apps/communicatior/quick_speak_slot_views.py` (`QuickSpeakSlotDetailView.put`); `server/apps/dashboard/utils.py` (`assign_quick_speak_slot(communicator, slot, item=None, quick_speak=None, clear=False, actor=None)` shared with S-28); `server/apps/communicatior/urls.py`; `server/apps/communicatior/tests.py`.
  - Acceptance:
    - Target communicator via `resolve_content_target_user`. Editor rule = `can_edit` from S-23: staff, a connected caregiver (`communicator_id` required, else 400 as today), or a communicator with no active caregiver. Otherwise 403 Envelope A `PERMISSION_DENIED` "Only a connected caregiver can edit Quick Speak slots." (checked **before** validation).
    - Body: exactly one of `{"item_id": <int>}`, `{"quick_speak_id": <int>}`, `{"clear": true}`; anything else 400 `VALIDATION_ERROR`. `slot` outside `1..QUICK_SPEAK_SLOTS_PRO` → 400 `VALIDATION_ERROR` (`errors.slot`).
    - `slot > max_slots` → 403 via `forbidden_response(message=..., data={"requires_subscription": true, "is_pro": false, "feature": "quick_speak_slots"})` (same shape as `server/apps/communicatior/views.py:629-636`).
    - The referenced item / quick speak must be active, not deleted, and either default (`user IS NULL`) or owned by the communicator (`user = communicator`), the same visibility the search endpoint uses (`content_views.py:283-301`, `:326-344`). Otherwise 404 `RESOURCE_NOT_FOUND` "Item is not on this communicator's board" / "Quick Speak is not on this communicator's board".
    - Copy-on-write in `transaction.atomic()`: if the communicator has no slot rows, copy every template row to `communicator=<target>` first; then upsert the requested slot (`item`/`quick_speak`/both null for clear), set `updated_by=request.user`.
    - After commit: `notify_board_updated(scope="quick_speak_slots", communicator_id=<id>, version=<new version>, user_ids=[communicator] + active connected caregiver ids)` (the caregiver id set is the same one `resolve_speaker_and_targets` builds, `views.py:426-436`).
    - Response 200: the full S-23 body with the new `version` (unix milliseconds, S2), message "Quick Speak slot updated successfully". The push `version` is the same millisecond value as a string. The response resolves slots with the S-23 rules, including the S5 fallback (a deleted or inactive user copy shows the default).
  - Tests (`notify_board_updated` mocked): connected caregiver sets `item_id` → 200, row created, push called with the right user ids and scope, and its `version` equals the response `version` (milliseconds); communicator with a caregiver → 403, no row; communicator without a caregiver → 200; unconnected caregiver → 403; Basic slot 4 → 403 with `data.requires_subscription` true; slot 7 → 400; two keys in the body → 400; another communicator's item → 404; first edit copies the template (other slots keep template values); `clear` empties a slot; staff can edit.
  - Mobile compat: additive (new route). Nothing else changes.
  - Migration: no. New dependency: no.

- [x] S-28 (server) Staff Quick Speak defaults API: `GET/PUT /api/dashboard/admin/quick-speak-slots/defaults/` — depends on: S-27
  - Goal: staff set the default template (slots 1-6) that fills Quick Speak for profiles that have never been customised (A-14).
  - Endpoints: `GET /api/dashboard/admin/quick-speak-slots/defaults/?lang=`, `PUT /api/dashboard/admin/quick-speak-slots/defaults/<int:slot>/`. Contract: API_CONTRACT §6.3.4-§6.3.5.
  - Files: `server/apps/dashboard/views.py` (`AdminQuickSpeakDefaultsView`, `AdminQuickSpeakDefaultSlotView`, `IsAdminUser`); `server/apps/dashboard/urls.py`; `server/apps/dashboard/tests.py`. Reuses `assign_quick_speak_slot(communicator=None, …)` from S-27.
  - Acceptance:
    - GET `data`: `{"max_slots": 6, "version": <int, unix milliseconds, S2>, "slots": [6 entries: {slot, type: item|quick_speak|empty, item|quick_speak admin shape}]}` (`lang` for `word`).
    - PUT body as S-27 (`item_id` / `quick_speak_id` / `clear`); the reference must be a **default** row (`user IS NULL`, not deleted, active) → else 400 `VALIDATION_ERROR`. Slot outside 1..6 → 400. Response: the GET body. Unchanged PUT → 200, no push.
    - After a change: `notify_board_updated(scope="quick_speak_slots", version=<template version>)` (coalesced broadcast, no `communicator_id`), because every non-customised communicator is affected.
    - Staff only.
  - Tests: GET shape; PUT item / quick speak / clear; a user-owned item → 400; non-staff 403; the push helper is called once for a change and not for a no-op; a non-customised communicator's `GET quick-speak-slots/` reflects the new template, a customised one does not.
  - Mobile compat: none directly (staff only). Indirect: non-customised communicators see the new defaults on the next fetch.
  - Migration: no. New dependency: no.

### Batch 4: shared pagination with rows-per-page (approved 2026-12-07)
Run order (backend-dev): **S-29** only, low priority. It is optional and independent of the admin-panel tasks (A-21..A-24 work against today's API).

- [ ] S-29 (server) Tolerant `page` / `page_size` parsing on the admin list endpoints that do not validate yet — depends on: —
  - Goal: a bad or out-of-range paging value must never cause an error or a wrong slice. Use the same rule the content lists already apply (`server/apps/dashboard/views.py:78-90`, `:234-246`, `:378-390`).
  - Files: `server/apps/dashboard/views.py` (`AllUsersView.get` `:1185-1186`, `UserSubscriptionsListView.get` `:1399-1400`); `server/apps/notificaiton/views.py` (`admin_notifications_unified` `:724-725`, `per_page`); `server/apps/dashboard/tests.py`; `server/apps/notificaiton/tests.py`.
  - Acceptance:
    - `page` missing, not an integer, or < 1 → 1.
    - `page_size` (`per_page` on the unified notifications endpoint) missing, not an integer, or < 1 → 20.
    - No server maximum (the admin panel caps its own requests at 500, Q-P1).
    - Response shapes and field names are unchanged; the echoed `page` / `page_size` / `current_page` / `per_page` show the values actually used.
    - API_CONTRACT §0.5 rule (planned, S-29).
  - Tests: for each of the three endpoints, `page=abc`, `page=0`, `page_size=abc` (`per_page=abc`), `page_size=-5` return 200 with page 1 / size 20; a valid `page=2&page_size=5` still slices correctly.
  - Mobile compat: none (staff-only endpoints). Valid requests behave exactly as today.
  - Migration: no. New dependency: no.

## admin-panel

### Batch 2: admin panel fixes and notifications (approved 2026-12-06)
Run order (dashboard-dev, after X-04 and X-07): **A-01, A-02, A-03, A-04, A-05, A-11, A-12, A-06, A-07, A-08, A-09, A-10.**
Since A-17, admin-panel has a test runner: Vitest + React Testing Library (`npm test`). Checks: `npm run lint` (once A-01 is done) and `npm run build`, plus the manual steps listed per task. Run the CLAUDE.md pre-run check before any npm/next command. Where a server task is not live yet, code against the `docs/API_CONTRACT.md` example (CLAUDE.md Phase 1.4).

- [x] A-01 (admin-panel) Fix the `lint` script for Next 16 / ESLint 9 flat config — depends on: X-04, X-07
  - Files: `admin-panel/package.json:9` (`"lint": "next lint"`, removed in Next 16); `admin-panel/eslint.config.mjs:1-14` (FlatCompat + `next/core-web-vitals`).
  - Acceptance:
    - `"lint": "eslint ."`.
    - `eslint.config.mjs` moves from FlatCompat (`compat.extends("next/core-web-vitals")`) to the native flat config that `eslint-config-next` 16 exports (`import nextVitals from "eslint-config-next/core-web-vitals"`). The current file crashes with "Converting circular structure to JSON".
    - The config ignores `.next/`, `node_modules/`, `out/`, `build/`.
    - `npx eslint src` runs clean afterwards (no crash and no config error; rule findings in existing code are handled as the baseline below).
    - `@eslint/eslintrc` is removed with `npm uninstall` only if it becomes unused.
    - `npm run lint` and `npx eslint src` run with no config error.
    - Pre-existing lint errors are recorded as a baseline in the report, not fixed. Later tasks must not add errors in files they touch.
  - Tests: lint runs; `npm run build` passes.
  - Lint baseline (2026-12-06, accepted by the user): `npm run lint` exits 1 with 24 errors / 19 warnings, all pre-existing (none added by Batch 2). Errors by rule: react-hooks/set-state-in-effect 9, react/no-unescaped-entities 5, react-hooks/immutability 5, react-hooks/refs 4, react-hooks/static-components 1. Lint cannot gate CI until a later cleanup; a lint-cleanup task will be proposed separately (proposal only, not a task).
  - Mobile compat: none (admin panel only).
  - New dependency: no.

- [x] A-02 (admin-panel) `api.js` cleanup and `NEXT_PUBLIC_API_BASE_URL` (K-D11, K-A10) — depends on: A-01
  - Files:
    - `admin-panel/src/components/lib/api.js:6` (hard-coded base), `:49-50` (`GET_SUBSCRIPTION_DETAILS`, no backend route), `:81` (missing trailing slash), `:122-139` (`EVENTS.*`, `LEGAL.*`, no backend).
    - `admin-panel/src/components/lib/subscriptionApiClient.js:40-55` (`getSubscriptionById`, unused).
    - Default-import users: `admin-panel/src/components/lib/adminStatsApi.js:7,15`, `admin-panel/src/components/lib/userStatsApiClient.js:7,15`.
  - Acceptance:
    - `API_BASE_URL = process.env.NEXT_PUBLIC_API_BASE_URL || "https://api.chatterbeeapp.com"`, with any trailing `/` stripped.
    - `EVENTS`, `LEGAL`, `GET_SUBSCRIPTION_DETAILS` and `getSubscriptionById` are removed.
    - `SUB_CATEGORIES.GET_ALL` ends with `/`.
    - Every remaining key maps to a backend route in API_CONTRACT §11.
  - Tests: lint and build pass; grep finds no `shopadmin` or `/api/core/settings`. Manual: with `.env.local` pointing at a local server, calls go there.
  - Mobile compat: none (admin panel only). The production default stays `https://api.chatterbeeapp.com`.

- [x] A-03 (admin-panel) Remove the fake register page, dead files and the duplicate Next config (K-D12, K-D13, Q7) — depends on: A-01
  - Files:
    - `admin-panel/src/app/(site)/register/page.js`;
    - `admin-panel/src/components/Home/Register/RegisterPage.jsx` (logs the password at `:111`);
    - the link in `admin-panel/src/components/Home/Login/LoginPage.jsx:267`;
    - `admin-panel/src/components/EarningsTables/*`;
    - `admin-panel/src/components/Button-Categoary/Button/SubCetegoryManagementApp.jsx`;
    - `admin-panel/src/app/admin/button-categoary/sub-cetegoary/_components/shared/Subcategoriesapiclient.jsx`;
    - `admin-panel/next.config.js`;
    - unused wrong-payload helpers `admin-panel/src/components/lib/apiClient.js:159-163` (`verifyEmail`) and `changePassword` in `admin-panel/src/components/lib/userProfileApiClient.js` (around `:103-121`).
  - Acceptance:
    - `/register` returns 404 and nothing links to it.
    - The dead files are deleted (grep confirms no imports).
    - Only `next.config.mjs` remains, with `reactStrictMode: true` carried over (`next.config.js` currently wins Next's lookup). `images.domains` is not needed (`via.placeholder.com` is only used in a plain `<img>` at `QuickSpeak.jsx:554`).
    - `src/app/middleware.js` is left for A-05.
  - Tests: lint and build pass; manual check that the `/` login renders.
  - Mobile compat: none. The mobile app registers through `POST /api/auth/communicator/register/` and `/api/auth/caregiver/register/`, which are unchanged.
  - Proposal only (not part of this task, needs user approval): remove the dependency `@mantine/rte`. Nothing in `src/` imports it, and it is the source of the 4 remaining moderate advisories (`quill`; see X-07). Until approved, leave `package.json` unchanged.
  - Decision 2026-12-06: the user approved removing the unused `@mantine/rte` dependency; dashboard-dev is removing it.

- [x] A-04 (admin-panel) Auth: store the refresh token, send it on logout, staff-only login (K-A1, K-A4) — depends on: A-01
  - Files:
    - `admin-panel/src/components/lib/apiClient.js:23-34` (cookie helpers), `:44-90` (`apiCall` redirects on any 401, including a failed login), `:95-107` (stores the access token only), `:177-187` (logout sends no body).
    - `admin-panel/src/components/Home/Login/LoginPage.jsx:91-109` (re-sets the cookie at `:97-103`; `is_admin` at `:106` does not exist).
    - `admin-panel/src/components/Sidebar.jsx:171`.
  - Acceptance:
    - Login sends `source: "admin"` in the JSON body (decision 2026-12-06: body field instead of header, no CORS change needed; the backend accepts both, API_CONTRACT §3.4).
    - If `data.user.is_staff !== true`: store nothing, blacklist the returned refresh token (best-effort logout call), show "Admin access only".
    - Staff: store `token` (access) and `refresh_token` cookies with `path=/`, `SameSite=Strict` and `Secure` on https. Expiry: 30 days with "remember me", otherwise a session cookie.
    - Logout posts `{"refresh": <refresh_token>}`, clears both cookies and redirects to `/`.
    - The login request's own 401 shows "Invalid email or password" and does not redirect.
  - Tests: lint and build pass. Manual:
    - staff login works;
    - non-staff login is refused and sets no cookie;
    - logout returns 200 and the refresh token is blacklisted (`token/refresh/` with it returns 401).
  - Mobile compat: none (client-side only; `login/` and `logout/` are unchanged).

- [x] A-05 (admin-panel) Route guard for `/admin/*` and 401 → login in every API client (K-S14) — depends on: A-04
  - Files:
    - new `admin-panel/src/proxy.js` (Next 16 renamed `middleware` to `proxy`; verify against the installed Next docs);
    - delete `admin-panel/src/app/middleware.js` (all comments);
    - a shared `handleUnauthorized()` exported from `admin-panel/src/components/lib/apiClient.js`;
    - fetch-based clients that bypass `apiCall`: `categoryApiClient.js`, `categoryItemsApiClient.js`, `subCategoriesApiClient.js`, `quickSpeakApiClient.js`, `settingsApiClient.js:35-38` (clears the cookie but does not redirect), `userProfileApiClient.js` (all under `admin-panel/src/components/lib/`).
  - Acceptance:
    - `/admin/*` without a `token` cookie redirects to `/`; `/` with a token redirects to `/admin`.
    - A 401 from any admin API call clears both cookies and redirects to `/`.
    - A 403 shows an error toast and does not log out.
  - Tests: lint and build pass. Manual: a fresh browser opening `/admin` is redirected; deleting the cookie mid-session redirects on the next call.
  - Mobile compat: none (admin panel only).

- [x] A-11 (admin-panel) Notifications page: real history, stats, filters, pagination and cancel (Q6, K-A8) — depends on: A-05
  - Goal: replace the mock data with the real admin notification endpoints without touching anything users receive.
  - Files:
    - `admin-panel/src/components/Notification/NotificationPage.jsx` (mock data at `:14`; client-only delete/read at `:84-94`);
    - `admin-panel/src/app/admin/notifications/page.js`;
    - `admin-panel/src/app/admin/layout.js:23-60` (bell entry point; keep it);
    - delete `admin-panel/src/components/lib/notificationData.js`;
    - new `admin-panel/src/components/lib/notificationApiClient.js`;
    - `admin-panel/src/components/lib/api.js` (new `NOTIFICATIONS` keys).
  - Acceptance:
    - History from `GET /api/notification/admin-notifications/unified/` with search, status, type and date filters, and pagination (`page`, `per_page`).
    - Header stats from `GET /api/notification/admin-notifications/stats/`.
    - Each row shows type (immediate/scheduled), title, message, channels, status, target/sent/failed counts, scheduled/sent time and creator.
    - A Cancel action, only for pending scheduled rows: `DELETE /api/notification/admin/scheduled/<id>/cancel/`.
    - **No delete action** (`delete/` and `bulk-delete/` remove rows from users' inboxes).
    - These endpoints return raw bodies with `{"error": "…"}` on failure; the client reads `error`.
  - Tests: lint and build pass. Manual: list, each filter, pagination, cancel a pending scheduled notification.
  - Mobile compat: none. Read-only, apart from cancelling admin-scheduled notifications that have not been sent.

- [x] A-12 (admin-panel) Notifications page: compose, send now and schedule (Q6) — depends on: A-11 (codes against the S-15 contract)
  - Files: `admin-panel/src/components/Notification/*` (new compose component); `admin-panel/src/components/lib/notificationApiClient.js`.
  - Acceptance:
    - Form fields:
      - title (max 255) and message;
      - channels **push and in_app only** (email is hidden, K-B5);
      - recipients: specific users (default; searchable via `GET /api/notification/users/?search=`), caregivers, communicators, or all.
    - Send now: `POST /api/notification/admin/send-immediate/`. Schedule: `POST /api/notification/admin/schedule/` with a future UTC ISO time.
    - No custom `data` field.
    - Any non-specific target needs a confirmation dialog that shows the estimated recipient count (from `GET /api/dashboard/admin/users/stats/`) and warns that communicator devices may speak notifications aloud.
    - After sending, show the queued state (`queued`, `notification_id`) and refresh the history.
  - Tests: lint and build pass. Manual:
    - a specific send to a staff test account, received on iOS and Android;
    - a scheduled send appears as pending and then as sent.
    - Do not broadcast to real users until SPEC Q14 is answered.
  - Mobile compat: the endpoints are unchanged for the app. Users receive pushes with data `{"type": "notification"}`; how the app handles these (whether communicator devices speak them aloud) is SPEC Q14.

- [x] A-06 (admin-panel) User list: server-side pagination and search (K-A2) — depends on: A-01
  - Files: `admin-panel/src/components/UserManagement/UserManagements.jsx:101-180` (fetches page 1 at `:123`; client-side search at `:162-171` and pagination at `:174-180`), `:242-257`; `admin-panel/src/components/lib/userManagementApiClient.js:14-35`.
  - Acceptance:
    - Server-side `page` / `page_size=10`; `totalPages = ceil(total_count / page_size)`.
    - Search is sent as `search` (debounced) and resets to page 1.
    - Delete refetches the current page.
    - An empty result shows an empty state, not an error.
    - Contract: API_CONTRACT §6.2 `GET admin/users/`.
  - Tests: lint and build pass. Manual with more than 20 users: every page is reachable, and search finds users that are not on page 1.
  - Mobile compat: none (admin panel only).

- [x] A-07 (admin-panel) Subscription list: server-side pagination and cancelled-but-paid display (K-A2, Q5) — depends on: A-02
  - Files: `admin-panel/src/components/Subscriptions/SubscriptionManagementPage.jsx:240-273` (fetch), `:194-237` (stat cards computed from loaded rows), `:150-175` (status badge and end date); `admin-panel/src/components/lib/subscriptionApiClient.js:27-38`.
  - Acceptance:
    - Server-side pagination as in A-06.
    - Stat cards stop using page rows:
      - Total = `total_count`;
      - Active, Revenue and Canceled come from `GET /api/dashboard/admin/users/stats/` (`active_subscriptions`, `total_earnings`, `canceled_subscriptions`);
      - the "Paid" card becomes "Canceled".
    - When status is `active`/`trialing` and `canceledAt` is set, the row shows "Canceled, Pro until <currentPeriodEnd>" (S-16).
  - Tests: lint and build pass. Manual: paging, and a cancelled-but-paid subscription shows the label.
  - Mobile compat: none (admin panel only).

- [x] A-08 (admin-panel) Quick-speak: read fields from `translations` and send `lang` (K-A5) — depends on: A-05
  - Files: `admin-panel/src/components/lib/quickSpeakApiClient.js:97-215` (create/update send no `lang`/`buddy_mode`), `:268-290` (search and format read top-level `word`/`speak`); `admin-panel/src/components/QuickSpeak/QuickSpeak.jsx:145`, `:155`, `:198-203`, `:565`, `:715-754`.
  - Acceptance:
    - A normaliser maps each row to `word`/`speak` from `translations[lang]`, falling back to `en`, then to the first available language.
    - The form has a language selector (`en`/`es`, as on the items form; SPEC Q8) and a `buddy_mode` toggle.
    - Create and update send `lang` and `buddy_mode`.
    - The list, edit prefill and audio preview all work.
    - Contract: API_CONTRACT §6.0 and §6.1 quickspeak rows.
  - Tests: lint and build pass. Manual: the list shows words; editing an `es` word leaves `en` unchanged.
  - Mobile compat: positive. Admin edits stop writing to the wrong language, so the app's quick-speak content is correct. No API change.

- [x] A-09 (admin-panel) Legal pages: stop overwriting the title with `""` (K-A7) — depends on: A-05
  - Files: `admin-panel/src/components/lib/settingsApiClient.js:93-105` (sends `title: ""` twice); `admin-panel/src/components/Setting/SettingsPage.jsx`. The backend defaults a missing title to `""` (`server/apps/setting/views.py:82`), so leaving the field out is not enough.
  - Acceptance:
    - Save sends `{"lang": "en", "title": <title loaded by fetchSettingByTab, or the tab default "Privacy Policy" / "Terms and Conditions" / "About Us" when empty>, "content": <html>}`.
    - The unused `translations` key is dropped.
  - Tests: lint and build pass. Manual: save, then `GET /api/settings/privacy-policy/?lang=en` still has its title.
  - Mobile compat: positive. Legal pages the app reads keep their titles. No API change.

- [x] A-10 (admin-panel) Restore-deleted-user UI (K-A3) — depends on: S-08, A-06
  - Files:
    - `admin-panel/src/components/UserManagement/UserManagements.jsx` (status filter; row update in `handleDelete` at `:242-257`);
    - `admin-panel/src/components/lib/userManagementApiClient.js:42-51` (`getUserById`), `:144-171` (status mapping);
    - `admin-panel/src/app/admin/user-management/[id]/page.js:125` (fetch), `:238` (redirects after delete), `:270-290` and `:779-805` (the restore button already exists).
  - Acceptance:
    - The list has a status filter: All / Active / Blocked / Deleted. "Deleted" sends `include_deleted=true&is_deleted=true`.
    - Deleted rows show a "Deleted" badge.
    - The detail page always fetches with `include_deleted=true`.
    - After restore, the page state updates and the user appears in the default list.
  - Tests: lint and build pass. Manual round trip: delete, find under "Deleted", restore.
  - Mobile compat: none (admin panel only). A restored user can log in again.

### Batch 3: core boards and Quick Speak slots (approved 2026-12-07)
Run order (dashboard-dev, one task at a time): **A-13, A-15, A-14.** All three code against `docs/API_CONTRACT.md` §6.3 (CLAUDE.md Phase 1.4); none waits for the backend. Source: `docs/proposals/batch3-plan.md`. Line numbers were read on 2026-12-07.
Test runner: A-17 adds Vitest + React Testing Library (devDependencies approved by the user on 2026-12-07). Until A-17 lands, checks are `npm run lint` (A-01 baseline: add no errors in touched files) and `npm run build`, plus the manual steps listed per task; after A-17, tasks also add happy-path tests run with `npm test`. Run the CLAUDE.md pre-run check before any npm/next command. No other new dependencies (the A-17 devDependencies are the only approved addition).

```
A-13 ──── A-15            A-14 (contract: S-28)
```

- [~] A-13 (admin-panel) Core boards page `/admin/core-boards`: grid preview, version, word and empty slot editing — depends on: — (codes against the S-22 contract, API_CONTRACT §6.3.1-§6.3.3)
  - Goal: staff see `home_1` and `home_2` as a 6 × 5 grid with tile types that look different, and can assign a library word to a slot or clear it.
  - Files:
    - new `admin-panel/src/app/admin/core-boards/page.js`;
    - new `admin-panel/src/components/CoreBoards/CoreBoardsPage.jsx`, `BoardGrid.jsx`, `SlotTile.jsx`, `SlotEditor.jsx`, `WordPicker.jsx`;
    - new `admin-panel/src/components/lib/coreBoardsApiClient.js` (use `apiCall` from `admin-panel/src/components/lib/apiClient.js:151` so 401 goes through `handleUnauthorized`, `:58`);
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

- [~] A-15 (admin-panel) Core boards page: category and nav slot editing — depends on: A-13
  - Goal: complete the slot editor so staff can assign a category shortcut or a navigation tile.
  - Files: `admin-panel/src/components/CoreBoards/SlotEditor.jsx`, new `CategoryPicker.jsx`, `NavPicker.jsx`; `admin-panel/src/components/lib/coreBoardsApiClient.js`.
  - Acceptance:
    - `category`: picker lists root categories from `GET /api/dashboard/admin/categories/?page_size=100&lang=en` (`data.categories`, `translations.en.name`) and, under an expandable row, sub-categories from `GET /api/dashboard/admin/subcategories/?category_id=<id>&page_size=5000` (`data.sub_categories`). Sends `{"type": "category", "category_id"}`.
    - `nav`: target select with `back`, `categories`, and every board key from the boards list (except the current board); label text (default "Back" / "Categories" / "More", max 100). Sends `{"type": "nav", "nav_target", "label"}`.
    - A confirmation when replacing a non-empty slot; validation errors (`errors.*`) are shown next to the field.
  - Tests: lint and build pass. Manual: assign Food to slot 26, a nav to `home_2` on slot 30, reload and check; a label over 100 characters shows the length error (the client rule mirrors the server).
  - Mobile compat: none.

- [~] A-14 (admin-panel) Quick Speak page: default slots panel (1-6) — depends on: A-08 (done) (codes against the S-28 contract, API_CONTRACT §6.3.4-§6.3.5)
  - Goal: staff choose which default quick speaks or library words fill slots 1-6 for profiles that were never customised.
  - Files: `admin-panel/src/components/QuickSpeak/QuickSpeak.jsx` (default export `:739`; render the panel above the list, `fetchQuickSpeaks` `:750`), new `admin-panel/src/components/QuickSpeak/DefaultSlotsPanel.jsx`; `admin-panel/src/components/lib/quickSpeakApiClient.js` (new `getDefaultSlots`, `updateDefaultSlot`; reuse `normalizeQuickSpeak` `:33`); `admin-panel/src/components/lib/api.js:115-122` (new `QUICK_SPEAKS.DEFAULT_SLOTS`, `QUICK_SPEAKS.UPDATE_DEFAULT_SLOT(slot)`).
  - Acceptance:
    - Panel "Default Quick Speak slots" with six tiles from `GET /api/dashboard/admin/quick-speak-slots/defaults/?lang=en`; slots 4-6 carry a "Pro" badge; empty slots say "Empty".
    - Clicking a tile opens a picker with two tabs: "Quick Speak phrases" (the already loaded default quick speaks, searchable client-side with `searchQuickSpeaks` `:282`) and "Library words" (the same word search as A-13's `WordPicker`, reused if exported, otherwise the same request). "Clear" sends `{"clear": true}`.
    - Save sends `PUT /api/dashboard/admin/quick-speak-slots/defaults/<slot>/`; the panel redraws from the response. Deleting a quick speak that sits in a default slot refreshes the panel (the slot shows "Empty" because the server resolves a deleted reference to empty).
    - Note on the panel: "Applies to profiles whose caregiver has not customised their slots."
  - Tests: lint and build pass. Manual: set slots 1-3, reload; clear slot 2; a user-owned item is refused with the server message.
  - Mobile compat: none.

- [~] A-16 (admin-panel) Fix the existing admin-panel lint errors — depends on: —
  - Goal: `npx eslint src` currently reports 24 errors and 19 warnings, none from Batch 3 code. Bring errors to zero without changing behaviour.
  - Files: the files `npx eslint src` reports, for example `admin-panel/src/components/QuickSpeak/QuickSpeak.jsx` (react-hooks/immutability at the `audioRefs` mutation; `fetchQuickSpeaks` used before its declaration).
  - Acceptance:
    - `npx eslint src` reports 0 errors. Warnings may stay, but no new ones.
    - No behaviour change and no endpoint change.
    - Fix the code; do not disable rules globally. A targeted inline disable is allowed only when a fix is impossible, with a one-line reason.
    - Pre-run check from CLAUDE.md before any `npm` command. No new dependency.
  - Tests: `npx eslint src` (0 errors) and `npm run build` pass. Manual: Quick Speak page still lists, plays audio, creates and deletes.
  - Mobile compat: none (admin panel only).

- [x] A-17 (admin-panel) Add a test runner (Vitest + React Testing Library) — depends on: — (can run in parallel with A-16, but both touch admin-panel: run A-16 first)
  - Goal: give admin-panel a test runner so tasks can ship with happy-path tests.
  - Files: `admin-panel/package.json` (new devDependencies, approved by the user on 2026-12-07: `vitest`, `@vitejs/plugin-react`, `jsdom`, `@testing-library/react`, `@testing-library/jest-dom`, and `@testing-library/user-event` if needed; new script `"test": "vitest run"`); new `admin-panel/vitest.config.mjs`; a new setup file (for example `admin-panel/vitest.setup.js`); new test files next to the code under test.
  - Acceptance:
    - `npm test` passes, with at least happy-path tests for:
      - `coreBoardsApiClient` helpers `normalizeBoard`, `buildSlotBody`, `flattenFieldErrors`;
      - `quickSpeakApiClient` default-slot normalisation;
      - one component render (for example `BoardGrid` draws `columns × rows` tiles in slot order).
    - `npm run lint` adds no errors; `npm run build` still passes.
    - The CLAUDE.md admin-panel pre-run check now also covers `vitest.config.mjs` (and the setup file): no very long lines, whitespace runs, `createRequire`, `child_process`, `eval` or `new Function`.
  - Tests: `npm test`, `npm run lint`, `npm run build` pass.
  - Mobile compat: none (admin panel only).

- [~] A-18 (admin-panel) Refresh the list after Add on page 1 — depends on: —
  - Goal: the category, item and sub-category list pages do not reload after a successful Add while on page 1, because `if (currentPage !== 1) goToPage(1)` skips the fetch. After Add the list must always show page 1, freshly loaded.
  - Files: `admin-panel/src/app/admin/button-categoary/category/_components/index.jsx`, `admin-panel/src/app/admin/button-categoary/items/_components/index.jsx`, `admin-panel/src/app/admin/button-categoary/sub-cetegoary/_components/index.jsx` (`handleAddCategory` / `handleAddDone`).
  - Acceptance:
    - After a successful Add, the list always shows page 1 freshly loaded, whatever page was open before.
    - Exactly one fetch per Add (no double fetch when switching from another page to page 1).
    - No endpoint change. Pre-run check from CLAUDE.md before any `npm` command. No new dependency.
  - Tests: `npm test` with at least one happy-path test where practical, plus `npm run lint` and `npm run build` pass. Manual: Add on page 1 shows the new row; Add on page 3 jumps to page 1 with the new row.
  - Mobile compat: none (admin panel only).

- [x] A-19 (admin-panel) Remove debug console.log from RegistrationTable — depends on: —
  - Goal: `admin-panel/src/components/RegistrationTable.jsx` logs API responses with `console.log` inside `loadUserStats`. Remove those debug logs.
  - Files: `admin-panel/src/components/RegistrationTable.jsx`.
  - Acceptance:
    - No debug `console.log` left in `loadUserStats`; `console.error` in error paths stays.
    - No behaviour change and no endpoint change. Pre-run check from CLAUDE.md before any `npm` command. No new dependency.
  - Tests: `npm run lint`, `npm test`, `npm run build` pass.
  - Mobile compat: none (admin panel only).

- [x] A-20 (admin-panel) Declare @testing-library/dom as a devDependency — depends on: —
  - Goal: React Testing Library 16 expects `@testing-library/dom` to be declared by the project; today npm installs it only as a peer. Declare it explicitly (new devDependency approved by the user on 2026-12-07).
  - Files: `admin-panel/package.json`, `admin-panel/package-lock.json`.
  - Acceptance:
    - `@testing-library/dom` is listed in `devDependencies` at the version already resolved in `package-lock.json`.
    - No other dependency changes.
    - Pre-run check from CLAUDE.md before any `npm` command.
  - Tests: `npm test`, `npm run lint`, `npm run build` pass.
  - Mobile compat: none (admin panel only).

### Batch 4: shared pagination with rows-per-page (approved 2026-12-07)
Run order (dashboard-dev, one task at a time): **A-21, A-22, A-24, A-23.** A-21 builds the shared control and migrates User Management; A-22, A-24 and A-23 move the remaining lists onto it. No endpoint change: every list uses today's `page` / `page_size` (`per_page` for notifications) params, so nothing waits for S-29. Decisions (approved 2026-12-07): Q-P1 max 500 rows per page in one shared constant; Q-P2 the choice is remembered per page in `localStorage`; Q-P3 today's per-page defaults stay (Items 200, shown as a custom value); backend search (Q-P5) is not part of this batch. Checks: `npm test`, `npm run lint` (add no errors in touched files), `npm run build`; pre-run check from CLAUDE.md before any npm/next command. No new dependency.

```
A-21 (incl. User Management) ──┬── A-22
                               ├── A-24
                               └── A-23 (also after A-18 code)
```

- [~] A-21 (admin-panel) Shared Pagination with rows-per-page control; migrate user-management — depends on: —
  - Goal: one pagination component for every admin list, with a "Showing X–Y of Z" summary and a rows-per-page control, proven on the User Management list.
  - Files: `admin-panel/src/components/shared/Pagination.jsx` (today: page buttons only, hidden when `totalPages <= 1`); `admin-panel/src/components/shared/constants.js` (new `PAGE_SIZE_PRESETS = [10, 20, 30, 50, 100]`, `MAX_PAGE_SIZE = 500`); new hook `admin-panel/src/components/shared/usePageSize.js`; `admin-panel/src/components/UserManagement/UserManagements.jsx` (`PAGE_SIZE = 10` `:16`, `:72`, `:104`, `<Pagination>` `:311`); new tests next to them.
  - Acceptance:
    - New optional props `totalCount`, `pageSize`, `onPageSizeChange`. Existing callers that pass only `currentPage` / `totalPages` / `onPageChange` keep working unchanged, and the size control is hidden when `onPageSizeChange` is not passed.
    - Summary "Showing X–Y of Z" (`X = (page-1)*size+1`, `Y = min(page*size, Z)`).
    - Rows-per-page control: presets 10/20/30/50/100 plus a custom number. A current size that is not a preset (for example 200) is shown as the custom value.
    - The custom number input commits on Enter or blur, not per keystroke; it accepts an integer >= 1.
    - Values above 500 (`MAX_PAGE_SIZE`) are clamped to 500, with a visible "Capped at 500" note.
    - Empty or invalid input reverts to the previous value.
    - A size change calls `onPageSizeChange` once; the caller resets to page 1 and fetches once.
    - "Showing X–Y of Z" and the size control stay visible when everything fits on one page (`totalCount > 0`); page buttons hide as today.
    - `usePageSize(storageKey, defaultSize)` returns `[pageSize, setPageSize]`: the choice is remembered per page in `localStorage` (for example key `chatterbee.pageSize.<storageKey>`), an invalid stored value falls back to the default, and reading `localStorage` is hydration-safe (server render and first client render use the default; the stored value is applied after mount).
    - User Management: `UserManagements.jsx` uses `usePageSize` (default 10) and sends `page_size` from that state; `totalPages` uses it; a size change resets to page 1. Search, status filter and delete refetch keep working.
  - Tests: `Pagination` unit tests (preset change, custom commit on Enter/blur, clamp message, invalid input reverts, control hidden without `onPageSizeChange`, summary text); `usePageSize` tests (default, persist, bad stored value); a `UserManagements` test (`page_size` in the request, reset to page 1 on size change); `npm run lint` and `npm run build` pass. Manual: pick 50 on Users, reload, still 50.
  - Mobile compat: none (admin panel only).

- [~] A-22 (admin-panel) Rows-per-page on Subscriptions and Notifications — depends on: A-21
  - Files: `admin-panel/src/components/Subscriptions/SubscriptionManagementPage.jsx` (`PAGE_SIZE = 10` `:13`, `:256`, `:302`, `<Pagination>` `:344`); `admin-panel/src/components/Notification/NotificationPage.jsx` (`PER_PAGE = 20` `:20`, `:63`, `<Pagination>` `:311`).
  - Acceptance:
    - Each page uses `usePageSize` with its own key and today's default (Subscriptions 10, Notifications 20) and passes `totalCount`, `pageSize`, `onPageSizeChange` to `Pagination`.
    - The chosen size is sent as `page_size` (Subscriptions) or `per_page` (Notifications, unified endpoint). Subscriptions computes `totalPages` from the chosen size; Notifications keeps taking `totalPages` from `pagination.total_pages`.
    - Changing the size resets to page 1 and fetches once. Search, filters and cancel refetch keep working.
  - Tests: one happy-path test per page where practical (size change sends the new param and resets to page 1); lint and build pass. Manual: pick 50 on Subscriptions, reload, still 50; Notifications keeps its own choice.
  - Mobile compat: none (admin panel only).

- [~] A-23 (admin-panel) Categories, Sub-categories and Items lists on the shared Pagination with rows-per-page — depends on: A-21, A-18 code merged (c837950)
  - Files: `admin-panel/src/app/admin/button-categoary/category/_components/index.jsx` (`pageSize = 20` `:52`, `:68`, `:107`) and `Categorylist.jsx` (inline pagination `:312`); `admin-panel/src/app/admin/button-categoary/sub-cetegoary/_components/index.jsx` (`pageSize = 20` `:30`, `:46`, `:80`) and `SubCategoryList.jsx` (inline pagination `:178`); `admin-panel/src/app/admin/button-categoary/items/_components/index.jsx` (`pageSize = 200` `:35`, `:54`, `:111`) and `Itemslist.jsx` (inline pagination `:256`); existing `category/_components/index.test.jsx`.
  - Acceptance:
    - The three inline pagination blocks are replaced by the shared `Pagination`.
    - `usePageSize` per page with today's defaults: Categories 20, Sub-categories 20, Items 200 (shown as the custom value).
    - Changing the size resets to page 1 with one fetch. The A-18 behaviour stays: after Add the list shows page 1, freshly loaded, with exactly one fetch.
    - The picker requests in `Additem.jsx` / `Edititem.jsx` (`CATEGORY_PAGE_SIZE = 5000`) are not list pagination and stay unchanged.
  - Tests: the A-18 tests still pass; one happy-path size-change test; lint and build pass. Manual: Items shows 200 as custom, switch to 50, reload, still 50.
  - Mobile compat: none (admin panel only).

- [~] A-24 (admin-panel) Quick Speak list on the shared Pagination with rows-per-page (client-side paging) — depends on: A-21
  - Files: `admin-panel/src/components/QuickSpeak/QuickSpeak.jsx` (`itemsPerPage = 10` `:479`, `:510-513`, inline pagination `:689`).
  - Acceptance:
    - The inline pagination is replaced by the shared `Pagination`; paging stays client-side over the already loaded list (no endpoint change).
    - `usePageSize` with default 10; `totalCount` = filtered row count; a size change or a new search resets to page 1.
    - The A-14 default slots panel is unaffected.
  - Tests: one happy-path test (size change shows the right number of rows); lint and build pass. Manual: pick 20, reload, still 20; search still filters.
  - Mobile compat: none (admin panel only).

## shared (orchestrator)

### Batch 1: security housekeeping (approved 2026-12-06)

- [x] X-01 (shared) Stop tracking `admin-panel/.env.local` in git (K-S15) — depends on: —
  - Goal: the local env file (it contains a `VERCEL_OIDC_TOKEN` key, `admin-panel/.env.local:2`) is no longer in the repository.
  - Acceptance:
    - `git ls-files admin-panel/.env.local` returns nothing. If the file is tracked, remove it with `git rm --cached admin-panel/.env.local`; it stays on disk.
    - The root `.gitignore` has a rule that keeps `admin-panel/.env*` untracked while allowing `admin-panel/.env.example`.
    - Commit only when the user asks.
  - Note: if the file was ever pushed, the token stays in git history. Whether to rotate it is a user decision. This is a git-only task and runs no npm, node or next commands (security hold).

- [x] X-02 (shared) Add `server/.env.example` and `admin-panel/.env.example` — depends on: —
  - Done by the orchestrator before Batch 1 (both files exist).

- [x] X-03 (shared) Add the Batch 1 env vars to `server/.env.example` — depends on: S-02, S-03, S-04
  - Vars: `SOCIAL_AUTH_REQUIRE_TOKEN`, `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `FACEBOOK_APP_ID`, `FACEBOOK_APP_SECRET`, `REVENUECAT_WEBHOOK_AUTH`, `REVENUECAT_API_KEY`.
  - Acceptance: each var is listed with a one-line comment and a safe default (empty, or `False` for the flag), and the names match the settings added in S-02, S-03 and S-04.
  - Note: `server/.env.example:43-59` already contains these lines (2026-12-06). After S-02..S-04 land, check the names and defaults against `server/config/settings/base.py`, then tick this task.

### Batch 2: admin-panel reinstall and env examples (approved 2026-12-06)
Run order: X-04 and X-07 first (they unblock A-01). X-05 after A-02. X-06 after S-10, S-13 and S-15.

- [x] X-04 (shared) Clean, verified reinstall of `admin-panel/` dependencies — depends on: —
  - Status (orchestrator, 2026-12-06): done, awaiting review.
    - Clean install done.
    - Lockfile verified: every package comes from registry.npmjs.org.
    - Three install scripts, all from known native packages.
  - Goal: no leftover code from the removed payload stays in `node_modules/` or `.next/`, and the installed packages match the lockfile and registry signatures.
  - Acceptance:
    - Run the CLAUDE.md pre-run check on `admin-panel/package.json` scripts and every `admin-panel/*.config.*` file (long lines, long whitespace runs, `createRequire`, `child_process`, `eval`, `new Function`). If anything turns up, stop and report.
    - Lockfile audit: every `resolved` URL in `admin-panel/package-lock.json` is on `https://registry.npmjs.org/`, and every entry has an `integrity` hash. Review the uncommitted `package.json` / `package-lock.json` changes (git status 2026-12-06) before installing.
    - Delete `admin-panel/node_modules/` and `admin-panel/.next/`, then run `npm ci` (not `npm install`).
    - `npm audit signatures` passes. Record the `npm audit` summary in the report (no automatic `npm audit fix`).
    - `npm run build` passes.
  - Note: no new dependency. Commit only when the user asks.

- [x] X-05 (shared) Document `NEXT_PUBLIC_API_BASE_URL` in `admin-panel/.env.example` — depends on: A-02
  - Acceptance: `admin-panel/.env.example` lists `NEXT_PUBLIC_API_BASE_URL=https://api.chatterbeeapp.com` with a one-line comment (no trailing slash; local dev example `http://localhost:8000`). The name matches the A-02 code.

- [x] X-06 (shared) Add the Batch 2 env vars to `server/.env.example` — depends on: S-10, S-13, S-15
  - Vars and safe defaults: `REVENUECAT_ENFORCE_OWNERSHIP=False`, `OTP_MAX_FAILED_ATTEMPTS=5`, `OTP_LOCKOUT_SECONDS=900`, `ADMIN_NOTIFICATION_QUEUE=` (empty = default Celery queue).
  - Acceptance: each var has a one-line comment, and the names and defaults match `server/config/settings/base.py` after S-10, S-13 and S-15.
  - Deploy-checklist notes (deploy is deferred until all work is done):
    - set `REVENUECAT_API_KEY` in production so link-user runs in observe mode (S-10);
    - check in the RevenueCat dashboard that webhooks are being delivered (S-16 depends on CANCELLATION / EXPIRATION events);
    - optionally run a separate Celery worker for `ADMIN_NOTIFICATION_QUEUE` (S-15);
    - run the migrations `accounts/0005` and `notificaiton/0003`.

- [x] X-07 (shared) Admin-panel dependency security update — depends on: X-04
  - Status (orchestrator, 2026-12-06): done by the orchestrator, awaiting review. Added on 2026-12-06 with user approval, as relayed by the orchestrator.
  - Goal: remove the high and critical npm advisories from `admin-panel/`.
  - Files: `admin-panel/package.json`, `admin-panel/package-lock.json` (regenerated with npm 11).
  - Changes in `package.json`:
    - `next` ^16.1.5 → ^16.4.6 (critical and high advisories: DoS, CSRF, request smuggling);
    - `eslint-config-next` → ^16.4.6;
    - `jodit` ^4.6.2 → ^4.21.1 (XSS and prototype pollution in the legal-page editor);
    - `@tailwindcss/postcss` and `tailwindcss` → ^4.3.5 (drops the vulnerable `tar` dependency);
    - new devDependency `typescript` ~5.9.3. It is a required peer of the `@typescript-eslint` packages used by `eslint-config-next`; ESLint cannot load without it.
  - Acceptance:
    - plain `npm ci` passes with no flags;
    - `npm audit signatures` reports 502 verified;
    - no high or critical advisories remain;
    - `npm run build` passes.
  - Remaining: 4 moderate advisories, all from `quill` via `@mantine/rte`, which nothing in `src/` imports. Removing it is proposed under A-03 and needs user approval.
  - Mobile compat: none (admin panel only).

### Batch 3 (approved 2026-12-07)
Run order: X-08 first (docs, planner; the dev agents start from the written contract). X-09 after S-23, S-24 and S-27.

- [~] X-08 (shared / planner) Write Batch 3 into `SPEC.md`, `API_CONTRACT.md`, `DB_SCHEMA.md` and `TASKS.md` — depends on: user approval of `docs/proposals/batch3-plan.md` (given 2026-12-07)
  - Acceptance: SPEC §0 gains Q-C2..Q-C11 with the assumed defaults and §0.2 the decisions D-C1..D-C10; SPEC §3.7 / §4.3 / §4.4 / §5 / §6 / §9 get "Batch 3 (planned)" paragraphs; API_CONTRACT gains §5.14-§5.17 (mobile), §6.3 (staff), §9.6 (silent push) as "Batch 3 (planned)" blocks, the §11.2 cross-reference rows for `CORE_BOARDS.*` and `QUICK_SPEAKS.DEFAULT_SLOTS*`, and the §12.3 mobile-impact table; DB_SCHEMA gains §4.5-§4.7 and the §9 migration heads; TASKS.md gains the Batch 3 blocks. Then update the hand-off doc (`docs/proposals/mobile-integration-batch3.md`, batch3-plan.md §5) to version 0.3 and hand the list of changes to the orchestrator for the shared Claude Doc.

- [ ] X-09 (shared) Batch 3 env vars and deploy checklist — depends on: S-23, S-24, S-27
  - Acceptance: `server/.env.example` lists `QUICK_SPEAK_SLOTS_BASIC=3`, `QUICK_SPEAK_SLOTS_PRO=6`, `BOARD_SYNC_PUSH_DELAY_SECONDS=60` with one-line comments; names match `server/config/settings/base.py`. Deploy checklist (SPEC §9.2 / §10.2) adds: run `dashboard/0002`..`0004`; run `python manage.py seed_core_boards --dry-run` then without the flag and keep the missing-media report for the client (Q-C2); hand the test server URL plus one Basic and one Pro communicator/caregiver pair (the Pro pair with the **caregiver** Pro and the communicator not, to exercise D-C7) to the mobile developer (hand-off doc Stage 1 exit); confirm with the mobile developer that live builds ignore `type: "board_updated"` data pushes before the first staff board edit in production.
