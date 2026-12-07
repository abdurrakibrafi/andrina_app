# ChatterBee — API Contract (as-built)

Documents the API **as it behaves today** (read from code on 2026-12-06; updated after the Batch 1 security fixes S-01..S-06 were implemented). Base URL: `https://api.chatterbeeapp.com`.
Source of routes: `server/config/urls.py` + each `server/apps/*/urls.py`. Field names are exactly what the API returns today.
Problems found while documenting are referenced by Known-issue IDs (`K-…`) defined in `docs/SPEC.md` §8.
Blocks marked **"Batch 2 (planned)"** describe approved, backward-compatible changes from `docs/TASKS.md` Batch 2 that are **not live yet**. Until the task is reviewed (`[x]`), the existing text describes the live behaviour. The admin panel may code against the planned examples (CLAUDE.md Phase 1.4). The mobile impact of every planned change is in §12.2.
Blocks marked **"Batch 3, not live yet"** (approved 2026-12-07, `docs/TASKS.md` Batch 3, source `docs/proposals/batch3-plan.md`) describe **new** endpoints only: §5.14-§5.17 (mobile, new builds), §6.3 (staff, admin panel) and the silent push §9.6. No existing endpoint changes. Mobile impact in §12.3; `api.js` keys in §11.2. The mobile developer's copy of §5.14-§5.17 and §9.6 is `docs/proposals/mobile-integration-batch3.md` (v0.3).

## 0. Conventions

### 0.1 Auth column
| Value | Meaning |
|---|---|
| `anon` | No permission check (DRF `AllowAny`, or no permission declared — the project default is `AllowAny`). |
| `user` | `IsAuthenticated` — any valid JWT (`Authorization: Bearer <access>`). |
| `user (caregiver)` | `IsAuthenticated` plus an in-view check `profile.role == 'caregiver'` (fails with **400**, not 403). |
| `staff` | DRF `IsAdminUser` (`is_staff=True`). |
| `superuser` | `IsSuperUser` (`server/apps/core/permissions.py`, `is_superuser=True`). |
| `basic` | HTTP Basic with `DOCS_USERNAME`/`DOCS_PASSWORD`. |

### 0.2 Consumer column
| Tag | Meaning |
|---|---|
| **AP** | Called by live admin-panel code (`admin-panel/src/components/lib/*.js`, used by a page). |
| **MOB?** | Presumed used by the mobile app (no mobile code in repo — see SPEC Q1). **Backward-compat sensitive.** Do not rename, remove, or reshape. |
| **—** | No known consumer. |

### 0.3 Response envelopes
- **A** (`server/apps/setting/utils/mixins.py`):
  ```json
  {"success": true, "message": "…", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 200, "data": {}}
  ```
  Error:
  ```json
  {"success": false, "message": "Validation failed", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 400, "error_code": "VALIDATION_ERROR", "errors": {"email": ["This email address is already registered."]}}
  ```
  `error_code` values: `VALIDATION_ERROR`, `NOT_AUTHENTICATED`, `AUTHENTICATION_FAILED`, `PERMISSION_DENIED`, `RESOURCE_NOT_FOUND`, `METHOD_NOT_ALLOWED`, `UNSUPPORTED_MEDIA_TYPE`, `RATE_LIMITED` (+`retry_after`), `INTEGRITY_ERROR` (409), `API_EXCEPTION`, `INTERNAL_ERROR` (500), `BAD_REQUEST`.
  `data` is omitted when `None`.
- **A\*** — view is declared `(APIView, BaseResponseMixin)`: success bodies are Envelope A, but auth failures and unexpected errors use DRF defaults (`{"detail": "Authentication credentials were not provided."}` 401, bare 500). See K-B10.
- **B** (`server/apps/dashboard/views.py:804`): `{"success": true, "message": "Success", "data": {}}`; error `{"success": false, "message": "…", "errors": null}`. Auth failures are DRF default (`{"detail": …}` 401/403).
- **C** (settings views): `{"success": true, "message": "…", "data": …}` (no timestamp).
- **Raw** — body shown per endpoint.
- **DRF** — default DRF errors `{"detail": "…"}` / `{"field": ["…"]}`.

### 0.4 Common status codes
- 401 missing/invalid JWT (shape depends on envelope, see above).
- 403 `staff` endpoints for non-staff: Envelope A `{"success": false, "message": "You do not have permission to perform this action.", "error_code": "PERMISSION_DENIED", …}` for A views; `{"detail": "You do not have permission to perform this action."}` for A\*/B/function views.
- 429 throttled: anon 20/min, user 1000/day (staff exempt).

### 0.5 Pagination
No global pagination class. Paginated admin endpoints use `?page=` & `?page_size=` and return `total_count`, `page`, `page_size` (+ `total_pages` on content lists). Notification inbox is **not** paginated.

**Batch 4 (planned, S-29), tolerant paging values** (approved 2026-12-07, not live yet). Applies to every paginated admin list endpoint:
- `page` missing, not an integer, or < 1 → `1`.
- `page_size` (`per_page` on `GET /api/notification/admin-notifications/unified/`) missing, not an integer, or < 1 → default `20`.
- No server maximum. The admin panel caps its own requests at 500 rows per page (A-21).
- Response shapes are unchanged; the echoed `page` / `page_size` (`current_page` / `per_page` on the unified endpoint) are the values actually used.

Today the content lists (`admin/categories/`, `admin/subcategories/`, `admin/items/`) already apply this rule. `admin/users/`, `admin/subscriptions/` and the unified notifications endpoint do not validate yet: a non-integer or out-of-range value can return an error or a wrong slice until S-29 is done.

### 0.6 Languages
`lang` query param on GET, `lang` form/body field on writes; values `en` (default), `es`, `fr`. Translated objects return `translations: {"<lang>": {…}}` collapsed to the requested language when a `lang` is known to the serializer.

### 0.7 Counts
138 URL routes total: 6 infrastructure (`/`, `/api/`, `/api/schema/`, `/api/docs/swagger/`, `/api/docs/redoc/`, `/admin/`) + **132 API routes**: top-level content 4, accounts 27, caregiver 21, communicator 13, dashboard 23, activity 6, subscription 5, notification 20, settings 13. (Aliases count as separate routes; the 4 lightweight content views are mounted 3 times.) Admin panel consumes 31 routes.

---

## 1. Infrastructure

| Method | Path | Auth | Notes | Consumer |
|---|---|---|---|---|
| GET | `/` | basic | HTML API landing page (`server/config/api_view.py`). | — |
| GET | `/api/` | basic | Same page. | — |
| GET | `/api/schema/` | basic | drf-spectacular OpenAPI. | — |
| GET | `/api/docs/swagger/` | basic | Swagger UI. | — |
| GET | `/api/docs/redoc/` | basic | Redoc. | — |
| * | `/admin/` | Django session (staff) | Django admin. | — |
| GET | `/media/<path>` | anon | Served by Nginx. | MOB?, AP |

---

## 2. Lightweight content API (shared views)

Views: `server/apps/communicatior/content_views.py`. Mounted at **three** prefixes, identical behaviour:
- `/api/categories/`, `/api/categories/<category_id>/items/`, `/api/sub-categories/<sub_category_id>/items/`, `/api/search/` (`server/config/urls.py:74-77`)
- `/api/communicator/…` same 4 suffixes (`server/apps/communicatior/urls.py:28-41`)
- `/api/caregiver/…` same 4 suffixes (`server/apps/caregiver/urls.py:14-17`)

Auth: `user`. Envelope **A\***. Consumer: **MOB?**

Target user resolution (`server/apps/dashboard/utils.py:213-265`), query `communicator_id` (or `target_user_id`):
- communicator caller: must be omitted or equal to self, else **403** "Communicators cannot access other users' content".
- caregiver caller: must be an active connection (else **403**); if omitted, first active connection (else **400** "No connected communicator found. Please specify communicator_id.").
- staff: any user id (404 if missing), default self.
- other (no role): self only (403 otherwise).

Common query params: `lang` (default `en`), `buddy_mode` (`true|1|yes` / anything else; default = target profile's `buddy_mode`; `buddy-mode` in path forces true).

### 2.1 GET `{prefix}categories/`
Response 200 (Envelope A). Headers `ETag`, `Last-Modified`. Request header `If-None-Match` matching → **304** empty body.
```json
{
  "success": true,
  "message": "Categories retrieved successfully",
  "timestamp": "2026-12-06T10:15:30.123456+00:00",
  "status_code": 200,
  "data": {
    "is_customized": true,
    "is_buddy_mode": false,
    "updated_at": "2026-11-30T08:12:01.553210+00:00",
    "etag": "\"5d41402abc4b2a76b9719d911017c592\"",
    "categories": [
      {"id": 12, "name": "Food", "color": "#FFD700", "image_icon": "https://api.chatterbeeapp.com/media/category_icons/food.png", "order": 1, "items_count": 14, "sub_categories_count": 3}
    ],
    "quick_speaks": [
      {"id": 3, "word": "Yes", "color": "#4CAF50", "image_icon": null, "speak": "https://api.chatterbeeapp.com/media/quick_speak_audio/yes_en.mp3", "order": 1}
    ],
    "quickspeaks": [
      {"id": 3, "word": "Yes", "color": "#4CAF50", "image_icon": null, "speak": "https://api.chatterbeeapp.com/media/quick_speak_audio/yes_en.mp3", "order": 1}
    ],
    "total_categories": 1,
    "total_quickspeaks": 1
  }
}
```
Errors: 400/403/404 (target resolution) as Envelope A error; 401 DRF.

### 2.2 GET `{prefix}categories/<category_id>/items/`
Category id may be a default id (resolved to the user's copy if one exists) or the user's own id. Another user's category → 404.
```json
{
  "success": true, "message": "Category items retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "category": {"id": 12, "name": "Food", "color": "#FFD700", "image_icon": null, "order": 1},
    "items": [{"id": 101, "word": "Apple", "color": "#FF0000", "image_icon": "https://api.chatterbeeapp.com/media/item_icons/apple.png", "speak": null, "order": 1}],
    "sub_categories": [{"id": 40, "name": "Fruit", "color": "#FFA500", "image_icon": null, "order": 1, "items_count": 8}],
    "total_items": 1,
    "total_sub_categories": 1
  }
}
```
Errors: 404 `{"success": false, "message": "Category not found", "error_code": "RESOURCE_NOT_FOUND", …}`.

**Batch 3 (approved 2026-12-07, S-21, Q-C10 "hidden"), not live yet:** a hidden default category (`user IS NULL`, `is_active=False`, `is_deleted=False`) that a `category` slot of an **active** board points at opens here with 200 instead of 404, so the board's "Things" / "Places" shortcut tiles work when the seed created those categories hidden. The same exception applies to §2.3 for a hidden default sub-category referenced by a board slot. Every other inactive category still returns 404. No shape change. The hidden category itself still never appears in §2.1.

### 2.3 GET `{prefix}sub-categories/<sub_category_id>/items/`
```json
{
  "success": true, "message": "Sub-category items retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "sub_category": {"id": 40, "name": "Fruit", "color": "#FFA500", "image_icon": null, "order": 1},
    "items": [{"id": 101, "word": "Apple", "color": "#FF0000", "image_icon": null, "speak": null, "order": 1}],
    "total_items": 1
  }
}
```
Errors: 404 "Sub-category not found".

### 2.4 GET `{prefix}search/?q=<text>&limit=30`
`q` required (400 "Search query 'q' is required"); `limit` 1–100 (default 30) for items; quick-speaks capped at 15.
```json
{
  "success": true, "message": "Search completed successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "search_query": "app",
    "items": [{"id": 101, "word": "Apple", "color": "#FF0000", "image_icon": null, "speak": null, "order": 1, "category_id": 40, "category_name": "Fruit"}],
    "quickspeaks": [],
    "quick_speaks": [],
    "total_results": 1
  }
}
```

---

## 3. accounts — `/api/auth/`

Files: `server/apps/accounts/urls.py`, `views/auth_views.py`, `views/inviation_views.py`, `views/profile_views.py`, `views/seed_data.py`, `serializers.py`.

### 3.1 POST `/api/auth/communicator/register/` and POST `/api/auth/caregiver/register/`
Auth `anon` (anon throttle). Envelope A. Consumer **MOB?**
Request (JSON or form; `firstName`/`lastName` accepted as aliases):
```json
{"email": "sam@example.com", "password": "S3cure!pass", "password2": "S3cure!pass", "first_name": "Sam", "last_name": "Lee", "full_name": ""}
```
Response **201**:
```json
{"success": true, "message": "Registration successful. Please check your email for verification code.", "timestamp": "…", "status_code": 201, "data": {"email": "sam@example.com", "is_sent": true}}
```
Errors 400 `VALIDATION_ERROR` (`email` already registered, password validators, `password` mismatch, missing names). User is created inactive; role `communicator` or `caregiver`.

### 3.2 POST `/api/auth/verify-email/`
Auth `anon`. **Raw** success body; errors Envelope A. Consumer **MOB?** (admin-panel has an unused helper with a wrong payload, K-D13).
Request `{"email": "sam@example.com", "otp": "4821"}`
Response 200:
```json
{"refresh": "eyJhbGciOi…", "access": "eyJhbGciOi…", "message": "Email verified successfully"}
```
Errors 400: `{"email": "User with this email does not exist."}`, `{"otp": "Invalid OTP."}`, `{"otp": "OTP has expired."}` (inside Envelope A `errors`).
**Batch 2 (planned, S-13), OTP lockout:**
- After `OTP_MAX_FAILED_ATTEMPTS` (5) wrong codes for the user and purpose `verification`, unused OTPs are burned. For `OTP_LOCKOUT_SECONDS` (900) every code is rejected, including the correct one, with the same 400 shape:
  ```json
  {"success": false, "message": "Validation failed", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 400, "error_code": "VALIDATION_ERROR", "errors": {"otp": ["Too many incorrect attempts. Request a new code and try again later."]}}
  ```
- A success clears the counter. Resending an OTP does not reset it.
- The `errors.otp` value keeps the endpoint's existing form (a string or a list, as the serializer produces today).

### 3.3 POST `/api/auth/resend-otp/`
Auth `anon`. Envelope A. Consumer **AP** (forgot-password), **MOB?**
Request `{"email": "sam@example.com", "purpose": "verification" | "password_reset"}`
Response 200 `{"success": true, "message": "OTP has been sent to your email", …}` (also returned for unknown emails).
Errors: 400 invalid purpose; **500** for blocked user or already-verified email (K-B1).
**Batch 2 (planned, S-11):** the two 500s become 400 Envelope A through the view's existing `error_response(message=str(e.detail…), status_code=400)` branch (`server/apps/accounts/views/auth_views.py:253-257`). Like the login errors, the body has no `error_code` and no `errors`. Unknown emails still get 200.
```json
{"success": false, "message": "Your account has been suspended. Please contact support.", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 400}
```
```json
{"success": false, "message": "Email is already verified", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 400}
```

### 3.4 POST `/api/auth/login/`
Auth `anon`. Envelope A. Consumer **AP**, **MOB?**
Request `{"email": "sam@example.com", "password": "S3cure!pass"}`; optional `source: "admin"`, `role: "admin"|"superadmin"`, header `X-Client-Type: admin` → admin-portal detection (also any `Origin`/`Referer` containing "admin").
Response 200:
```json
{
  "success": true, "message": "Login successful", "timestamp": "…", "status_code": 200,
  "data": {
    "refresh": "eyJhbGciOi…",
    "access": "eyJhbGciOi…",
    "user": {
      "id": 42, "email": "sam@example.com",
      "role": "caregiver",
      "profile_role": "caregiver",
      "first_name": "Sam", "last_name": "Lee", "full_name": "Sam Lee",
      "is_profile_completed": true, "is_pro": false,
      "is_staff": false, "is_superuser": false
    }
  }
}
```
`role` is `"superadmin"` for staff/superusers when the request is detected as admin-portal; otherwise the profile role (may be `null`).
Errors: 401 "Invalid email or password"; 401 "Please verify your email before logging in"; 401 "This account was deactivated. Please reset your password to restore access."; 403 "Your account has been suspended. Please contact support."
Informational: these login errors are built with `error_response(message=…, status_code=…)` only, so the body carries **no `error_code`** (and no `errors`). The blocked-user 403 is `{"success": false, "message": "Your account has been suspended. Please contact support.", "timestamp": "…", "status_code": 403}`. Clients must distinguish cases by `status_code` and `message`. (`social-auth/` returns the same message with `error_code: "PERMISSION_DENIED"`, §3.16.)

### 3.5 POST `/api/auth/logout/`
Auth `user`. Envelope A. Consumer **AP** (sends no body → 400, K-A1), **MOB?**
Request `{"refresh": "eyJhbGciOi…"}` → 200 `{"success": true, "message": "Logged out successfully", …}`. Errors 400 "Refresh token is required" / "Invalid or expired refresh token".

### 3.6 POST `/api/auth/token/refresh/`
Auth `anon`. **Raw** (SimpleJWT). Consumer **MOB?**
Request `{"refresh": "eyJ…"}` → 200 `{"access": "eyJ…", "refresh": "eyJ…"}` (rotated; old refresh blacklisted). 401 `{"detail": "Token is invalid or expired", "code": "token_not_valid"}`.

### 3.7 POST `/api/auth/password/reset-request/`
Auth `anon`. Envelope A. Consumer **MOB?** (admin-panel helper exists but the page uses resend-otp).
Request `{"email": "sam@example.com"}` → 200 `{"success": true, "message": "If the email exists, a password reset OTP has been sent", …}`.

### 3.8 POST `/api/auth/password/reset-verify-otp/`
Auth `anon`. Envelope A. Consumer **AP**, **MOB?**
Request `{"email": "sam@example.com", "otp": "4821"}` → 200 `{"success": true, "message": "OTP verified successfully", "data": {"email": "sam@example.com"}, …}`. Does not consume the OTP. Errors 400 (`email`/`otp`).
**Batch 2 (planned, S-13):** OTP lockout as in §3.2. The counter for purpose `password_reset` is shared with §3.9.

### 3.9 POST `/api/auth/password/reset-confirm/`
Auth `anon`. Envelope A. Consumer **AP**, **MOB?**
Request `{"email": "sam@example.com", "otp": "4821", "new_password": "N3w!pass", "new_password2": "N3w!pass"}` → 200 `{"success": true, "message": "Password has been reset successfully", …}`. Side effect: `is_active=True`, `is_deleted=False`. Errors 400.
**Batch 2 (planned, S-13):** OTP lockout as in §3.2, sharing the `password_reset` counter with §3.8. While locked, the password is not changed.

### 3.10 POST `/api/auth/password/change/`
Auth `user`. Envelope A. Consumer **AP**, **MOB?**
Request `{"old_password": "…", "new_password": "…", "new_password2": "…"}` → 200 "Password changed successfully". 400 "Current password is incorrect" / validation.

### 3.11 POST `/api/auth/account/delete/`
Auth `user`. Envelope A. Consumer **MOB?** Request `{"confirm": true}` → 200 "Account has been deactivated successfully" (soft delete). 400 if `confirm` false.

### 3.12 POST `/api/auth/account/parmanent/delete/`
Auth `user`. Envelope A. Consumer **MOB?** Request `{"confirm": true}` → 200 "Account has been deleted successfully" (hard delete, cascades).

### 3.13 GET | PUT | PATCH `/api/auth/profile/`
Auth `user`. Envelope A. Consumer **AP** (GET; PUT multipart), **MOB?**
PUT/PATCH accept **multipart/form-data or form-urlencoded only** (JSON → 415). Writable: `first_name`, `last_name`, `full_name`, `buddy_mode`, `speech_mode`, `is_profile_completed`, `profile_type`, `avatar` (file). `role` read-only. `voice_type` is returned but **not** writable here.
GET/PUT 200:
```json
{
  "success": true, "message": "Profile retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "id": 17, "email": "sam@example.com", "first_name": "Sam", "last_name": "Lee", "full_name": "Sam Lee",
    "role": "communicator", "buddy_mode": false, "speech_mode": "speak_words_immediately",
    "is_profile_completed": true, "is_pro": false, "profile_type": "adult", "voice_type": "female_adult",
    "avatar": "https://api.chatterbeeapp.com/media/avatars/sam.jpg"
  }
}
```
PUT message: "Profile updated successfully" (also queues a "Profile Updated" push). 400 `BAD_REQUEST` with `errors`. 404 "Profile not found".

### 3.14 PUT | PATCH `/api/auth/profile/update/`
Auth `user`. **Raw** (DRF generic). Consumer **MOB?**
Request fields: `first_name`, `last_name`, `full_name`, `email`, `profile_type`, `buddy_mode`, `speech_mode`, `is_profile_completed`, `avatar`. PUT requires all non-optional fields (DRF full update); PATCH partial.
Response 200:
```json
{"first_name": "Sam", "last_name": "Lee", "full_name": "Sam Lee", "email": "sam@example.com", "profile_type": "adult", "buddy_mode": false, "speech_mode": "speak_words_immediately", "is_profile_completed": true, "avatar": null, "message": "Profile updated successfully."}
```
When `email` changes: adds `"email_verification_pending": true` and a different message — but the flow is broken (K-B2; likely 500 from `send_mail`).
**Batch 2 (planned, S-12):**
- Same request and response keys.
- The new email is normalised (lower-case, trimmed) and compared case-insensitively. A different-case copy of the current email is a no-op: plain 200, no OTP.
- On a real change:
  - the address is stored in `UserProfile.temp_email`;
  - a 4-digit OTP (10 min) is mailed to the **new** address via Mailgun;
  - `email` in the response still shows the current address until verified.
  ```json
  {"first_name": "Sam", "last_name": "Lee", "full_name": "Sam Lee", "email": "sam@example.com", "profile_type": "adult", "buddy_mode": false, "speech_mode": "speak_words_immediately", "is_profile_completed": true, "avatar": null, "email_verification_pending": true, "message": "Profile updated. Please verify your new email address with the code sent."}
  ```
- 400 (DRF field error) `{"email": ["This email is already in use."]}` when another user already has the email (case-insensitive). The message is unchanged.

### 3.15 POST `/api/auth/profile/verify-email-change/`
Auth `user`. **Raw**. Consumer **MOB?** Request `{"otp": "4821"}` → intended 200 `{"detail": "Email successfully updated."}`. Currently 500 (K-B2).
**Batch 2 (planned, S-12 and S-13):**
- 200 `{"detail": "Email successfully updated."}`: `user.email` becomes the pending address and a notice is mailed to the old address (best effort).
- DRF-style 400 for a wrong or expired OTP, for no pending change, or when the address was taken in the meantime.
- OTP lockout as in §3.2 (purpose `email_change`), returned as `{"otp": ["Too many incorrect attempts. Request a new code and try again later."]}`.

### 3.16 POST `/api/auth/social-auth/`
Auth `anon`. Envelope A. Consumer **MOB?** Provider tokens are verified server-side when sent (K-S1, implemented in S-02, Batch 1). Tokenless email-only sign-in is still accepted for non-staff accounts while `SOCIAL_AUTH_REQUIRE_TOKEN=False` (the default).
Request (legacy, tokenless) `{"email": "sam@example.com", "provider": "google" | "apple" | "facebook" | "email" | "other", "name": "Sam Lee"}`
Response 200:
```json
{"success": true, "message": "Login successful", "timestamp": "…", "status_code": 200, "data": {"refresh": "eyJ…", "access": "eyJ…", "user": {"id": 42, "email": "sam@example.com", "name": "Sam Lee", "social_auth_provider": "google"}}}
```
`name` is optional; a request without it returns 200 (K-B3 fixed in S-02). New users get `role = null`.
Before Batch 1: no token was verified, blocked/inactive users were re-activated, and a request without `name` returned 500.

**Implemented in S-02 (Batch 1; additive, backward compatible):**
- New OPTIONAL request fields:
  - `id_token` (string): provider ID token for `google` and `apple`.
  - `access_token` (string): Facebook user access token for `facebook`.
- `email` stays required when no token is sent. When a token is sent, `email` is optional; if it is sent, it must match the verified email (case-insensitive). Login and account creation use the verified email only.
- Example with a token:
  ```json
  {"provider": "google", "id_token": "eyJhbGciOiJSUzI1NiIs…", "email": "sam@example.com", "name": "Sam Lee"}
  ```
- Success body unchanged (`refresh`, `access`, `user.{id,email,name,social_auth_provider}`). `user.name` comes from `profile.full_name` (`""` when empty). When `name` is sent and `profile.full_name` is empty, `name` is saved. A request without `name` returns 200.
- Server settings (env): `SOCIAL_AUTH_REQUIRE_TOKEN` (default `False`), `GOOGLE_CLIENT_IDS`, `APPLE_CLIENT_IDS`, `FACEBOOK_APP_ID`, `FACEBOOK_APP_SECRET`.
- With `SOCIAL_AUTH_REQUIRE_TOKEN=False` and no token sent, the legacy email-only login stays (a warning is logged), except for staff accounts (see 403 below).
- Account lookup and creation (`SocialAuthSerializer.create_or_login_user`):
  - The email used is the verified token email (already lower-cased by the verifier) or, in tokenless mode, the sent `email`.
  - Lookup tries an **exact** `email` match first, then a **case-insensitive** match (`email__iexact`, lowest `id` wins if several case variants exist).
  - When no account matches, a new user is created with the email **lower-cased and stripped**, `is_active=True`, `social_auth_provider=<provider>`.
  - An existing user's `social_auth_provider` is set only when it is empty.
- Provider `email` / `other`: these providers have no token field and cannot be verified. Sending **any** token (`id_token` or `access_token`) with them returns 400 `errors.provider`, **whatever `SOCIAL_AUTH_REQUIRE_TOKEN` is set to**. Without a token they work only in legacy mode (`SOCIAL_AUTH_REQUIRE_TOKEN=False`).
- Staff guard: when no token is sent, the request is refused if **any** account whose email matches case-insensitively (`email__iexact`) has `is_staff` or `is_superuser`. So `ADMIN@example.com` cannot sign in tokenless as `admin@example.com`. The check runs before the blocked/inactive check and applies regardless of `SOCIAL_AUTH_REQUIRE_TOKEN`.
- Errors added in S-02 (all Envelope A):

  | Status | `error_code` | When |
  |---|---|---|
  | 400 | `VALIDATION_ERROR` | Sent `email` does not match the verified email (`errors.email`: "Email does not match the verified provider email."). |
  | 400 | `VALIDATION_ERROR` | The verified token carries no email, for example an Apple or Facebook token without email (`errors.email`: "The provider token does not include an email address."). |
  | 400 | `VALIDATION_ERROR` | Provider is `google`/`apple`/`facebook`, and its token field is empty while `SOCIAL_AUTH_REQUIRE_TOKEN=True` or a token was sent in the other field (`errors.id_token`, or `errors.access_token` for Facebook: "This field is required for this provider."). |
  | 400 | `VALIDATION_ERROR` | Provider is `email`/`other`, and either a token was sent (any `SOCIAL_AUTH_REQUIRE_TOKEN` value) or `SOCIAL_AUTH_REQUIRE_TOKEN=True` (`errors.provider`: "This provider cannot be verified. Use google, apple or facebook."). |
  | 400 | `VALIDATION_ERROR` | No token and no `email` (`errors.email`: "This field is required."). |
  | 401 | `AUTHENTICATION_FAILED` | Token invalid, expired, wrong audience or issuer; a provider call fails; or a token is sent for a provider whose client IDs / app credentials are not configured on the server. Message "Invalid social auth token." |
  | 403 | `PERMISSION_DENIED` | Existing user is blocked, soft-deleted or inactive (including unverified email sign-ups). The user is never re-activated. Message "Your account has been suspended. Please contact support." (same text as `login/`, §3.4). |
  | 403 | `PERMISSION_DENIED` | No token sent and an account matching the email case-insensitively has `is_staff` or `is_superuser`, regardless of `SOCIAL_AUTH_REQUIRE_TOKEN`. Message "Social sign-in for this account requires a verified provider token." |

  Envelope A omits `errors` when it is empty or `None` (`BaseResponseMixin.error_response`, `server/apps/setting/utils/mixins.py`), so 401 and 403 bodies have **no `errors` key**.

  Example 401:
  ```json
  {"success": false, "message": "Invalid social auth token.", "timestamp": "…", "status_code": 401, "error_code": "AUTHENTICATION_FAILED"}
  ```
  Example 403 (tokenless staff/superuser):
  ```json
  {"success": false, "message": "Social sign-in for this account requires a verified provider token.", "timestamp": "…", "status_code": 403, "error_code": "PERMISSION_DENIED"}
  ```
  Example 400 (email mismatch):
  ```json
  {"success": false, "message": "Validation failed", "timestamp": "…", "status_code": 400, "error_code": "VALIDATION_ERROR", "errors": {"email": ["Email does not match the verified provider email."]}}
  ```
  Example 400 (token sent with provider `email`):
  ```json
  {"success": false, "message": "Validation failed", "timestamp": "…", "status_code": 400, "error_code": "VALIDATION_ERROR", "errors": {"provider": ["This provider cannot be verified. Use google, apple or facebook."]}}
  ```
- Mobile impact: see §12.

### 3.17 GET | POST `/api/auth/create_bulk_users/`
Auth **`superuser`**, DEBUG only (K-S2). **Raw**. Consumer — (dev tool).
Before Batch 1: anonymous access on GET and POST, routed in every environment.
**Implemented in S-01 (Batch 1):** superuser only (`is_superuser=True`) on GET and POST. Anonymous → 401; authenticated non-superuser (staff included) → 403 (DRF `{"detail": …}`). The route is registered only when `settings.DEBUG` is True, so production returns 404. Removed from the public guide template. Bodies below unchanged.
POST `{"caregiver_count": 10, "communicator_count": 10, "admin_count": 5}` → 201 `{"status": "success", "message": "…", "details": {…}, "users": [{"email": "caregiver1123456@test.com", "password": "Test12345", "role": "caregiver"}], "note": "All users have password: Test12345"}`.
GET → 200 `{"status": "success", "statistics": {…}, "users": [{"id": 1, "email": "…", "full_name": "…", "created_at": "…", "role": "caregiver", "password": "Test12345"}], "caregivers": […], "communicators": […], "admins": […], "note": "…"}`.

### 3.18 POST `/api/auth/invitations/send/`
Auth `user` (serializer requires caregiver). Envelope A\*. Consumer **MOB?**
Request `{"email": "child@example.com"}`
Response **201**:
```json
{
  "success": true, "message": "Invitation sent successfully", "timestamp": "…", "status_code": 201,
  "data": {
    "id": 9, "caregiver": 42, "caregiver_email": "carer@example.com", "caregiver_name": "Pat Carer", "caregiver_avatar": null,
    "communicator": 57, "communicator_email": "child@example.com", "communicator_name": "Alex", "communicator_avatar": null,
    "email": "child@example.com", "status": "Pending", "connection": null,
    "created_at": "2026-12-06T10:15:30Z", "updated_at": "2026-12-06T10:15:30Z"
  }
}
```
Note `status` is the **display** value (`"Pending"`, `"Accepted"`, `"Rejected"`, `"Disconnected"`). Errors 400 `BAD_REQUEST` "Validation error" with `errors.email`: "Only caregivers can send invitations", "Cannot invite yourself", "Profile limit reached. Your plan allows N profile(s).", "Free users can only connect to 1 profile. Please upgrade your subscription.", "User with this email does not exist", "This user is not a communicator", "Invitation already sent to this email", "Already connected to this user". Side effect: push+in_app+email notification to communicator.

### 3.19 POST `/api/auth/invitations/accept/`
Auth `user` (communicator). Envelope A\*. Consumer **MOB?**
Request `{"invitation_id": 9}` → 200 `{"success": true, "message": "Invitation accepted successfully", "data": {"invitation": {…InvitationSerializer…}, "connection": {…ProfileConnectionSerializer, see 3.22…}}, …}`. Errors 400 `errors.invitation_id`: "Only communicators can accept invitations", "Invitation not found", "This invitation is not for you", "Invitation already accepted".

### 3.20 POST `/api/auth/invitations/reject/`
Auth `user`. Envelope A\*. Consumer **MOB?** Request `{"invitation_id": 9}` → 200 `{"message": "Invitation rejected", "data": {…InvitationSerializer…}}`.

### 3.21 GET `/api/auth/invitations/?type=sent|received|all&status=pending|accepted|rejected|disconnected`
Auth `user`. Envelope A\*. Consumer **MOB?**
→ 200 `{"success": true, "message": "Invitations retrieved successfully", "data": {"invitations": [ …InvitationSerializer… ], "total_count": 1}, …}`.

### 3.22 GET `/api/auth/connections/`
Auth `user (caregiver)`. Envelope A\*. Consumer **MOB?**
```json
{
  "success": true, "message": "Connections retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "connections": [
      {
        "id": 5, "caregiver": 42, "caregiver_email": "carer@example.com", "caregiver_name": "Pat Carer", "caregiver_avatar": null,
        "caregiver_profile_type": "adult", "caregiver_voice_type": "female_adult",
        "communicator_id": 57, "communicator_email": "child@example.com", "communicator_name": "Alex", "communicator_avatar": null,
        "communicator_profile_type": "child", "communicator_voice_type": "male_child",
        "is_active": true, "status": "accepted", "created_at": "2026-12-01T09:00:00Z"
      }
    ],
    "subscription_info": {"max_profiles": 1, "current_profiles": 1, "can_add_more": false}
  }
}
```
`max_profiles` may be the string `"unlimited"`. Avatar fields here are relative media paths (no request in serializer context), e.g. `"/media/avatars/a.jpg"`.

### 3.23 POST `/api/auth/connections/disconnect/`
Auth `user` (caregiver owner). Envelope A\*. Consumer **MOB?** Request `{"connection_id": 5}` → 200 `{"message": "Profile disconnected successfully", "data": {…connection…}}`. 400 "Connection not found" / "You can only disconnect your own connections" / "Connection already inactive".

### 3.24 GET `/api/auth/connections/stats/`
Auth `user (caregiver)`. Envelope A\*. Consumer **MOB?**
→ `data`: `{"connections": {"total": 2, "active": 1, "inactive": 1}, "invitations": {"pending": 0, "accepted": 2, "rejected": 0}}`.

### 3.25 POST `/api/auth/connections/switch/`
Auth `user`. Envelope A\*. Consumer **MOB?** (K-S10)
Request `{"target_user_id": 57}` (or `communicator_id`)
```json
{
  "success": true, "message": "Switched account successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "access": "eyJ…", "refresh": "eyJ…", "user_id": 57, "role": "communicator", "is_active": true,
    "user": {"id": 57, "email": "child@example.com", "role": "communicator", "first_name": "Alex", "last_name": "Kim", "full_name": "Alex Kim", "buddy_mode": true, "speech_mode": "build_sentence_then_speak", "is_profile_completed": true, "is_pro": false, "profile_type": "child", "avatar": null, "is_active": true, "created_at": "…", "updated_at": "…"}
  }
}
```
Errors 400 "target_user_id or communicator_id is required." / "Cannot switch to an inactive, blocked, or deactivated account." / "You do not have permission to switch to this linked profile."; 404 "Target user profile not found."

**Batch 2 (planned, S-17; decision 1, strict, no grace period).** Request body and success shape are unchanged.

| Caller token | Target | Result |
|---|---|---|
| caregiver, plain login token | communicator with an active `ProfileConnection(caregiver=caller, communicator=target)` | 200. The new refresh and access tokens carry the claim `acting_caregiver_id: <caller id>`. |
| switched token (`acting_caregiver_id = C`) | caregiver `C` | 200. Plain caregiver tokens (no claim). The connection does not need to be active any more. |
| switched token (`acting_caregiver_id = C`) | another communicator with an active connection to `C` | 200. The claim is kept. |
| communicator, plain login token | any caregiver | **403** |
| switched token (`acting_caregiver_id = C`) | a caregiver other than `C` | **403** |
| caregiver | unconnected communicator | **403** |
| superuser | any user | 200, unchanged. |

- The claim is copied into the access token, and SimpleJWT keeps it on `token/refresh/` rotation.
- The other 400s (missing id, inactive / blocked / deleted target) and the 404 are unchanged.
- The permission denial changes from 400 to **403** Envelope A, with the same message:
  ```json
  {"success": false, "message": "You do not have permission to switch to this linked profile.", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 403, "error_code": "PERMISSION_DENIED"}
  ```
- Transition: a caregiver who is switched into a communicator when S-17 deploys holds a token without the claim. Their switch-back gets 403 and they must log in again.

### 3.26 PATCH `/api/auth/communicator/<communicator_id>/settings/`
Auth `user` (connected caregiver or superuser). Envelope A\*. Consumer **MOB?**
Request `{"buddy_mode": true, "speech_mode": "build_sentence_then_speak"}` → 200 `{"message": "Communicator settings updated successfully", "data": {…same user object as 3.25 `user`…}}`. 403 "You do not have permission to manage this communicator."; 404.

---

## 4. caregiver — `/api/caregiver/`

Files: `server/apps/caregiver/urls.py`, `views.py`. Auth `user (caregiver)` unless noted. Envelope **A\***. Consumer **MOB?** for all.
Content objects use the dashboard serializers (see §6.0 shapes): `CategorySerializer`, `ItemSerializer`, `QuickSpeakSerializer`.
Writes are multipart/form-data (files `image_icon`, `speak`) or JSON; `lang` selects which translation is written.

| # | Method | Path | Request | Success (Envelope A `data`) | Notable errors |
|---|---|---|---|---|---|
| 4.1–4.4 | GET | `categories/`, `categories/<id>/items/`, `sub-categories/<id>/items/`, `search/` | see §2 | see §2 | see §2 (auth `user`, any role) |
| 4.5 | POST | `customization/copy-defaults/` | `{"target_user_id": 57, "force": false}` (`repair` alias of `force`) | `{"admin_categories": 12, "caregiver_categories": 1, "subcategories": 30, "items": 410, "admin_quickspeaks": 8, "caregiver_quickspeaks": 0}`; if already customised and not forced: message "This user's content has already been customized." and no `data` | 400 not caregiver / missing id / not connected; 404 target |
| 4.6 | GET | `customization/user/<user_id>/?lang=` | — | `{"is_customized": true, "categories": [CategorySerializer…], "quickspeaks": [QuickSpeakSerializer…]}` | 400 not caregiver (when not self) / not connected; 404 |
| 4.7 | GET | `customization/buddy-mode/user/<user_id>/?lang=` | — | as 4.6 plus `"is_buddy_mode": true` | as 4.6 |
| 4.8 | GET | `content/<user_id>/` | alias of 4.6 | | |
| 4.9 | GET | `content/buddy-mode/<user_id>/` | alias of 4.7 | | |
| 4.10 | PUT | `customization/category/<category_id>/` | `name`, `lang`, `color`, `order`, `is_active`, files `speak`, `image_icon` | CategorySerializer, message "Category updated successfully" | 400 "Cannot edit default categories. Copy content first." / not connected; 404 |
| 4.11 | PUT | `customization/item/<item_id>/` | `word`, `lang`, `color`, `image_icon` (taken from data, K-B19), `order`, `is_active`, file `speak` | ItemSerializer | as 4.10 |
| 4.12 | PUT | `customization/quickspeak/<quickspeak_id>/` | same as 4.11 | QuickSpeakSerializer | as 4.10 |
| 4.13 | POST | `customization/reset/` | `{"target_user_id": 57}` | `{"categories": 45, "items": 410, "quickspeaks": 8}` (hard delete counts) | 400/404 |
| 4.14 | GET | `content/get-own/` | — | `{"categories": [CategorySerializer…], "quickspeaks": [QuickSpeakSerializer…], "total_categories": 1, "total_quickspeaks": 0}` | 400 not caregiver |
| 4.15 | POST | `content/create-category/` | `name`* , `lang`, `color` (default `#FFD700`), `order`, `communicator_id`, files `image_icon`, `speak` | CategorySerializer (status **200**) | 400 missing name / not connected; 404 communicator |
| 4.16 | POST | `content/create-subcategory/` | as 4.15 + `main_category_id` (must belong to owner; omitted → creates a root) | CategorySerializer (200) | 400 "Main category not found or doesn't belong to you" |
| 4.17 | POST | `content/create-item/` | `word`*, `category_id` (omitted → owner's "All Categories" root, auto-created), `lang`, `color`, `order`, `communicator_id`, files `image_icon` (Pro only), `speak` | ItemSerializer (200) | non-Pro with image → intended 403, actually 500 (K-B4; Batch 2 (planned, S-11): 403 paywall body, see §5.13); 400 "Category not found or doesn't belong to you" |
| 4.18 | POST | `content/create-quickspeak/` | `word`*, `lang`, `color`, `order`, `communicator_id`, files | QuickSpeakSerializer (200) | 400/404 |
| 4.19 | PUT | `content/update/<content_type>/<content_id>/` | `content_type` ∈ `category|item|quickspeak`; fields as 4.10–4.12 (image from FILES); own content only | serializer of type, message "<Type> updated successfully" | 400 invalid type; 404 |
| 4.20 | DELETE | `content/delete/<content_type>/<content_id>/` | — | no `data`, message "<Type> deleted successfully" (status 200, soft delete) | 400/404 |
| 4.21 | POST | `content/upload-custom-image/` | see §5.13 | | |

Example 4.17 response:
```json
{
  "success": true, "message": "Custom item created successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "id": 902, "category": 310, "category_name": "All Categories", "main_category": 310, "main_category_name": "All Categories",
    "sub_category": null, "sub_category_name": null, "user": 42, "parent_item": null,
    "translations": {"en": {"word": "Grandma", "speak": null}},
    "color": "#FFD700", "image_icon": null, "order": 0, "buddy_mode": false, "is_active": true, "is_deleted": false,
    "created_at": "2026-12-06T10:15:30Z", "updated_at": "2026-12-06T10:15:30Z"
  }
}
```

---

## 5. communicator — `/api/communicator/` (app folder `communicatior`)

Files: `server/apps/communicatior/urls.py`, `views.py`, `content_views.py`. Auth `user`. Envelope **A\***. Consumer **MOB?** for all.

| # | Method | Path | Notes |
|---|---|---|---|
| 5.1–5.4 | GET | `categories/`, `categories/<id>/items/`, `sub-categories/<id>/items/`, `search/` | §2 |
| 5.5 | GET | `content/?lang=&communicator_id=` | Legacy full tree. |
| 5.6 | GET | `content/buddy-mode/?lang=&communicator_id=` | Legacy full tree, buddy mode. |
| 5.7 | GET | `category/<category_id>/?lang=` | One category (own or default) with nested sub-categories/items. |
| 5.8 | GET | `profile/` | Own profile + connected caregivers. |
| 5.9 | PUT | `profile/update/` | `full_name`, `avatar`, `buddy_mode` only. |
| 5.10 | GET | `stats/` | Activity and content counts. |
| 5.11 | POST | `content/pressed/` | Button pressed → notifications. |
| 5.12 | POST | `sentence/pressed/` | Sentence built → notifications. |
| 5.13 | POST | `content/upload-custom-image/` | Pro custom image item. |
| 5.14 | GET | `boards/?lang=&communicator_id=&buddy_mode=` | **Batch 3, not live yet** (S-21). All core boards, slots resolved for the target communicator. `ETag` / 304. |
| 5.15 | GET | `boards/<key>/?lang=&communicator_id=&buddy_mode=` | **Batch 3, not live yet** (S-21). One board. |
| 5.16 | GET | `quick-speak-slots/?lang=&communicator_id=` | **Batch 3, not live yet** (S-23). Fixed Quick Speak slots (Basic 3 / Pro 6). `ETag` / 304. |
| 5.17 | PUT | `quick-speak-slots/<slot>/?communicator_id=` | **Batch 3, not live yet** (S-27). Replace one slot (editor rule, paywall). |

### 5.5 / 5.6 GET `content/`, `content/buddy-mode/`
Target user: caregiver with `communicator_id` → that connected communicator; caregiver without/unknown id → first active connection, or self; others → self (`server/apps/communicatior/views.py:28-42`; no error when the id is not connected).
```json
{
  "success": true, "message": "Content retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "is_customized": false,
    "categories": [
      {
        "id": 12, "user": null, "parent_category": null, "main_category": null,
        "translations": {"en": {"name": "Food", "speak": null}},
        "color": "#FFD700", "image_icon": null, "order": 1, "buddy_mode": false, "is_active": true, "is_deleted": false,
        "sub_categories": [
          {"id": 40, "main_category": 12, "user": null, "parent_category": null, "translations": {"en": {"name": "Fruit", "speak": null}}, "color": "#FFA500", "image_icon": null, "order": 1, "buddy_mode": false, "is_active": true, "is_deleted": false, "items": [ {"…": "ItemSerializer"} ], "items_count": 8, "created_at": "…", "updated_at": "…"}
        ],
        "sub_categories_count": 1,
        "items": [],
        "items_count": 0,
        "created_at": "…", "updated_at": "…"
      }
    ],
    "quickspeaks": [
      {"id": 3, "user": null, "parent_quick_speak": null, "translations": {"en": {"word": "Yes", "speak": null}}, "color": "#4CAF50", "image_icon": null, "order": 1, "buddy_mode": false, "is_active": true, "is_deleted": false, "created_at": "…", "updated_at": "…"}
    ],
    "total_categories": 1,
    "total_quickspeaks": 1
  }
}
```

### 5.7 GET `category/<category_id>/`
→ `data` = one `CategorySerializer` object (as above). 404 "Category not found".

### 5.8 GET `profile/`
```json
{
  "success": true, "message": "Profile retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "user_id": 57, "email": "child@example.com",
    "profile": {"first_name": "Alex", "last_name": "Kim", "full_name": "Alex Kim", "role": "communicator", "profile_type": "child", "buddy_mode": true, "speech_mode": "build_sentence_then_speak", "is_profile_completed": true, "is_pro": false, "voice_type": "male_child", "avatar": null},
    "caregivers": [{"id": 42, "email": "carer@example.com", "name": "Pat Carer", "connected_at": "2026-12-01T09:00:00Z"}],
    "total_caregivers": 1
  }
}
```

### 5.9 PUT `profile/update/`
Request (form or JSON) `full_name`, `avatar` (file), `buddy_mode` → 200 `{"message": "Profile updated successfully", "data": {"full_name": "Alex Kim", "avatar": null, "buddy_mode": true}}`.

### 5.10 GET `stats/`
→ `data`: `{"activity_stats": {"total": 20, "today": 1, "this_week": 5, "this_month": 18}, "content_stats": {"has_customized": true, "total_categories": 24, "total_items": 820, "total_quickspeaks": 16}, "account_created": "2026-10-01T12:00:00+00:00"}`.

### 5.11 POST `content/pressed/`
Request `{"content_type": "item" | "quickspeak", "content_id": 101, "communicator_id": 57, "communicator_name": "Alex", "speak": true}` (`communicator_id`, name fields, `speak`/`is_spoken`/`speak_immediately` optional).
Response 200:
```json
{"success": true, "message": "Content pressed successfully", "timestamp": "…", "status_code": 200, "data": {"content_type": "item", "content_id": 101, "word": "Apple", "speaker_name": "Alex", "notified_users": 2}}
```
Debounced (same user+content within 2 s): `{"message": "Notification debounced", "data": {"notified_users": 0, "debounced": true}}`. Errors 400 missing/invalid `content_type`; 404 "Item not found"/"QuickSpeak not found". Push payload `data`: `{"word", "content_type", "content_id", "communicator_id", "communicator_name", "event": "content_spoken"}`.
`communicator_id` is checked against a connection (K-S9, implemented in S-06, Batch 1): see the 403 rule under §5.12; it applies to both pressed endpoints. Before Batch 1 any `communicator_id` was accepted.

### 5.12 POST `sentence/pressed/`
Request `{"sentence": "I want apple", "communicator_id": 57}` → 200 `{"message": "Notification sent successfully", "data": {"notified_users": 2, "speaker_name": "Alex", "communicator_id": 57}}`. Push `data.event = "sentence_built"`. 400 "sentence is required".

**Implemented in S-06 (Batch 1), for `content/pressed/` and `sentence/pressed/`:** when `communicator_id` is sent and differs from the caller, the caller must be staff or share an active `ProfileConnection` with that user (either direction). Otherwise 403 Envelope A (`error_code: "PERMISSION_DENIED"`) and no notification is sent. A non-existent or malformed id gets the same 403. The check runs before the debounce. Omitting `communicator_id` (or sending the caller's own id) works as before Batch 1. Request and success shapes unchanged. The display-name fields (`communicator_name` / `name` / `full_name`) are still taken from the request.
```json
{"success": false, "message": "You are not connected to this communicator.", "timestamp": "…", "status_code": 403, "error_code": "PERMISSION_DENIED"}
```

### 5.13 POST `content/upload-custom-image/` (also `/api/caregiver/content/upload-custom-image/`)
Multipart: image in `image_icon` | `image` | `photo` | `file` (required); `word` or `name` (required); optional `communicator_id` (caregiver only), `lang`, `color`, `category_color`, audio `speak` | `audio`.
Intended 201 `data` = item + `"category_id"`, `"category_name": "All Categories"`. Non-Pro → intended 403 with paywall metadata, actually 500 (K-B4). Success path may also fail (K-B18).
**Batch 2 (planned, S-11):** a non-Pro caller gets 403 Envelope A with paywall `data`. The same body is returned by §4.17 `content/create-item/` with an image:
```json
{"success": false, "message": "Custom image uploads are only available for ChatterBee Pro subscribers.", "timestamp": "2026-12-06T10:15:30.123456+00:00", "status_code": 403, "error_code": "PERMISSION_DENIED", "data": {"requires_subscription": true, "is_pro": false, "feature": "custom_image_upload"}}
```
`forbidden_response(message, data=None)` adds `data` only when it is given, so other 403 bodies are unchanged.

### 5.14-5.17 Batch 3, not live yet: core boards and Quick Speak slots (S-21, S-23, S-27) — `user`, Envelope A\*, **MOB** (new builds only)

Views: `server/apps/communicatior/board_views.py`, `quick_speak_slot_views.py` (planned), `(APIView, BaseResponseMixin)` with `IsAuthenticated`, as `content_views.py`. Additive: no existing path, method or field changes; `categories/` keeps its `quick_speaks` / `quickspeaks` arrays for older builds. The one existing-endpoint behaviour addition is the hidden-board-category exception in §2.2 / §2.3 (Q-C10).

Shared target-user rules (`resolve_content_target_user`, `server/apps/dashboard/utils.py:213-265`, the same as §2): communicator → self (403 "Communicators cannot access other users' content" for another id); caregiver → must be an active connection (403 "You are not connected to this communicator"), without an id → first connection or 400 "No connected communicator found. Please specify communicator_id."; staff → any id (404 "Communicator not found"). 401 is DRF `{"detail": …}` (A\*).

#### 5.14 GET `boards/` (S-21)
Query: `lang` (default `en`), `communicator_id`, `buddy_mode` (accepted and echoed as `is_buddy_mode`; **does not filter slots** in Phase 1, Q-C5). Headers: `ETag` on 200; `If-None-Match` equal → **304**, empty body, `ETag` header.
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
        "version": 3,
        "slots": [
          {"slot": 1, "type": "word", "item": {"id": 525, "word": "he", "color": "#FFF3B0", "image_icon": null, "speak": null, "order": 0}},
          {"slot": 30, "type": "nav", "target": "back", "label": "Back"}
        ]
      }
    ]
  }
}
```
(The example shows a few slots; the real response always has `columns × rows` entries per board, in slot order. Slot 4 shows a resolved **user copy**: id 9114 is the communicator's copy of default item 504. `config_version` 7 = 4 (`home_1`) + 3 (`home_2`), B1.)

| Field | Meaning |
|---|---|
| `config_version` | (B1, approved 2026-12-07) **SUM** of `Board.version` over **all** boards, active and inactive (0 when there are none). A board's `version` only increases (every real slot change and every Django-admin change to a board field, including `is_active`, bumps it, §6.3.3, DB_SCHEMA §4.5) and boards are never hard-deleted, so the sum only increases and any edit to any board changes it. Boards still have their own `version` values. Replaces the earlier "max over active boards" rule, under which editing `home_2` v1→v2 and then `home_1` v1→v2 left `config_version` at 2 and the `ETag` unchanged. |
| `home_board` | key of the first active board by `order`. |
| `updated_at` | max board `updated_at` over active boards. |
| `etag` | same value as the `ETag` header. An opaque md5 built from the target id, `lang`, `buddy_mode`, `config_version`, the `key:version:is_active` of **every** board (active and inactive, B1), and the newest `Item` / `Category` `updated_at` of the defaults and the target's rows, so a word edit, a slot edit on any board and a board (de)activation all change it. §5.15 also adds the board `key`. |
| slot `type` | `word` (`item` = same shape as `categories/<id>/items/` items, including `order`), `category` (`category.kind` = `category` \| `sub_category`), `nav` (`target` = `home_1` \| `home_2` \| `back` \| `categories`, plus `label`), `empty` (same slot, no shifting). Resolution rules below. |

Slot resolution (S-21; S5 and Q-C10 approved 2026-12-07):
- `word`: the slot's default item must exist, be active and not deleted, else `empty`. If the communicator has an **active, non-deleted** copy (`Item.parent_item` = the default), the copy is shown. A deleted or inactive copy is ignored and the slot falls back to the **default** word (S5, same as the legacy grids `content/` and `categories/<id>/items/`). The item's own category is not checked, so words in the hidden "Core Words" category resolve.
- `category`: the slot's default category must exist and not be deleted, else `empty`. Its `is_active` flag is **not** checked here, because `is_active=False` is how a category is hidden from the `categories/` list (Q-C10). If the communicator has an active, non-deleted copy (`Category.parent_category`), the copy is shown; a deleted or inactive copy falls back to the **default** category (S5, same rule as words). To remove a category tile from a board, staff set the slot to `empty` (§6.3.3); deactivating the category does not remove it.
- `nav`: `target` + `label`. A missing `BoardSlot` row or a missing reference gives `empty`.

Errors: 401 DRF; 400 / 403 / 404 target resolution (Envelope A).

#### 5.15 GET `boards/<key>/` (S-21)
Same params, headers and slot resolution. `data` = one board object (as above) plus `config_version` (the same all-board SUM as §5.14, B1), `updated_at`, `etag` (the §5.14 inputs plus the board `key`, so it also changes when another board is edited), `lang`, `is_buddy_mode`. Unknown or inactive key:
```json
{"success": false, "message": "Board not found", "timestamp": "…", "status_code": 404, "error_code": "RESOURCE_NOT_FOUND"}
```

#### 5.16 GET `quick-speak-slots/` (S-23)
Query: `lang`, `communicator_id`. `ETag` / `304` as §5.14.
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
| `is_pro` | `communicator.is_pro` **or** any active connected caregiver's `is_pro` (D-C7, Q-C9). |
| `max_slots` | `QUICK_SPEAK_SLOTS_PRO` (6) when `is_pro`, else `QUICK_SPEAK_SLOTS_BASIC` (3). `slots` has exactly `max_slots` entries. |
| `locked_slots` | `6 - max_slots`. Rows 4-6 are kept on the server when Pro lapses and return on renewal. |
| `can_edit` | true for staff, a connected caregiver, or a communicator with **no** active caregiver (Q-C7); false for a communicator who has a caregiver. |
| `version` | (S2, approved 2026-12-07) Unix **milliseconds** (integer) of the newest slot-row change: `int(max(updated_at).timestamp() * 1000)`, 0 when there are no rows. Monotonic; compare with "newer than cache", never as a counter. Was unix seconds; milliseconds keep two edits within the same second distinct. |
| `type` | `item`, `quick_speak`, `empty`. Slots come from the communicator's rows when any exist, else from the staff default template (§6.3.4). Resolution (S5, extended to Quick Speak slots, approved 2026-12-07): a default reference shows the communicator's active, non-deleted copy (`parent_item` / `parent_quick_speak`) when one exists; a deleted or inactive copy is ignored and the **default** is shown. Only a missing, deleted or inactive default (or another user's row) gives `empty`; a row the communicator owns that is deleted or inactive also gives `empty` (no default behind it). Report taps with `content/pressed/` using `content_type` `"item"` or `"quickspeak"`. |

#### 5.17 PUT `quick-speak-slots/<slot>/` (S-27)
Query: `communicator_id` (caregiver). Body: exactly one of `{"item_id": 101}`, `{"quick_speak_id": 3}`, `{"clear": true}`.
Success 200: `message` "Quick Speak slot updated successfully", `data` = the §5.16 body with the new `version`. The first edit copies the default template into the communicator's rows (other slots keep their current values); invisible to the app.

| Status | `error_code` | When |
|---|---|---|
| 400 | `VALIDATION_ERROR` | none or more than one of the three keys (`errors.non_field_errors`); `slot` not in 1..6 (`errors.slot`) |
| 403 | `PERMISSION_DENIED` | caller is a communicator who has a caregiver, or an unconnected caregiver (checked before validation): `"message": "Only a connected caregiver can edit Quick Speak slots."` |
| 403 | `PERMISSION_DENIED` | `slot > max_slots`: `"data": {"requires_subscription": true, "is_pro": false, "feature": "quick_speak_slots"}` (same shape as the custom-image paywall, §5.13) |
| 404 | `RESOURCE_NOT_FOUND` | `"Item is not on this communicator's board"` / `"Quick Speak is not on this communicator's board"` (the reference must be a default row or one owned by the communicator, active and not deleted: the set `search/` returns) |

Side effect: immediate silent push (§9.6, scope `quick_speak_slots`, with `communicator_id`) to the communicator and all connected caregivers.

---

## 6. dashboard — `/api/dashboard/` (staff)

Files: `server/apps/dashboard/urls.py`, `views.py`, `serializers.py`. Auth `staff` for every route.

### 6.0 Shared object shapes (`server/apps/dashboard/serializers.py`)
- **ItemSerializer**: `id, category, category_name, main_category, main_category_name, sub_category, sub_category_name, user, parent_item, translations{lang:{word, speak}}, color, image_icon, order, buddy_mode, is_active, is_deleted, created_at, updated_at`.
- **CategoryListSerializer** (root, flat): `id, user, parent_category, main_category, translations{lang:{name, speak}}, color, image_icon, order, buddy_mode, is_active, is_deleted, sub_categories_count, items_count, created_at, updated_at`.
- **SubCategoryListSerializer** (flat): `id, main_category, main_category_name, user, parent_category, translations, color, image_icon, order, buddy_mode, is_active, is_deleted, items_count, created_at, updated_at`.
- **SubCategorySerializer**: SubCategoryList fields minus `main_category_name`, plus `items: [ItemSerializer]`.
- **CategorySerializer** (nested): CategoryList fields plus `sub_categories: [SubCategorySerializer]`, `items: [ItemSerializer]`.
- **QuickSpeakSerializer**: `id, user, parent_quick_speak, translations{lang:{word, speak}}, color, image_icon, order, buddy_mode, is_active, is_deleted, created_at, updated_at`. **No top-level `word`/`speak`** (admin panel expects them, K-A5).
- `image_icon` is `null` when the file is missing on disk.
- When the view passes no `lang` in context, `translations` contains **all** languages (e.g. admin quick-speak list, admin detail GETs).

### 6.1 Content CRUD (Envelope A)
Writes are multipart/form-data: translated field (`name` / `word`) + `lang` + file `speak` are applied to the `lang` translation; other fields (`color`, `order`, `is_active`, `buddy_mode`, `image_icon`, `main_category`, `category`, `parent_*`) through the serializer. Deletes are soft and return **204 with a JSON body** (K-B23).

| Method | Path | Query / body | Success | Consumer |
|---|---|---|---|---|
| GET | `admin/categories/` | `lang`, `search`, `page` (1), `page_size` (20), `nested=true` | `data: {total_count, total_pages, page, page_size, categories: [CategoryListSerializer]}` (nested → CategorySerializer) | **AP** |
| POST | `admin/categories/` | `name`, `lang`, `color`, `is_active`, `buddy_mode`, `order`, `image_icon`, `speak` | 201 `data: CategorySerializer` "Category created successfully" | **AP** |
| GET | `admin/categories/<pk>/` | `lang` | `data: CategorySerializer` (all languages) | — (helper unused) |
| PUT | `admin/categories/<pk>/` | as POST (partial) | `data: CategorySerializer` "Category updated successfully" | **AP** |
| DELETE | `admin/categories/<pk>/` | — | 204 "Category deleted successfully" | **AP** |
| GET | `admin/categories/<pk>/translations/` | — | `data: {"en": {"name": "Food", "speak": null}, "es": {"name": "Comida", "speak": "https://…"}}` | — |
| GET | `admin/subcategories/` | `lang`, `search`, `category_id`, `page`, `page_size` | `data: {total_count, total_pages, page, page_size, sub_categories: [SubCategoryListSerializer]}` | **AP** (`page_size=5000`) |
| GET | `admin/categories/<category_id>/subcategories/` | `lang` | `data: [SubCategorySerializer]` | — (dead UI only) |
| POST | `admin/categories/<category_id>/subcategories/` | as category POST | 201 `data: SubCategorySerializer` | **AP** |
| GET | `admin/subcategories/<pk>/` | `lang` | `data: SubCategorySerializer` | — |
| PUT | `admin/subcategories/<pk>/` | partial | `data: SubCategorySerializer` | **AP** |
| DELETE | `admin/subcategories/<pk>/` | — | 204 | **AP** |
| GET | `admin/items/` | `lang`, `search`, `category_id` (matches category or its sub-categories), `subcategory_id`, `page`, `page_size` | `data: {total_count, total_pages, page, page_size, items: [ItemSerializer]}` | **AP** |
| GET | `admin/subcategories/<subcategory_id>/items/` | `lang` | `data: [ItemSerializer]` | — (dead UI only) |
| POST | `admin/subcategories/<subcategory_id>/items/` | `word`, `lang`, `color`, `is_active`, `buddy_mode`, `order`, `image_icon`, `speak` (`speak_as` ignored) | 201 `data: ItemSerializer` | **AP** |
| GET/POST | `admin/subcategories/null/items/` | GET: `category_id`/`category`; POST: `category`/`category_id`/`subcategory_id` in body (or none → item without category) | as above | **AP** (when no sub-category chosen) |
| GET | `admin/items/<pk>/` | `lang` | `data: ItemSerializer` | — |
| PUT/PATCH | `admin/items/<pk>/` | partial; `category` / `subcategory_id` / `sub_category` / `category_id` / `main_category` resolve the parent; `"null"` strings → null; `translations` may be a JSON string | `data: ItemSerializer` | **AP** |
| DELETE | `admin/items/<pk>/` | — | 204 | **AP** |
| GET | `admin/items/<pk>/translations/` | — | `data: {"en": {"word": "Apple", "speak": null}}` | — |
| GET | `admin/quickspeaks/` | `lang` (applied to query only) | `data: [QuickSpeakSerializer]` (all languages, unpaginated) | **AP** |
| POST | `admin/quickspeaks/` | `word`, `lang`, `color`, `order`, `is_active`, `buddy_mode`, `image_icon`, `speak` | 201 `data: QuickSpeakSerializer` | **AP** |
| GET | `admin/quickspeaks/<pk>/` | `lang` | `data: QuickSpeakSerializer` | — |
| PUT | `admin/quickspeaks/<pk>/` | partial | `data: QuickSpeakSerializer` | **AP** |
| DELETE | `admin/quickspeaks/<pk>/` | — | 204 | **AP** |
| GET | `admin/quickspeaks/<pk>/translations/` | — | `data: {"en": {"word": "Yes", "speak": null}}` | — |

Errors: 400 `BAD_REQUEST` "Invalid data" with serializer `errors`; 404 "Category not found" / "Root category not found" / "Sub-category not found" / "Item not found" / "Quick speak not found".

Example `GET admin/categories/?lang=en&page=1&page_size=10`:
```json
{
  "success": true, "message": "Categories retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "total_count": 24, "total_pages": 3, "page": 1, "page_size": 10,
    "categories": [
      {"id": 12, "user": null, "parent_category": null, "main_category": null, "translations": {"en": {"name": "Food", "speak": null}}, "color": "#FFD700", "image_icon": "https://api.chatterbeeapp.com/media/category_icons/food.png", "order": 1, "buddy_mode": false, "is_active": true, "is_deleted": false, "sub_categories_count": 3, "items_count": 14, "created_at": "2026-02-28T20:45:00Z", "updated_at": "2026-11-30T08:12:01Z"}
    ]
  }
}
```

### 6.2 Stats, users, subscriptions (Envelope B)

#### GET `admin/dashboard/stats/` — **AP**
```json
{
  "success": true, "message": "Admin dashboard statistics retrieved successfully",
  "data": {
    "total_users": 1520, "active_users": 1398, "new_users_today": 4, "new_users_this_week": 37,
    "communicators": 900, "caregivers": 610,
    "total_subscriptions": 120, "active_subscriptions": 98, "trial_subscriptions": 22,
    "monthly_revenue": 41.86, "total_revenue": 41.86,
    "user_growth_data": [{"month": "January", "year": 2026, "count": 110}],
    "revenue_data": [{"month": "January", "year": 2026, "amount": 35.88}]
  }
}
```
(12 entries in each series; revenue is an estimate, K-B15.)

#### GET `admin/users/` — **AP**
Query: `role` (`superadmin|communicator|caregiver`), `is_active`, `is_blocked`, `is_deleted` (`true|false`; deleted users are always excluded), `subscription_status` (`free` or a status), `search` (email, username, profile full_name), `page` (1), `page_size` (20).
```json
{
  "success": true, "message": "Success",
  "data": {
    "total_count": 1520, "page": 1, "page_size": 20,
    "users": [
      {"id": 42, "email": "carer@example.com", "username": null, "full_name": "Pat Carer", "role": "caregiver", "social_auth_provider": "email", "is_active": true, "is_blocked": false, "is_deleted": false, "created_at": "2026-10-01T12:00:00Z", "last_login": null, "subscription_status": "free"}
    ]
  }
}
```
Non-integer `page` → bare 500.
**Batch 2 (planned, S-08):** new optional query param `include_deleted=true|false` (default `false`).
- Without it, the behaviour is unchanged.
- With `include_deleted=true`, the query starts from all users, so `is_deleted=true` returns only deleted users. Same response shape.
- Consumed by A-06 (pagination and `search`) and A-10 ("Deleted" filter: `include_deleted=true&is_deleted=true`).

#### GET `admin/users/<user_id>/` — **AP**
```json
{
  "success": true, "message": "Success",
  "data": {
    "id": 42, "email": "carer@example.com", "username": null, "social_auth_provider": "email",
    "is_active": true, "is_blocked": false, "blocked_at": null, "blocked_reason": null,
    "is_deleted": false, "deleted_at": null, "created_at": "…", "updated_at": "…", "last_login": null,
    "profile": {"role": "caregiver", "full_name": "Pat Carer", "profile_type": "adult", "buddy_mode": false, "voice_type": "female_adult", "avatar": null},
    "subscription": {"status": "active", "subscription_plan_name": "ChatterBee Pro (Monthly)", "subscription_plan_type": "monthly", "current_period_start": "…", "current_period_end": "…", "trial_start": null, "trial_end": null, "canceled_at": null, "payment_status": "paid", "last_payment_date": "…"}
  }
}
```
`subscription` key is omitted when the user has no `UserSubscription`. Deleted users → 404 `{"success": false, "message": "User not found", "errors": null}`.
**Batch 2 (planned, S-08):** `?include_deleted=true` returns a deleted user with 200 in the same shape (`is_deleted: true`, `deleted_at` set). Without the param, behaviour is unchanged. A-10 always sends it.

#### GET `admin/users/stats/` — **AP**
`data`: `{"total_users", "active_users", "blocked_users", "deleted_users", "communicators", "caregivers", "free_users", "subscribed_users", "active_subscriptions", "canceled_subscriptions", "total_earnings": 293.02, "recent_users": [ …same item shape as admin/users list… ]}`.

#### POST `admin/users/block/` — **AP**
Request `{"email": "x@example.com", "reason": "Violation of terms"}` → 200 `{"success": true, "message": "User x@example.com has been blocked", "data": {…user detail…}}`. 400 `{"success": false, "message": "Validation error", "errors": {"email": [...]}}` (not found, superuser, already blocked).

#### POST `admin/users/unblock/` — **AP**
`{"email": "…"}` → 200 "User … has been unblocked". 400 not blocked / not found.

#### POST `admin/users/delete/` — **AP**
`{"email": "…"}` → 200 "User … has been deleted" (soft). 400 superuser / already deleted / not found.

#### POST `admin/users/restore/` — **AP**
`{"email": "…"}` → 200 `{"success": true, "message": "Account restored successfully", "data": {"email": "…"}}`. 400 "Invalid data provided" (not deleted / not found).

#### GET `admin/subscriptions/` — **AP**
Query `status`, `plan_type`, `search`, `page`, `page_size`.
```json
{
  "success": true, "message": "Success",
  "data": {
    "total_count": 120, "page": 1, "page_size": 20,
    "subscriptions": [
      {
        "user": {"id": 42, "email": "carer@example.com", "full_name": "Pat Carer", "role": "caregiver"},
        "subscription": {"id": 7, "status": "active", "plan_name": "ChatterBee Pro (Monthly)", "plan_type": "monthly", "price": "2.99", "current_period_start": "…", "current_period_end": "…", "trial_end": null, "canceled_at": null, "payment_status": "paid", "last_payment_date": "…", "created_at": "…"}
      }
    ]
  }
}
```
`user.*` are `null` for unlinked RevenueCat subscriptions.
**Batch 2 (planned):**
- No shape change.
- After S-16, a cancelled-but-paid subscription shows `status` `active`/`trialing` with `canceled_at` set; A-07 labels it "Canceled, Pro until <current_period_end>".
- A-07 pages with `page`/`page_size`, and takes its stat cards from `admin/users/stats/` (`active_subscriptions`, `canceled_subscriptions`, `total_earnings`).

### 6.3 Batch 3, not live yet: core boards and Quick Speak defaults (S-22, S-28) — `staff`, Envelope A, **AP** (A-13, A-14, A-15)

Views in `server/apps/dashboard/views.py` (planned), `BaseResponseMixin` + `IsAdminUser`: anonymous 401, non-staff 403 Envelope A, as every other `/api/dashboard/admin/*` route. The admin shape shows the **raw default** reference (never a user copy). The admin panel codes against these examples before the backend is live (CLAUDE.md Phase 1.4).

#### 6.3.1 GET `admin/boards/?lang=en` (S-22)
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
Always `columns × rows` slot entries per board (a missing `BoardSlot` row is `type: "empty"`). Every slot object has all of `item`, `category`, `nav_target`, `label`, `staff_edited_at` (null / `""` when unused).

#### 6.3.2 GET `admin/boards/<key>/?lang=en` (S-22)
`data` = one board object as in §6.3.1. 404 `RESOURCE_NOT_FOUND` "Board not found".

#### 6.3.3 PUT `admin/boards/<key>/slots/<slot>/` (S-22)
Body, one of:
```json
{"type": "word", "item_id": 501}
{"type": "category", "category_id": 12}
{"type": "nav", "nav_target": "home_2", "label": "More"}
{"type": "empty"}
```
200: `message` "Board slot updated successfully", `data` = the board (§6.3.1 shape) with the new `version` (unchanged when the PUT was a no-op; no push then either). The slot gets `staff_edited_at` = now, so `seed_core_boards` never overwrites it.
400 `VALIDATION_ERROR` examples: `{"errors": {"item_id": ["Item must be a default (system) item that is not deleted."]}}`, `{"errors": {"category_id": ["Category must be a default (system) category that is not deleted."]}}`, `{"errors": {"nav_target": ["Must be 'back', 'categories' or an active board key."]}}`, `{"errors": {"slot": ["Slot must be between 1 and 30."]}}`, `{"errors": {"type": ["Must be one of word, category, nav, empty."]}}`, `{"errors": {"label": ["Ensure this field has no more than 100 characters."]}}`. 404 "Board not found".
Side effect: coalesced silent push (§9.6, scope `boards`, no `communicator_id`, `version` = the new `config_version`, i.e. the SUM of all board versions, B1) to all users, at most one per `BOARD_SYNC_PUSH_DELAY_SECONDS` (60 s).
Board fields (B1): there is no API to edit a board itself; staff change `is_active`, `title`, `order`, `columns` or `rows` in the Django admin (`/admin/dashboard/board/`). A save that changes any of these fields calls `bump_version()` on the board and schedules the same `boards` push, so `config_version` and the app `ETag` change. A save with no change does nothing; creating a new board sends the push only (it starts at version 1). Board rows cannot be deleted in the Django admin (deactivate instead), so `config_version` never decreases.

#### 6.3.4 GET `admin/quick-speak-slots/defaults/?lang=en` (S-28)
The staff default template (`QuickSpeakSlot.communicator IS NULL`): fills Quick Speak for every communicator who has never customised their slots.
```json
{
  "success": true, "message": "Default Quick Speak slots retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "max_slots": 6,
    "version": 1765100000000,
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
Always 6 entries. A deleted or inactive default reference is shown as `empty` (the app gets `empty` too). Users' copies are not shown here; for the app a deleted or inactive copy falls back to this default (§5.16, S5). `version` is unix milliseconds, as §5.16 (S2).

#### 6.3.5 PUT `admin/quick-speak-slots/defaults/<slot>/` (S-28)
Body as §5.17 (`item_id` / `quick_speak_id` / `clear`); the reference must be a **default** row (`user IS NULL`, active, not deleted), else 400 `VALIDATION_ERROR` (`errors.item_id` / `errors.quick_speak_id`, for example `["Item must be a default (system) item that is not deleted."]`). Slot outside 1..6 → 400 (`errors.slot`). 200: `message` "Default Quick Speak slot updated successfully", `data` = the §6.3.4 body. Unchanged PUT → 200, no push.
Side effect: coalesced silent push (§9.6, scope `quick_speak_slots`, no `communicator_id`) to all users; only non-customised communicators are affected on refetch.

---

## 7. activity — `/api/activity/`

Files: `server/apps/activity/urls.py`, `views.py`, `serializers.py`. Auth `user`. Envelope **A\***. Consumer **MOB?**

Objects: **ActivityListSerializer** `{id, activity_name, datetime, image_icon, status}`; **ActivitySerializer** `{id, user, user_name, activity_name, datetime, image_icon, status, created_at, updated_at}`. `status` ∈ `done | hold | in_progress`.

| Method | Path | Request | Success | Errors |
|---|---|---|---|---|
| GET | `activities/` | query `status`, `date_from`, `date_to` (ISO), `limit` (50), `communicator_id` (caregiver) | `data: [ActivityListSerializer]` ordered `-datetime` | 400 "You are not connected to this communicator" |
| POST | `activities/create/` | `activity_name`, `datetime` (default now), `status` (default `in_progress`), `image_icon` (file; Pro only), `communicator_id` (caregiver) | 201 `data: ActivitySerializer` | 403 "Custom image uploads are only available for ChatterBee Pro users."; 400 invalid / not connected; 404 communicator |
| GET | `activities/<pk>/` | — | `data: ActivitySerializer` | 404 "Activity not found" |
| PUT | `activities/<pk>/update/` | partial ActivitySerializer fields | `data: ActivitySerializer` | 400, 404 |
| DELETE | `activities/<pk>/delete/` | — | **204** with body "Activity deleted successfully" | 404 |
| GET | `activities/stats/` | `days` (30), `communicator_id` | `data: {"total_activities": 5, "date_range": {"from": "…", "to": "…"}, "recent_activities": [ActivityListSerializer…]}` | 400; non-int `days` → bare 500 |

Example create response:
```json
{"success": true, "message": "Activity created successfully", "timestamp": "…", "status_code": 201, "data": {"id": 88, "user": 57, "user_name": "Alex Kim", "activity_name": "Brush teeth", "datetime": "2026-12-06T19:00:00Z", "image_icon": null, "status": "in_progress", "created_at": "…", "updated_at": "…"}}
```

---

## 8. subscription — `/api/subscription/`

Files: `server/apps/subscription/urls.py`, `revenuecat_views.py`. Consumer **MOB?** (webhook: RevenueCat).

### 8.1 GET `revenuecat/plans/` — `anon`, Envelope A
```json
{
  "success": true, "message": "Plans retrieved successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "plans": [
      {"id": 2, "name": "ChatterBee Pro (Monthly)", "plan_type": "monthly", "price": "2.99", "currency": "USD", "interval": "month", "trial_period_days": 7, "revenuecat_entitlement_id": "ChaterBee_Pro", "revenuecat_product_id_android": "chatterbee_monthly_sub:monthly", "revenuecat_product_id_ios": "chatterbee_monthly_sub:monthly"}
    ],
    "total_plans": 1
  }
}
```
(`max_profiles` and `is_active` are not returned.)

### 8.2 POST | PUT `revenuecat/link-user/` — `user`, Envelope A (K-S4)
Request:
```json
{"revenuecat_user_id": "$RCAnonymousID:abc", "has_active_subscription": true, "status": "active", "active_entitlements": ["ChaterBee_Pro"], "entitlement_id": "ChaterBee_Pro", "product_id": "chatterbee_monthly_sub:monthly", "expiration_date": "2027-01-06T10:00:00Z", "will_renew": true, "period_type": "normal", "active_subscriptions": ["chatterbee_monthly_sub:monthly"], "first_seen": "2026-12-01T00:00:00Z", "original_app_version": "1.0", "original_transaction_id": "GPA.1234"}
```
Only `revenuecat_user_id` is required (400 otherwise).

Before Batch 1: the client-sent `has_active_subscription` / `status` / `period_type` / `product_id` etc. were written to the subscription, so any user could self-grant Pro (K-S4).

**Implemented in S-04 (Batch 1; request and response shapes unchanged):**
- The client fields `has_active_subscription`, `status`, `active_entitlements`, `entitlement_id`, `product_id`, `expiration_date`, `period_type` are still accepted but do not write `status`, `active_entitlements`, `subscription_plan`, `current_period_*`, `trial_*`, `payment_status` or `last_payment_date`.
- Without server setting `REVENUECAT_API_KEY`: the endpoint only links (stores `revenuecat_user_id`, `revenuecat_original_transaction_id`; claims or folds an anonymous webhook record, see below). Entitlement state comes from the webhook (§8.5). A client-sent "inactive" does not downgrade a stored active subscription.
- With `REVENUECAT_API_KEY`: the server reads `GET https://api.revenuecat.com/v1/subscribers/{revenuecat_user_id}` and derives entitlements, `status` (`trialing` / `active` / `free`), `current_period_end` and plan. If that call fails, stored state is kept and the response is still 200.
- **Id owned by another user → `linked: false` (still HTTP 200).** The claimed `revenuecat_user_id` (trimmed) counts as another user's when any of these is true (`_revenuecat_id_owned_by_other_user`):
  1. another user's `UserSubscription` already stores it as `revenuecat_user_id`;
  2. it is all ASCII digits and differs from the caller's Django `id` (the webhook maps numeric ids to that Django user);
  3. it contains `@` and differs, case-insensitively, from the caller's email (the webhook maps emails to that user).

  Checks 2 and 3 do not check that such a user exists. In this case nothing is stored: the claimed id is not saved, no anonymous record is claimed or folded, the RevenueCat REST API is not called, and the other user's record is untouched. One exception: if the caller has no `UserSubscription` yet, an empty one (status `free`) is created for them, and `created_new` is `true`. The response reports the caller's own stored state. The `message` is **not** changed for this case: it is "New subscription created and linked successfully" when a record was just created, otherwise "User linked and subscription synced successfully". Clients must read `data.linked`.
- **Anonymous webhook record for the claimed id** (`UserSubscription` with this `revenuecat_user_id` and `user` NULL), when the id is not owned by another user:
  - Caller has no record: the anonymous record is claimed (assigned to the caller) and becomes the caller's record (`created_new: false`).
  - Caller already has a record: the anonymous record is **always** folded into the caller's record and then deleted, so the id maps to one row for later webhooks. Its entitlement state (and its `revenuecat_original_transaction_id`, if set) is copied only when the anonymous record is active (`active`/`trialing`) and the caller's is not. When both are active, the caller's state is kept. The delete is conditional (`user IS NULL`), done under row locks in one transaction.
  - Then `revenuecat_user_id` (and `original_transaction_id`, if sent) is stored on the caller's record, and REST-derived state, when available, is applied on top.
- Response `has_active_subscription` and `status` reflect server-side state (`status in ('active', 'trialing')`). Still echoed from the request: `entitlements.entitlement_id`, `subscription_status.will_renew`, `subscription_status.period_type`, `dates.first_seen`, `metadata.*`.
- Example: a client sends `has_active_subscription: true` with no stored subscription → `"status": "free"`, `"has_active_subscription": false`.

Response 200 (caller has an active, webhook-synced subscription):
```json
{
  "success": true, "message": "User linked and subscription synced successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "user_id": 42, "user_email": "carer@example.com", "username": null,
    "revenuecat_user_id": "$RCAnonymousID:abc", "original_transaction_id": "GPA.1234",
    "status": "active", "linked": true, "created_new": false, "has_active_subscription": true,
    "subscription_details": {"plan_name": "ChatterBee Pro (Monthly)", "plan_type": "monthly", "price": "2.99", "interval": "month"},
    "entitlements": {"active_entitlements": ["ChaterBee_Pro"], "entitlement_id": "ChaterBee_Pro"},
    "dates": {"expires_at": "2027-01-06T10:00:00+00:00", "trial_start": null, "trial_end": null, "first_seen": "2026-12-01T00:00:00Z"},
    "subscription_status": {"is_trial": false, "will_renew": true, "period_type": "normal", "payment_status": "paid"},
    "metadata": {"original_app_version": "1.0", "active_subscriptions": ["chatterbee_monthly_sub:monthly"]}
  }
}
```
First link message: "New subscription created and linked successfully".

Example 200 when the id belongs to another user (caller had no record before; message unchanged, read `linked`):
```json
{
  "success": true, "message": "New subscription created and linked successfully", "timestamp": "…", "status_code": 200,
  "data": {
    "user_id": 42, "user_email": "carer@example.com", "username": null,
    "revenuecat_user_id": null, "original_transaction_id": null,
    "status": "free", "linked": false, "created_new": true, "has_active_subscription": false,
    "subscription_details": {"plan_name": null, "plan_type": null, "price": null, "interval": null},
    "entitlements": {"active_entitlements": [], "entitlement_id": "ChaterBee_Pro"},
    "dates": {"expires_at": null, "trial_start": null, "trial_end": null, "first_seen": "2026-12-01T00:00:00Z"},
    "subscription_status": {"is_trial": false, "will_renew": true, "period_type": "normal", "payment_status": "pending"},
    "metadata": {"original_app_version": "1.0", "active_subscriptions": ["chatterbee_monthly_sub:monthly"]}
  }
}
```

**Batch 2 (planned, S-10): ownership check and race fixes.** Request and response shapes are unchanged.

New server setting `REVENUECAT_ENFORCE_OWNERSHIP` (default `False`). Ownership is proven when any of these holds ("the caller" = Django `id` as a string, or `email` case-insensitively):
1. the requested id equals the caller;
2. RevenueCat `subscriber.original_app_user_id` equals the caller;
3. a `subscriber.aliases` entry equals the caller (if present);
4. the caller's own `UserSubscription` already stores the id.

| `REVENUECAT_API_KEY` | `REVENUECAT_ENFORCE_OWNERSHIP` | Behaviour |
|---|---|---|
| empty | any | As S-04 (link plus anonymous-record claim), with a warning log on each call. |
| set | `False` (default, observe mode) | Ownership is evaluated and logged by category only (`requested-id` / `original` / `alias` / `stored-binding` / `not-proven`; no ids or emails). State is applied as in S-04. |
| set | `True` | Not proven → `linked: false` (200, same body as the "owned by another user" example above): no entitlement applied, anonymous record not claimed, caller's binding unchanged. A RevenueCat error on a new binding also returns `linked: false` (fail closed); existing bindings are kept. |

In all modes:
- the RevenueCat HTTP call stays outside the transaction;
- inside it, the caller's `User` row is locked first, then `_revenuecat_id_owned_by_other_user` runs, then the caller's row is created with `get_or_create`.
A concurrent first webhook can no longer cause an IntegrityError or 500.
Do not set enforcement to `True` until SPEC Q13 is answered (S-18 report).

### 8.3 GET `revenuecat/status/` — `user`, Envelope A
With subscription:
```json
{"success": true, "message": "Subscription status retrieved successfully", "timestamp": "…", "status_code": 200, "data": {"is_pro": true, "has_subscription": true, "status": "active", "plan_name": "ChatterBee Pro (Monthly)", "plan_type": "monthly", "expires_at": "2027-01-06T10:00:00+00:00", "active_entitlements": ["ChaterBee_Pro"], "revenuecat_user_id": "$RCAnonymousID:abc", "original_transaction_id": "GPA.1234", "is_trial": false, "trial_end": null, "payment_status": "paid"}}
```
Without: message "No subscription found", `data: {"is_pro": false, "has_subscription": false, "status": "free", "can_make_request": false, "revenuecat_user_id": null, "monthly_prompts_used": 0, "monthly_prompts_limit": 0}` (note: different key set).
**Batch 2 (planned, S-16):**
- The with-subscription `data` adds `canceled_at` (ISO string or `null`); all other keys are unchanged. The no-subscription body is unchanged.
- After a CANCELLATION with a future expiry, `is_pro` stays `true` and `status` stays `active`/`trialing` until `expires_at`:
  ```json
  {"success": true, "message": "Subscription status retrieved successfully", "timestamp": "…", "status_code": 200, "data": {"is_pro": true, "has_subscription": true, "status": "active", "plan_name": "ChatterBee Pro (Monthly)", "plan_type": "monthly", "expires_at": "2027-01-06T10:00:00+00:00", "active_entitlements": ["ChaterBee_Pro"], "revenuecat_user_id": "$RCAnonymousID:abc", "original_transaction_id": "GPA.1234", "is_trial": false, "trial_end": null, "payment_status": "paid", "canceled_at": "2026-12-10T08:00:00+00:00"}}
  ```

### 8.4 POST `revenuecat/setup/plans/` — `staff` (K-S5), Raw
→ 200 `{"message": "ChatterBee plans setup completed!", "plans": [{"plan": "free", "created": false}, {"plan": "pro_monthly", "created": false}, {"plan": "pro_yearly", "created": false}], "total_plans": 3}`; 500 `{"error": "…"}`.
**Implemented in S-05 (Batch 1):** auth `staff` (`IsAdminUser`). Anonymous → 401, non-staff → 403 (`{"detail": …}`). Success body unchanged. Before Batch 1: any authenticated user (`IsAuthenticated`).

### 8.5 POST `webhooks/revenuecat/` — shared-secret `Authorization` header when `REVENUECAT_WEBHOOK_AUTH` is set, otherwise `anon` (K-S3), CSRF-exempt, plain Django view
Request: RevenueCat webhook JSON `{"event": {"type": "INITIAL_PURCHASE", "app_user_id": "42", "product_id": "chatterbee_monthly_sub:monthly", "entitlement_ids": ["ChaterBee_Pro"], "period_type": "NORMAL", "purchased_at_ms": 1765015200000, "expiration_at_ms": 1767693600000, "original_transaction_id": "GPA.1234"}}`.
Response `200` text `OK`; non-POST `405`; invalid JSON `400` text `Error: …`. Handled types: `INITIAL_PURCHASE`, `RENEWAL`, `NON_RENEWING_PURCHASE`, `CANCELLATION`, `EXPIRATION`, `UNCANCELLATION`; others ignored (still 200).
**Implemented in S-03 (Batch 1):** when server setting `REVENUECAT_WEBHOOK_AUTH` is non-empty, the `Authorization` request header must equal it exactly (constant-time compare). Missing or different header → `401` with plain-text body `Unauthorized`, before the body is parsed or any subscription is touched. When the setting is empty (the default), requests are processed unauthenticated, as before Batch 1, and a warning is logged on every request. Ops must set it (and the same value in the RevenueCat dashboard) for the protection to take effect. 405 and 200 `OK` unchanged.
**Batch 2 (planned).** Response codes and bodies are unchanged.

S-16, event semantics:

| Event | Effect |
|---|---|
| `INITIAL_PURCHASE`, `RENEWAL`, `NON_RENEWING_PURCHASE` | As today (active/trialing, entitlements, period), and `canceled_at` is cleared. |
| `CANCELLATION`, `expiration_at_ms` in the future | Sets `canceled_at`; updates `current_period_end` from `expiration_at_ms`. **Keeps** `status` and `active_entitlements`, so the user stays Pro until expiry. |
| `CANCELLATION`, `expiration_at_ms` now or in the past (refund) | Same as `EXPIRATION`. |
| `EXPIRATION` | Unchanged: `status = canceled`, entitlements cleared. |
| `UNCANCELLATION` | `status = active`, `canceled_at` cleared. Entitlements are replaced only when `entitlement_ids` is non-empty. |

S-09: the handler logs only the event type, never the payload, `app_user_id` or emails.

---

## 9. notification — `/api/notification/` (app folder `notificaiton`)

Files: `server/apps/notificaiton/urls.py`, `views.py`, `serializers.py`.

### 9.1 Inbox (DRF router `list`) — `user`, Envelope A, Consumer **MOB?**
Object **NotificationSerializer**: `{id, title, message, notification_type, is_read, data, sent_at, created_at}`; `notification_type` ∈ `push|in_app|email|sms`.

| Method | Path | Notes |
|---|---|---|
| GET | `/api/notification/` | DRF router root (links). Raw. |
| GET | `list/` | Own notifications, newest first, **unpaginated**: `data: [NotificationSerializer]`. |
| POST | `list/` | DRF default create (creates a row with `user=NULL`); Raw DRF 201. No known use. |
| GET | `list/<id>/` | Raw DRF object. |
| PUT/PATCH | `list/<id>/` | Raw DRF object (writable: `title`, `message`, `notification_type`, `is_read`, `data`). |
| DELETE | `list/<id>/` | 204 empty. |
| GET | `list/unread_count/` | `data: {"unread_count": 3}` |
| POST | `list/mark_all_read/` | `data: {"updated_count": 3}` |
| POST | `list/<id>/mark_read/` | `data: {"notification_id": 17}` |
| DELETE | `list/clear_all/` | `data: {"deleted_count": 12}` |

Example `GET list/`:
```json
{"success": true, "message": "Success", "timestamp": "…", "status_code": 200, "data": [{"id": 17, "title": "Alex said something", "message": "\"Apple\"", "notification_type": "in_app", "is_read": false, "data": {"word": "Apple", "content_type": "item", "content_id": "101", "communicator_id": 57, "communicator_name": "Alex", "event": "content_spoken"}, "sent_at": "2026-12-06T10:15:31Z", "created_at": "2026-12-06T10:15:30Z"}]}
```

### 9.2 FCM tokens (router `fcm-tokens`) — Envelope A, Consumer **MOB?**
| Method | Path | Auth | Notes |
|---|---|---|---|
| POST | `fcm-tokens/` | `anon` (K-S12) | `{"token": "fcm-token-string", "device_type": "ios" \| "android"}` → **201** `data: {"id": 4, "token": "…", "device_type": "ios", "is_active": true, "created_at": "…"}`, message "FCM token registered successfully". Upserts by token; binds to caller if authenticated. 400 "token is required" / "Device type must be 'ios' or 'android'". |
| GET | `fcm-tokens/` | `user` | Raw DRF list of own tokens. |
| GET/PUT/PATCH/DELETE | `fcm-tokens/<id>/` | `user` | Raw DRF / 204. |

### 9.3 Preferences — `user`, Envelope A, Consumer **MOB?**
GET/PUT/PATCH `preferences/` (PUT is partial). Body/Response `data`:
```json
{"push_enabled": true, "email_enabled": false, "sms_enabled": false, "in_app_enabled": true, "button_alerts": true, "sentence_alerts": true, "schedule_alerts": true}
```

### 9.4 Other user-facing
| Method | Path | Auth | Request / Response | Consumer |
|---|---|---|---|---|
| POST | `send/` | `staff` (K-S7) | `{"user_ids": [42], "title": "Hi", "message": "…", "notification_types": ["push", "in_app"], "data": {}}` → Envelope A 200 message "Notifications sent to 1 users" | — |
| GET | `users/?search=` | `user` (K-S8) | Raw `{"users": [{"id", "email", "name", "display_name"}], "total": n}`; scoped for non-staff (below) | — |

**Implemented in S-05 / S-06 (Batch 1):**
- `send/` (S-05): auth `staff` (`IsAdminUser`). Anonymous → 401, non-staff → 403 (Envelope A, `NOT_AUTHENTICATED` / `PERMISSION_DENIED`). Request and success body unchanged. Before Batch 1: any authenticated user.
- `users/` (S-06): auth `user` (`IsAuthenticated`); anonymous → 401 (DRF `{"detail": …}`). Before Batch 1: anonymous, and every call returned 500 (K-B8). Staff see all active, unblocked users. Non-staff see only themselves plus users they share an active `ProfileConnection` with (either direction); `total` counts that scoped set. K-B8 fixed (uses `profile.full_name`; no 500). Response keys unchanged. Per user: `name` is the trimmed `profile.full_name`, or `"No Name"` when empty; `display_name` is `"<full_name> (<email>)"`, or just the email when the user has no name:
  ```json
  {"users": [{"id": 42, "email": "carer@example.com", "name": "Sam Lee", "display_name": "Sam Lee (carer@example.com)"}, {"id": 57, "email": "alex@example.com", "name": "No Name", "display_name": "alex@example.com"}], "total": 2}
  ```

### 9.5 Admin (function views, Raw bodies, `staff`) — Consumer **—** (admin panel uses mock data, K-A8; Batch 2 (planned): **AP** via A-11 / A-12, see §9.5.1)
| Method | Path | Request | Response |
|---|---|---|---|
| POST | `admin/send-immediate/` | `{"title"*, "message"*, "recipient_type": "all" \| "specific", "user_ids": [..], "notification_types": ["push"], "data": {}}` | 200 `{"message": "Notification sent to 12 users", "sent_count": 12, "total_users": 12}`; 400 `{"error": "title and message are required"}` / `user_ids required…` / `No active users found`; 500 `{"error": "…"}` |
| POST | `admin/schedule/` | `{"title", "message", "scheduled_at": "2026-12-25T10:30:00Z", "notification_types": ["push"], "recipient_type": "all" \| "specific", "user_ids": [..], "data": {}}` (all except data/user_ids required) | 201 `{"message": "Notification scheduled successfully", "scheduled_notification": {"id": 3, "title": "…", "scheduled_at": "…", "recipient_type": "all", "target_count": 1500, "status": "pending"}}`; 400 `{"error": "…"}` |
| DELETE | `admin/scheduled/<notification_id>/cancel/` | — | 200 `{"message": "Scheduled notification \"…\" has been cancelled"}`; 400 not pending; 404 |
| DELETE | `delete/<notification_id>/` | — | 200 `{"message": "Scheduled notification \"…\" has been deleted successfully"}` or `Immediate notification …`; 404 `{"error": "Notification not found"}`. Looks in ScheduledNotification first, then Notification (ids can collide). |
| DELETE | `bulk-delete/` | `{"notification_ids": [1, 2]}` | 200 `{"message": "2 notifications have been deleted successfully"}`; 400 |
| GET | `admin-notifications/unified/` | `search`, `status`, `notification_type`, `date_from`, `date_to`, `created_by`, `page`, `per_page` (20) | `{"notifications": [{"id": "scheduled_3", "original_id": 3, "type": "scheduled", "title", "message", "notification_types", "status", "recipient_type", "target_count", "sent_count", "failed_count", "scheduled_at", "sent_at", "created_at", "created_by": {"id", "email", "name"}, "is_due", "data"}, {"id": "immediate_99", "type": "immediate", "recipient": {"id", "email"}, …}], "pagination": {"current_page", "per_page", "total", "total_pages", "has_next", "has_prev"}, "stats": {"total", "scheduled", "immediate", "by_status": {"pending", "sent", "failed", "cancelled"}, "due_scheduled"}, "filters_applied": {…}}` |
| GET | `admin-notifications/stats/` | — | `{"total_notifications", "scheduled": {"total", "pending", "sent", "failed", "cancelled", "due"}, "immediate": {"total", "sent"}, "by_notification_type": {"push", "email", "in_app"}, "recent_activity": {"scheduled_last_week", "immediate_last_week"}, "overall_status": {"pending", "sent", "failed", "cancelled"}}` |
| GET | `admin-notifications/creators/` | — | `{"creators": [{"id": 1, "email": "admin@…", "name": "…", "notification_count": 4}], "total": 1}` |

#### 9.5.1 Batch 2 (planned, S-14 / S-15; consumed by A-11 / A-12)
Paths, methods, auth (`staff`) and Raw bodies are unchanged; every change is additive. Errors stay `{"error": "…"}`.

**`POST admin/send-immediate/`** (A-12):
- Request: as today, plus `recipient_type` `caregivers` and `communicators` (by `profile.role`, active users only). `data`, when present, must be a JSON object without reserved keys (400 otherwise, see below; the non-object check is S-26).
- The view creates a `ScheduledNotification` campaign (`is_immediate: true`, `scheduled_at` = now, `created_by` = the admin) and enqueues the Celery fan-out. It no longer sends in the request.
- Response 200 keeps `message`, `sent_count` (0 while queued) and `total_users` (number of target users), and adds `queued` and `notification_id`:
  ```json
  {"message": "Notification queued for 12 users", "sent_count": 0, "total_users": 12, "queued": true, "notification_id": 41}
  ```
  `queued: false` means the broker was unreachable: the campaign stays `pending` and beat sends it within about a minute. The `message` text may change; clients must not parse it.

**`POST admin/schedule/`** (A-12): request accepts `recipient_type` `caregivers` and `communicators`. `data`, when present, must be a JSON object without reserved keys (400 otherwise, see below; the non-object check is S-26). Response unchanged.

**Both endpoints, reserved `data` keys:** these keys are rejected with 400, because they belong to voice notifications: `event`, `word`, `sentence`, `communicator_id`, `communicator_name`, `content_type`, `content_id`.
```json
{"error": "data contains reserved keys: event, word"}
```

**Both endpoints, `data` must be an object (S-26, planned):** when `data` is present and is not a JSON object (for example a list or a string), the request is rejected with 400 in the same raw shape. Before S-26 such a request was accepted and every per-user push then failed at send time.
```json
{"error": "data must be an object"}
```

**Fan-out (S-14, beat and send-immediate):**
- one inbox `Notification` row per user (type `in_app` when requested), linked to the campaign (`scheduled_notification`);
- push via the existing push task (`server/apps/notificaiton/tasks.py:177`). The push data is the stored `data` as-is (every key and value converted to a string) when it is non-empty; `"type": "notification"` is added only when `data` is empty. The admin panel (A-12) sends no `data`, so admin pushes carry `{"type": "notification"}` today;
- user preferences and the 2.5 s dedup apply;
- campaign `status`: `pending` → `processing` → `sent` / `failed`;
- `sent_count` = users who got an inbox row; `failed_count` = errors (users skipped by preferences or dedup are not counted as failed).

**`GET admin-notifications/unified/`** (A-11), response keys unchanged:
- `is_immediate` campaigns are listed once with `"type": "immediate"`, `"id": "scheduled_<id>"`, `"original_id": <campaign id>`, real `target_count` / `sent_count` / `failed_count` and the real `created_by`.
- Legacy per-recipient immediate rows (`"id": "immediate_<id>"`) are still listed as today, and the `created_by` filter now applies to them too.
- Cancel applies only to `"type": "scheduled"` rows with `status: "pending"` (via `admin/scheduled/<original_id>/cancel/`).
Example campaign row:
```json
{"id": "scheduled_41", "original_id": 41, "type": "immediate", "title": "Maintenance tonight", "message": "The app will be offline 22:00-22:30 UTC.", "notification_types": ["push", "in_app"], "status": "sent", "recipient_type": "caregivers", "target_count": 610, "sent_count": 604, "failed_count": 0, "scheduled_at": "2026-12-06T10:15:30Z", "sent_at": "2026-12-06T10:15:42Z", "created_at": "2026-12-06T10:15:30Z", "created_by": {"id": 1, "email": "admin@chatterbeeapp.com", "name": "Admin"}, "is_due": false, "data": {}}
```

**`GET admin-notifications/stats/`** (A-11): keys unchanged. `immediate.*` counts only admin campaigns, plus legacy rows whose `created_by` is staff. Voice notifications (content/sentence pressed), activity, invitation and profile notifications are no longer counted.

**`DELETE admin/scheduled/<id>/cancel/`** (A-11): unchanged.

**`DELETE delete/<id>/` and `bulk-delete/`**: unchanged, and **not used by the admin panel** (they remove inbox rows and mix id spaces; SPEC §3.8 risk 8).

**`GET users/?search=`** (§9.4): consumed by A-12 for the "specific users" picker (staff see all active users).

### 9.6 Batch 3, not live yet: silent sync push `board_updated` (S-24) — FCM data-only, Consumer **MOB** (new builds)
Not an HTTP endpoint: a Celery task `send_board_sync_push(user_ids, data)` (`server/apps/notificaiton/tasks.py`, planned) called through the helper `notify_board_updated(scope, communicator_id=None, version=None, user_ids=None)` (`server/apps/notificaiton/services/sync_push.py`, planned). It is separate from `send_push_notification` and from `NotificationService`: **no `Notification` inbox row, no `notification` block, never spoken, never counted in the admin notification history or stats.**

Payloads (FCM data values are always strings):
```json
{"data": {"type": "board_updated", "scope": "quick_speak_slots", "communicator_id": "57", "version": "1765102530123"}}
{"data": {"type": "board_updated", "scope": "boards", "version": "8"}}
{"data": {"type": "board_updated", "scope": "quick_speak_slots", "version": "1765103000000"}}
```
| Key | Meaning |
|---|---|
| `type` | always `board_updated` (a second data-push type next to `{"type": "notification"}`, §9.5.1). |
| `scope` | `boards` → refetch §5.14 with `If-None-Match`; `quick_speak_slots` → refetch §5.16. |
| `version` | `boards`: the new `config_version` = SUM of the versions of all boards (B1, §5.14). `quick_speak_slots`: the new slot `version` in unix **milliseconds** (S2, §5.16, §6.3.4). Ignore the push when it is not newer than the cache. |
| `communicator_id` | **optional**: present only for a per-communicator Quick Speak edit (§5.17). Board edits (§6.3.3) and default-template edits (§6.3.5) are broadcasts without it. |

Delivery:
- Message: `MulticastMessage(data=…, android=AndroidConfig(priority='high'), apns=APNSConfig(headers={'apns-push-type': 'background', 'apns-priority': '5'}, payload=APNSPayload(aps=Aps(content_available=True))))`, chunks of 500 tokens via `send_each_for_multicast`; token selection and failed-token handling as `send_push_notification`. Users with `UserNotificationPreference.push_enabled=False` are skipped.
- Per-communicator pushes (§5.17) go out immediately to the communicator plus all active connected caregivers. Broadcasts (`user_ids=None`, every active unblocked non-deleted user) are **coalesced**: at most one push per `scope` every `BOARD_SYNC_PUSH_DELAY_SECONDS` (default 60), carrying the newest version. Devices may therefore see a board change up to about a minute after a staff edit.
- Mobile: builds that ignore unknown data pushes are unaffected. Confirm with the mobile developer that live builds do not display or speak arbitrary data pushes (SPEC Q14 sibling) before the first staff board edit in production (X-09).

---

## 10. settings — `/api/settings/` (app folder `setting`)

Files: `server/apps/setting/urls.py`, `views.py`, `serializers.py`. Envelope **C**. Object **AppSettingsSerializer**: `{id, settings_type, translations: {"<lang>": {"title", "content"}}, created_at, updated_at}`; `settings_type` ∈ `privacy|terms|about_us|faq`.

| Method | Path | Auth | Request | Response | Consumer |
|---|---|---|---|---|---|
| GET | `` (`/api/settings/`) | anon | `lang` | `data: [AppSettingsSerializer]` (only rows that have a translation in `lang`) | MOB? |
| GET | `guide/` | anon | — | HTML page | — |
| GET | `terms/`, `terms-and-conditions/`, `terms-of-service/` | anon | `lang` | `data: AppSettingsSerializer`; 404 "Terms and Conditions not found" | **AP** (`terms-and-conditions/`), MOB? |
| POST/PUT | same 3 paths | staff (K-S6) | `{"lang": "en", "title": "Terms", "content": "<p>…</p>"}` | 200 "Setting updated successfully" `data: AppSettingsSerializer` | **AP** (PUT `terms-and-conditions/`) |
| GET | `privacy/`, `privacy-policy/` | anon | `lang` | as terms | **AP** (`privacy-policy/`), MOB? |
| POST/PUT | `privacy/`, `privacy-policy/` | staff (K-S6) | as terms | as terms | **AP** (PUT `privacy-policy/`) |
| GET | `about/`, `about-us/` | anon | `lang` | as terms | **AP** (`about-us/`), MOB? |
| POST/PUT | `about/`, `about-us/` | staff (K-S6) | as terms | as terms | **AP** (PUT `about-us/`) |
| GET | `support/` | anon | — | `data: {"title": "Need Help? We're Here for You.", "description": "…", "support_email": "support@chatterbeeapp.com"}` | MOB? |
| GET | `faq/` | anon | `lang` | `data: [AppSettingsSerializer]`; **404** "No FAQs found" when empty | **AP**, MOB? |
| POST | `faq/` | staff (K-S6) | `{"lang": "en", "title"*, "content"*}` | 201 "FAQ created successfully" | **AP** |
| GET | `faq/<faq_id>/` | user | `lang` | `data: AppSettingsSerializer`; 404 | — |
| PUT | `faq/<faq_id>/` | staff (K-S6) | `{"lang", "title", "content"}` (blank fields keep old value) | 200 "FAQ updated successfully" | **AP** |
| DELETE | `faq/<faq_id>/` | staff (K-S6) | — | 200 `{"success": true, "message": "FAQ deleted successfully", "data": null}` | **AP** |
| PUT/POST | `update/<settings_type>/` | staff (K-S6) | `{"lang", "title", "content"}`; type aliases `privacy-policy`, `privacy_policy`, `terms-and-conditions`, `terms_and_conditions`, `terms-of-service`, `about-us`, `about_us`, … | 200 "Setting updated successfully" | — (listed in `api.js` but unused) |

Example `GET /api/settings/privacy-policy/?lang=en`:
```json
{"success": true, "message": "Privacy Policy retrieved successfully", "data": {"id": 2, "settings_type": "privacy", "translations": {"en": {"title": "Privacy Policy", "content": "<p>…</p>"}}, "created_at": "2026-03-03T18:52:00Z", "updated_at": "2026-11-01T09:00:00Z"}}
```
Errors on unexpected exceptions: 500 `{"success": false, "message": "An error occurred: <exception text>", "data": null}`.

**Implemented in S-05 (Batch 1):** all write methods are `staff` (`IsAdminUser`); anonymous → 401, non-staff → 403 (`{"detail": …}`); success bodies unchanged.

| Method(s) | Path | Auth before Batch 1 | Auth now (S-05) |
|---|---|---|---|
| POST, PUT | `terms/`, `terms-and-conditions/`, `terms-of-service/` | anon | staff |
| POST, PUT | `privacy/`, `privacy-policy/` | anon | staff |
| POST, PUT | `about/`, `about-us/` | anon | staff |
| POST | `faq/` | anon | staff |
| PUT, DELETE | `faq/<faq_id>/` | user | staff |
| PUT, POST | `update/<settings_type>/` | user | staff |

Unchanged: GET on `terms*`, `privacy*`, `about*`, `faq/` is anon; GET `faq/<faq_id>/` is user; `/api/settings/`, `support/`, `guide/` are anon. The admin panel sends a staff Bearer token on these writes.

---

## 11. Admin panel ↔ backend cross-reference

Source: `admin-panel/src/components/lib/api.js` (+ hard-coded URLs in `adminStatsApi.js`, `userStatsApiClient.js`).

| `api.js` key | URL | Backend | Used by live UI | Notes |
|---|---|---|---|---|
| AUTH.LOGIN | `/api/auth/login/` | ✔ | ✔ | No staff check client-side (K-A4). |
| AUTH.SEND_OTP | `/api/auth/resend-otp/` | ✔ | ✔ forgot-password | Sends `purpose: "password_reset"`. |
| AUTH.VERIFY_OTP | `/api/auth/password/reset-verify-otp/` | ✔ | ✔ | |
| AUTH.RESET_PASSWORD | `/api/auth/password/reset-confirm/` | ✔ | ✔ | |
| AUTH.CHANGE_PASSWORD | `/api/auth/password/change/` | ✔ | ✔ profile | `apiClient.changePassword` sends `new_password2` (correct); `userProfileApiClient.changePassword` sends `confirm_password` (wrong, unused). |
| AUTH.VERIFY_EMAIL | `/api/auth/verify-email/` | ✔ | ✘ | Helper omits `otp` (K-D13). |
| AUTH.RESET_PASSWORD_REQUEST | `/api/auth/password/reset-request/` | ✔ | ✘ | |
| AUTH.LOGOUT | `/api/auth/logout/` | ✔ | ✔ | Missing `refresh` → 400 (K-A1). |
| USER_MANAGEMENT.* | `/api/dashboard/admin/users/…` | ✔ | ✔ | List only page 1 (K-A2); restore unreachable (K-A3). Expects Envelope B; reads `data.users`, detail `data.profile.*`. |
| DASHBOARD.GET_ADMIN_STATS | `/api/dashboard/admin/dashboard/stats/` | ✔ | ✔ | Reads `user_growth_data`, `active_subscriptions`, `total_revenue`, `active_users`, `caregivers`. |
| DASHBOARD.GET_USER_STATS | `/api/dashboard/admin/users/stats/` | ✔ | ✔ | Reads `recent_users`. |
| SUBSCRIPTION.GET_ALL_SUBSCRIPTIONS | `/api/dashboard/admin/subscriptions/` | ✔ | ✔ | Page 1 only. |
| SUBSCRIPTION.GET_SUBSCRIPTION_DETAILS | `/api/dashboard/admin/subscriptions/<id>/` | **✘ missing** | ✘ | K-D11. |
| USER_PROFILE.GET / UPDATE | `/api/auth/profile/` | ✔ | ✔ | Sends `phone` (ignored). |
| CATEGORIES.* | `/api/dashboard/admin/categories/…` | ✔ | ✔ (GET single unused) | Reads `data.categories`, `total_count`, `total_pages`, `page`, `page_size`, `translations[lang].name/speak`, `sub_categories_count`. |
| SUB_CATEGORIES.GET_ALL | `/api/dashboard/admin/subcategories` (no trailing slash) | ✔ via 301 | ✔ | K-D11. |
| SUB_CATEGORIES.GET_BY_PARENT / GET_SINGLE | | ✔ | ✘ (dead UI only) | |
| SUB_CATEGORIES.CREATE / UPDATE / DELETE | | ✔ | ✔ | |
| CATEGORY_ITEMS.GET_ALL | `/api/dashboard/admin/items/` | ✔ | ✔ | |
| CATEGORY_ITEMS.GET_BY_SUB_CATEGORY / GET_SINGLE | | ✔ | ✘ | |
| CATEGORY_ITEMS.CREATE / UPDATE / DELETE | | ✔ | ✔ | Sends unused `speak_as` (K-A6). |
| QUICK_SPEAKS.* | `/api/dashboard/admin/quickspeaks/…` | ✔ | ✔ (GET single unused) | Expects top-level `word`/`speak` — **not provided** (K-A5). |
| EVENTS.* | `/api/shopadmin/admin/events/…` | **✘ missing** | ✘ | Leftover from another project. |
| LEGAL.* | `/api/core/settings/…` | **✘ missing** | ✘ | Leftover. |
| SETTINGS.GET_ALL / UPDATE | `/api/settings/`, `/api/settings/update/<type>/` | ✔ | ✘ | |
| SETTINGS.PRIVACY_POLICY / TERMS_AND_CONDITIONS / ABOUT_US | GET + PUT | ✔ | ✔ | PUT sends `title: ""` (K-A7). |
| FAQ.* | `/api/settings/faq/…` | ✔ | ✔ | GET returns 404 when no FAQs exist (UI handles as error). |

Backend endpoints that exist for admins but have **no admin-panel consumer**: all `/api/notification/admin*`, `delete/`, `bulk-delete/`; `/api/dashboard/admin/*/translations/`.

### 11.1 Batch 2 (planned) cross-reference changes

| `api.js` key / client | Change | Task |
|---|---|---|
| `API_BASE_URL` | `process.env.NEXT_PUBLIC_API_BASE_URL` with fallback `https://api.chatterbeeapp.com` (trailing `/` stripped). | A-02 |
| `SUBSCRIPTION.GET_SUBSCRIPTION_DETAILS`, `EVENTS.*`, `LEGAL.*`, `subscriptionApiClient.getSubscriptionById` | Removed (no backend). | A-02 |
| `SUB_CATEGORIES.GET_ALL` | Trailing `/` added. | A-02 |
| `AUTH.VERIFY_EMAIL` helper (`apiClient.verifyEmail`), `userProfileApiClient.changePassword` | Removed (unused, wrong payloads). The `AUTH.VERIFY_EMAIL` key may stay if unused elsewhere. | A-03 |
| `AUTH.LOGIN` | Sends `source: "admin"` in the JSON body (decision 2026-12-06: body field instead of the `X-Client-Type` header, no CORS change needed; see §3.4); refuses non-staff (`user.is_staff`); stores `token` and `refresh_token`. | A-04 |
| `AUTH.LOGOUT` | Sends `{"refresh": "<refresh_token>"}`. | A-04 |
| All fetch-based clients | 401 → shared `handleUnauthorized()` (clear cookies, redirect to `/`). | A-05 |
| `USER_MANAGEMENT.*` | Server-side `page` / `page_size` / `search` (A-06); `include_deleted` on list and detail (A-10). | A-06, A-10 |
| `SUBSCRIPTION.GET_ALL_SUBSCRIPTIONS` | Server-side pagination; stat cards from `DASHBOARD.GET_USER_STATS`. | A-07 |
| `QUICK_SPEAKS.*` | Reads `translations[lang]`; sends `lang`, `buddy_mode`. | A-08 |
| `SETTINGS.PRIVACY_POLICY / TERMS_AND_CONDITIONS / ABOUT_US` (PUT) | Sends the loaded title (or the tab default) and `lang: "en"`, never `""`. | A-09 |
| new `NOTIFICATIONS.*` (`notificationApiClient.js`) | `GET /api/notification/admin-notifications/unified/`, `GET …/admin-notifications/stats/`, `DELETE …/admin/scheduled/<id>/cancel/`, `POST …/admin/send-immediate/`, `POST …/admin/schedule/`, `GET …/users/?search=`. Not consumed: `delete/`, `bulk-delete/`, `admin-notifications/creators/` (optional for the creator filter). | A-11, A-12 |

### 11.2 Batch 3 (not live yet) cross-reference additions

| `api.js` key | URL | Contract | Task |
|---|---|---|---|
| new `CORE_BOARDS.LIST` (`coreBoardsApiClient.js`) | `GET /api/dashboard/admin/boards/` | §6.3.1 | A-13 |
| new `CORE_BOARDS.DETAIL(key)` | `GET /api/dashboard/admin/boards/<key>/` | §6.3.2 | A-13 |
| new `CORE_BOARDS.UPDATE_SLOT(key, slot)` | `PUT /api/dashboard/admin/boards/<key>/slots/<slot>/` | §6.3.3 | A-13, A-15 |
| `CATEGORY_ITEMS.GET_ALL` (+ `search`, `page_size`, `lang`) | `GET /api/dashboard/admin/items/?search=` (existing) | §6.1 | A-13, A-14 (word picker) |
| `CATEGORIES.GET_ALL_ROOT_CATEGORIES`, `SUB_CATEGORIES.GET_ALL` (+ `category_id`) | existing | §6.1 | A-15 (category picker) |
| new `QUICK_SPEAKS.DEFAULT_SLOTS` (`quickSpeakApiClient.js`) | `GET /api/dashboard/admin/quick-speak-slots/defaults/` | §6.3.4 | A-14 |
| new `QUICK_SPEAKS.UPDATE_DEFAULT_SLOT(slot)` | `PUT /api/dashboard/admin/quick-speak-slots/defaults/<slot>/` | §6.3.5 | A-14 |

New sidebar entry "Core Boards" → `/admin/core-boards` (A-13).

---

## 12. Backward-compatibility notes (mobile)

- Every endpoint tagged **MOB?** must keep its path, method, request field names, response envelope and field names. Duplicated keys (`quick_speaks` + `quickspeaks`, `items_count`, alias routes like `terms/` + `terms-and-conditions/` + `terms-of-service/`, `content/<id>/` + `customization/user/<id>/`) exist for client compatibility and must not be removed.
- Changing envelope behaviour for error paths (e.g. fixing K-B10 so auth errors become Envelope A) changes the error body shape the mobile app sees; treat as potentially breaking and confirm with the mobile team.
- Security fixes that add required inputs (K-S1 provider token, K-S3 webhook secret, K-S4 server-side receipt validation) need either an additive/optional field with a grace period or a coordinated mobile release. Batch 1 took the additive route: the provider token is optional until `SOCIAL_AUTH_REQUIRE_TOKEN=True`, and the webhook secret is enforced only once `REVENUECAT_WEBHOOK_AUTH` is set (see §12.1).

### 12.1 Batch 1 security fixes (approved and implemented) — mobile impact
| Task | Endpoint | Shape change | Behaviour change the mobile app can see |
|---|---|---|---|
| S-01 | `create_bulk_users/` | none | Not used by the mobile app. 404 in production. |
| S-02 | `POST /api/auth/social-auth/` | Additive: optional `id_token` / `access_token`. Success body unchanged. | (1) Inactive users (for example unverified email sign-ups), blocked and soft-deleted users get 403 instead of being re-activated / logged in. (2) Tokenless requests for staff/superuser accounts get 403 in every mode. (3) Turning on `SOCIAL_AUTH_REQUIRE_TOKEN` breaks every build that sends no token: switch it on only after all live builds send tokens. (4) Requests without `name` no longer 500. |
| S-03 | `webhooks/revenuecat/` | none | Not called by the mobile app. Ops: set the same value in the RevenueCat dashboard "Authorization header" before setting `REVENUECAT_WEBHOOK_AUTH`. |
| S-04 | `revenuecat/link-user/` | none (same path, method, request fields, response keys) | Pro appears only after the webhook has arrived, or immediately when `REVENUECAT_API_KEY` is set. Before deploying, confirm the production webhook delivers (S-03) or set `REVENUECAT_API_KEY`, or paying users see "free" until the next webhook event. |
| S-05 | `revenuecat/setup/plans/`, settings writes, `notification/send/` | none | New 401/403 on write methods only; the mobile app is presumed to only read these. |
| S-06 | `notification/users/`, `content/pressed/`, `sentence/pressed/` | none | `users/` needs a JWT and is scoped for non-staff. Pressed endpoints return 403 for a `communicator_id` the caller is not connected to (this used to succeed, or silently fall back to the caller for a non-existent id). Verify with the mobile team (SPEC Q1). |

### 12.2 Batch 2 (planned) — mobile impact
All Batch 2 changes are additive. No path, method, request field or existing response key is renamed or removed.

| Task | Endpoint | Shape change | Behaviour change the mobile app can see |
|---|---|---|---|
| S-07 | — | none | None (settings loading and logging only). |
| S-08 | `admin/users/`, `admin/users/<id>/` | Additive query param | None (staff only). |
| S-09 | webhook, notification internals | none | None. |
| S-10 | `revenuecat/link-user/` | none | None with defaults (observe mode). With `REVENUECAT_ENFORCE_OWNERSHIP=True`, an id not proven to belong to the caller gets `linked: false`: do not enable until Q13 is answered. The first link no longer risks a 500 under a concurrent webhook. |
| S-11 | `resend-otp/`; `content/create-item/` (image), `content/upload-custom-image/` | 403 body adds `data` (paywall) | 500 becomes 400 (resend-otp: blocked / already verified) and 403 (paywall). |
| S-12 | `profile/update/`, `profile/verify-email-change/` | none | The email change works: the OTP goes to the new address and the email changes only after verification. Requests that resend the current email in a different case no longer 500. |
| S-13 | `verify-email/`, `password/reset-verify-otp/`, `password/reset-confirm/`, `profile/verify-email-change/` | none (same 400 `otp` error) | After 5 wrong codes, even the correct code is refused for 15 minutes and a new code must be requested. |
| S-14 | scheduled notifications (beat) | none | One inbox row per user instead of one per channel (lower unread counts). Voice pushes (`content/pressed/`, `sentence/pressed/`) are unchanged. New recipient types reach only users of that role. |
| S-15 | admin notification endpoints | Additive response keys (staff only) | Broadcast pushes arrive asynchronously, with data `{"type": "notification"}`. How the app handles them is SPEC **Q14**; answer it before the first real broadcast. |
| S-16 | `revenuecat/status/`; `is_pro` in every response that exposes it | Additive `canceled_at` | After cancelling, `is_pro` stays `true` until the paid period ends (Q5, requested). |
| S-17 | `connections/switch/` | Denial status 400 → 403 (same envelope and message); switched JWTs carry an extra claim `acting_caregiver_id` | Communicator → caregiver switching is refused. Caregiver → communicator → back works as before. One-time: a caregiver switched into a communicator at deploy time must log in again to get back. |
| S-18 | — | none | None (read-only command). |
| A-01..A-12, X-04..X-07 | admin panel only | none | None. |

### 12.3 Batch 3 (approved 2026-12-07, not live yet) — mobile impact
Everything in Batch 3 is additive: new routes, new tables, one new data-push type. No existing path, method, request field, response key or envelope changes. `categories/` keeps `quick_speaks` / `quickspeaks` for older builds. New builds follow `docs/proposals/mobile-integration-batch3.md` v0.7.

| Task | Endpoint | Shape change | Behaviour change the mobile app can see |
|---|---|---|---|
| S-19, S-23 | — | none | None (new tables `boards`, `board_slots`, `quick_speak_slots`). |
| S-20 | `categories/` (existing) | none | Q-C10 answered 2026-12-07: **hidden**. The seed creates "Core Words" and any missing "Things" / "Places" root categories with `is_active=False`, so they do **not** appear in `categories/` or `content/` on current builds. "People" / "Food" are expected to exist already; if missing they are created visible (confirmed 2026-12-07). Existing items and categories, including their `is_active`, are never modified. The 53 core words are active items, so they can appear in `search/` results with `category_name` "Core Words" (already true for any active default item). |
| S-21 | new `boards/`, `boards/<key>/` (§5.14, §5.15); `categories/<id>/items/`, `sub-categories/<id>/items/` (existing, §2.2 / §2.3) | additive | None for current builds. The existing item endpoints additionally open a hidden default category that an active board slot references (was 404; current builds never request those ids because the categories are not listed). |
| S-22, S-28 | staff only (§6.3) | additive | None directly. After a staff edit a broadcast silent push `type: "board_updated"` is sent (§9.6); builds that ignore unknown data pushes are unaffected. Confirm with the mobile developer before the first production edit (X-09). |
| S-23 | new `quick-speak-slots/` (§5.16) | additive | New builds only: Basic communicators see 3 slots, Pro 6 (Q-C3); `is_pro` also counts a connected caregiver's Pro (Q-C9). |
| S-24 | FCM | new data-only push type (`type: "board_updated"`, optional `communicator_id`) | See S-22. Never spoken, no inbox row. |
| S-27 | new `quick-speak-slots/<slot>/` (§5.17) | additive | None for current builds. New builds: a communicator with a caregiver gets 403 on edit; a solo communicator may edit (Q-C7). |
| A-13, A-14, A-15 | admin panel only | none | None. |

**Nothing in this batch breaks a shipped build.** The only visible effect on current builds is a new silent push type (S-24), flagged above and in SPEC §0 (Q14 sibling). With Q-C10 answered "hidden", the seed no longer adds "Core Words" / "Things" / "Places" to the category list of current builds.

Contract changes approved 2026-12-07 after the server code review (mobile hand-off doc v0.7). None touches a live endpoint shape; new builds must follow them:
| Id | Where | Old rule | New rule |
|---|---|---|---|
| B1 | §5.14, §5.15, §6.3.3, §9.6 | `config_version` = max `Board.version` over active boards; ETag from `config_version` | `config_version` = SUM of `Board.version` over all boards; ETag also includes every board's `key:version:is_active`; a Django-admin change to a board's `is_active`, `title`, `order`, `columns` or `rows` bumps its version and pushes; push `version` = the sum |
| S2 | §5.16, §6.3.4, §9.6 | Quick Speak `version` = unix seconds | unix milliseconds (int) |
| S5 | §5.14 slot resolution, §5.16 | a deleted / inactive user copy of a word (board) or of a word / Quick Speak (Quick Speak slot) → `empty` | a deleted / inactive user copy of a word or category (board) or of a word or Quick Speak (Quick Speak slot) → the default; only a missing / deleted / inactive default → `empty` |
| S7 / Q-C10 | §2.2, §2.3, §5.14, §12.3 S-20 | seed categories visible (assumed) | "Core Words" and missing "Things" / "Places" created hidden (`is_active=False`); board category slots ignore `is_active`; item endpoints open a hidden category referenced by an active board slot |
