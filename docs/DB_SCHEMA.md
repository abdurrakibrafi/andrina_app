# ChatterBee — Database Schema (as-built)

Documents the models **as they exist today** in `server/apps/*/models.py` (read on 2026-12-06). Database: PostgreSQL 15 (tests run on SQLite).
Names are exactly as defined in code (including the app folders `communicatior` and `notificaiton`). Django app labels: `accounts`, `activity`, `caregiver`, `communicatior`, `core`, `dashboard`, `notificaiton`, `setting`, `subscription`.

Notation: `null` = `null=True`, `blank` = `blank=True`. All models have an implicit `id` BigAutoField PK unless stated. `timestamps` = `created_at` DateTimeField(auto_now_add) + `updated_at` DateTimeField(auto_now).

Totals: **16 concrete models** + **4 django-parler translation tables**. The apps `caregiver`, `communicatior`, `core` have no models.

Schema drift was checked by reading migrations only; `makemigrations --check` was **not** run.

**Batch 2 (planned)** additions are marked inline and are **not in the database yet**. They add no model and no table: one new nullable field (`UserProfile.temp_email`), one new boolean field (`ScheduledNotification.is_immediate`) and new choices on `ScheduledNotification`. Migrations: `accounts/0005_userprofile_temp_email` (S-12) and `notificaiton/0003_…` (S-14). The totals above stay the same.

**Batch 3, planned** (approved 2026-12-07, `docs/TASKS.md` Batch 3, source `docs/proposals/batch3-plan.md`): three new models in `dashboard`, §4.5-§4.7: `Board` (table `boards`), `BoardSlot` (`board_slots`), `QuickSpeakSlot` (`quick_speak_slots`). None is translatable. Migrations `dashboard/0002_board_boardslot` (S-19), `dashboard/0003_quickspeakslot` and the data migration `dashboard/0004_seed_quick_speak_slots` (S-23). No existing table or column changes. Once live the totals become **19 concrete models** + 4 translation tables.

---

## 1. Relationship overview

```
accounts.User 1──1 accounts.UserProfile            (related_name: profile)
accounts.User 1──* accounts.OTP
accounts.User 1──* accounts.ProfileConnection      as caregiver (managed_profiles) / as communicator (caregiver_profiles)
accounts.User 1──* accounts.Invitation             as caregiver (sent_invitations) / as communicator (received_invitations)
accounts.ProfileConnection 1──1 accounts.Invitation (Invitation.connection, related_name: invitation)
accounts.User 1──* activity.Activity               (activities)
accounts.User 1──* dashboard.Category / Item / QuickSpeak  (categories / items / quick_speaks); user NULL = system default
dashboard.Category 1──* dashboard.Category         main_category → sub_categories (one level of nesting in practice)
dashboard.Category 1──* dashboard.Item             (items)
dashboard.Category/Item/QuickSpeak *──1 self       parent_* → user_copies (a user's copy of a default row)
accounts.User 1──* notificaiton.Notification       (notifications), created_by (created_notification)
accounts.User 1──* notificaiton.ScheduledNotification (created_schedules); M2M specific_users (scheduled_notifications)
notificaiton.ScheduledNotification 1──* notificaiton.Notification (sent_notifications)
accounts.User 1──1 notificaiton.UserNotificationPreference (notification_preference)
accounts.User 1──* notificaiton.FCMToken           (fcm_tokens)
accounts.User 1──* setting.AppSetting              (settings)
accounts.User 1──1 subscription.UserSubscription   (default reverse name: usersubscription)
subscription.SubscriptionPlan 1──* subscription.UserSubscription

Batch 3, planned (dashboard):
dashboard.Board 1──* dashboard.BoardSlot            (slots)
dashboard.Item / Category 1──* dashboard.BoardSlot  (board_slots); slots reference DEFAULT rows only (user NULL)
accounts.User 1──* dashboard.QuickSpeakSlot         as communicator (quick_speak_slots); communicator NULL = staff default template
dashboard.Item / QuickSpeak 1──* dashboard.QuickSpeakSlot (quick_speak_slots)
accounts.User 1──* dashboard.QuickSpeakSlot         as updated_by (no reverse accessor)
```

Ownership rule (dashboard content): a row with `user = NULL` is a system/admin default. A user's board is their own rows plus the defaults that do not have an own copy pointing back through `parent_*`. Soft delete uses `is_deleted`; `is_active=False` hides a row.

---

## 2. accounts (`server/apps/accounts/models.py`)
Latest migration: `0004_alter_invitation_status`. Batch 2 (planned, S-12): `0005_userprofile_temp_email`.

### 2.1 User (`AbstractUser`) — table `accounts_user`
`USERNAME_FIELD = "email"`, `REQUIRED_FIELDS = []`, `objects = UserManager()` (custom manager creates users by email). Also defines a property `is_pro` and a method `soft_delete()`. `AUTH_USER_MODEL = "accounts.User"`.

| Field | Type | Options |
|---|---|---|
| email | EmailField | **unique** |
| username | CharField(150) | null, blank, **not unique** (overrides AbstractUser) |
| social_auth_provider | CharField(50) | choices `google`, `apple`, `facebook`, `email`, `other`; default `email`; null, blank |
| is_deleted | BooleanField | default False |
| deleted_at | DateTimeField | null, blank |
| is_blocked | BooleanField | default False |
| blocked_at | DateTimeField | null, blank |
| blocked_reason | TextField | null, blank |
| created_at / updated_at | DateTimeField | auto_now_add / auto_now |
| *inherited* | | `password`, `last_login`, `is_superuser`, `first_name`, `last_name`, `is_staff`, `is_active`, `date_joined`, `groups` (M2M), `user_permissions` (M2M) |

Notes: `is_active=False` is used both for "email not verified" and "soft-deleted". Staff = `is_staff=True` (no profile role for admins). `last_login` is not updated by JWT login (`UPDATE_LAST_LOGIN=False`).

### 2.2 OTP — table `accounts_otp`
| Field | Type | Options |
|---|---|---|
| user | FK → User | CASCADE |
| otp | CharField(4) | 4-digit code (plain text) |
| purpose | CharField(50) | choices `verification`, `password_reset`, `password_setup`, `email_change`, `other` |
| expires_at | DateTimeField | |
| is_used | BooleanField | default False |
| timestamps | | |

No attempt counter or index beyond the FK.

Batch 2 (planned, S-13): **no schema change**.
- Codes are looked up by value, so a wrong guess finds no row to count against. Failed attempts are counted in the Django cache instead: key `otp_fail:<purpose>:<user_id>`, TTL `OTP_LOCKOUT_SECONDS` (900), limit `OTP_MAX_FAILED_ATTEMPTS` (5); Redis in production, LocMem in tests.
- At the limit, every unused OTP row of that user and purpose is set to `is_used=True`.

### 2.3 UserProfile — table `user_profiles`
| Field | Type | Options |
|---|---|---|
| user | OneToOne → User | CASCADE, `related_name="profile"`, null, blank |
| role | CharField(20) | choices `communicator`, `caregiver`; null, blank |
| first_name | CharField(150) | null, blank |
| last_name | CharField(150) | null, blank |
| full_name | CharField(255) | null, blank |
| profile_type | CharField(10) | choices `child`, `adult`; default `adult` |
| buddy_mode | BooleanField | default False |
| speech_mode | CharField(30) | choices `speak_words_immediately`, `build_sentence_then_speak`, `speak_immediately_only`; default `speak_words_immediately` |
| is_profile_completed | BooleanField | default False |
| voice_type | CharField(20) | choices `male_adult`, `female_adult`, `male_child`, `female_child`; default `female_adult` |
| avatar | ImageField | `upload_to="avatars/"`, null, blank |
| temp_email | EmailField | null, blank. **Batch 2 (planned, S-12; migration `accounts/0005_userprofile_temp_email`)**: holds the pending, normalised (lower-case) new email until `verify-email-change` succeeds; then cleared. |
| timestamps | | |

The profile is created and saved by two `post_save` receivers on User, defined in `server/apps/accounts/models.py:199-209` (`create_user_profile`, `save_user_profile`). There is no `temp_email` field today, although the email-change flow reads one (SPEC K-B2). Batch 2 (planned, S-12) adds it (row above). The field is not exposed in any serializer; responses are unchanged.

### 2.4 ProfileConnection — table `accounts_profileconnection`
| Field | Type | Options |
|---|---|---|
| caregiver | FK → User | CASCADE, `related_name="managed_profiles"` |
| communicator | FK → User | CASCADE, `related_name="caregiver_profiles"` |
| is_active | BooleanField | default True |
| created_at | DateTimeField | auto_now_add |

Meta: `unique_together = ("caregiver", "communicator")`. Disconnect sets `is_active=False`; re-inviting reactivates the row.

### 2.5 Invitation — table `invitations`
| Field | Type | Options |
|---|---|---|
| caregiver | FK → User | CASCADE, `related_name="sent_invitations"`, null, blank |
| communicator | FK → User | CASCADE, `related_name="received_invitations"`, null, blank |
| connection | OneToOne → ProfileConnection | SET_NULL, `related_name="invitation"`, null, blank |
| email | EmailField | |
| status | CharField(20) | choices `pending`, `accepted`, `rejected`, `disconnected`; default `pending`; null, blank |
| timestamps | | |

Meta: `ordering = ["-created_at"]`. No unique constraint on (caregiver, email); duplicates are prevented in the serializer only.

---

## 3. activity (`server/apps/activity/models.py`)
Latest migration: `0002_activity_status`.

### 3.1 Activity — table `activities`
| Field | Type | Options |
|---|---|---|
| user | FK → User | CASCADE, `related_name="activities"`, null, blank |
| activity_name | CharField(255) | null, blank |
| datetime | DateTimeField | null, blank |
| image_icon | ImageField | `upload_to="activity_icons/"`, null, blank |
| status | CharField(20) | choices `done`, `hold`, `in_progress`; default `in_progress` |
| timestamps | | |

Meta: `ordering = ["-datetime"]`. No indexes beyond the FK. Activity is used as the "schedule" feature; reminder notifications are not modelled (no reminder fields).

---

## 4. dashboard — content (`server/apps/dashboard/models.py`)
Latest migration: `0001_initial`. All three models are `parler.models.TranslatableModel`. Languages configured: `en` (default), `es`, `fr` (`PARLER_LANGUAGES` in `server/config/settings/base.py`).
Batch 3, planned: three more models in this app, `Board`, `BoardSlot`, `QuickSpeakSlot` (§4.5-§4.7, not translatable), migrations `0002`..`0004`.

### 4.1 QuickSpeak — table `quick_speaks`
Translated fields (table `quick_speaks_translation`):
| Field | Type | Options |
|---|---|---|
| word | CharField(255) | null, blank |
| speak | FileField | `upload_to="quick_speak_audio/"`, null, blank |

Shared fields:
| Field | Type | Options |
|---|---|---|
| user | FK → User | CASCADE, `related_name="quick_speaks"`, null, blank (NULL = default) |
| parent_quick_speak | FK → self | SET_NULL, `related_name="user_copies"`, null, blank |
| color | CharField(9) | default `#FFD700` |
| image_icon | ImageField | `upload_to="quick_speak_icons/"`, null, blank |
| order | IntegerField | default 0 |
| buddy_mode | BooleanField | default False |
| is_active | BooleanField | default True |
| is_deleted | BooleanField | default False |
| timestamps | | |

Meta: `ordering = ["order"]`; index `(user, is_active, is_deleted)` named `quick_speak_user_id_231456_idx`.

### 4.2 Category — table `categories`
Root categories and sub-categories share this table: `main_category IS NULL` = root, otherwise sub-category.

Translated fields (table `categories_translation`):
| Field | Type | Options |
|---|---|---|
| name | CharField(255) | |
| speak | FileField | `upload_to="category_audio/"`, null, blank |

Shared fields:
| Field | Type | Options |
|---|---|---|
| user | FK → User | CASCADE, `related_name="categories"`, null, blank |
| parent_category | FK → self | SET_NULL, `related_name="user_copies"`, null, blank |
| main_category | FK → self | **CASCADE**, `related_name="sub_categories"`, null, blank |
| color | CharField(9) | default `#FFD700` |
| image_icon | ImageField | `upload_to="category_icons/"`, null, blank |
| order | IntegerField | default 0 |
| buddy_mode | BooleanField | default False |
| is_active | BooleanField | default True |
| is_deleted | BooleanField | default False |
| timestamps | | |

Meta: `ordering = ["order"]`; indexes `(user, is_active, is_deleted)` named `categories_user_id_e06e84_idx` and `(main_category)` named `categories_main_ca_41c015_idx`.

Special row: a per-owner root category named "All Categories" is auto-created when an item is created without a category (`server/apps/caregiver/views.py`, custom-image upload).

Hidden vs deleted: there is no separate visibility / "listed" field. `is_active=False` is the only way to keep a category out of the app's category lists (`fetch_combined_categories`, `fetch_combined_root_categories`, `fetch_combined_subcategories` and `resolve_category_for_user` in `server/apps/dashboard/utils.py` all filter `is_active=True`). `is_deleted=True` is the soft delete. Batch 3 (approved 2026-12-07, Q-C10 "hidden"): `seed_core_boards` creates "Core Words" and any missing "Things" / "Places" root categories with `is_active=False`. Board resolution (§4.6) ignores `is_active` on a slot's default category, and `categories/<id>/items/` / `sub-categories/<id>/items/` open such a category when an active board slot references it (API_CONTRACT §2.2). Items inside a hidden category keep their own `is_active` and are not affected (item queries do not check the category's flag). No schema change.

### 4.3 Item — table `items`
Translated fields (table `items_translation`):
| Field | Type | Options |
|---|---|---|
| word | CharField(255) | null, blank |
| speak | FileField | `upload_to="item_audio/"`, null, blank |

Shared fields:
| Field | Type | Options |
|---|---|---|
| category | FK → Category | CASCADE, `related_name="items"`, null, blank (may be a root or a sub-category) |
| user | FK → User | CASCADE, `related_name="items"`, null, blank |
| parent_item | FK → self | SET_NULL, `related_name="user_copies"`, null, blank |
| color | CharField(9) | default `#FFD700` |
| image_icon | ImageField | `upload_to="item_icons/"`, null, blank |
| order | IntegerField | default 0 |
| buddy_mode | BooleanField | default False |
| is_active | BooleanField | default True |
| is_deleted | BooleanField | default False |
| timestamps | | |

Meta: `ordering = ["category", "order"]`; **no custom indexes** (queries filter on `user`, `is_active`, `is_deleted`, `category`).

API-derived (not stored): `main_category`, `sub_category`, `*_name` in `ItemSerializer` are computed from `category` / `category.main_category`.

### 4.4 Parler translation tables (dashboard)
`categories_translation`, `items_translation`, `quick_speaks_translation`, each with:
| Field | Type | Options |
|---|---|---|
| id | AutoField PK | |
| language_code | CharField(15) | db_index |
| master | FK → parent model | CASCADE, `related_name="translations"`, null |
| *translated fields* | | as listed above |

Meta: `unique_together = ("language_code", "master")`.

### 4.5 Board — table `boards` (Batch 3, planned; S-19, `dashboard/0002_board_boardslot`)
A core board (Home / More) is configuration, not a second library. Placement: `server/apps/dashboard/models.py`, after `Item`. Plain `models.Model` (not translatable: titles are English-only in Phase 1, Q-C11).

| Field | Type | Options |
|---|---|---|
| id | BigAutoField PK | |
| key | SlugField(50) | **unique** (`home_1`, `home_2`) |
| title | CharField(255) | |
| columns | PositiveSmallIntegerField | default 6 |
| rows | PositiveSmallIntegerField | default 5 |
| version | PositiveIntegerField | default 1; only ever increases. Bumped on every real staff slot change (`bump_version()`, `F('version') + 1`) **and** on every Django-admin save that changes `is_active`, `title`, `order`, `columns` or `rows` (B1, approved 2026-12-07; a no-change save does nothing, a new board starts at 1) |
| order | IntegerField | default 0; the lowest active board is the app's `home_board` |
| is_active | BooleanField | default True; edited only in the Django admin (`BoardAdmin`), where a change to this or any other board field bumps `version` and schedules the `boards` sync push |
| timestamps | | |

Meta: `db_table = 'boards'`, `ordering = ['order', 'id']`. Property `slot_count = columns * rows`. Method `bump_version()` refreshes `version` and `updated_at`.
Not stored (computed in the API, B1): `config_version` = `SUM(version)` over **all** boards, active and inactive. Because versions only increase and board rows are not deleted (`BoardAdmin` has no delete permission; deactivate instead), the sum only increases. The app `ETag` also includes every board's `key:version:is_active` (API_CONTRACT §5.14).
Seeded rows (`seed_core_boards`, S-20): `home_1` ("Core vocabulary", order 1), `home_2` ("Vocabulary page 2", order 2), both 6 × 5.
Phase 2 hook (not now, D-C3): nullable `user` FK + `unique(user, key)` for per-profile boards.

### 4.6 BoardSlot — table `board_slots` (Batch 3, planned; S-19, `dashboard/0002_board_boardslot`)
| Field | Type | Options |
|---|---|---|
| id | BigAutoField PK | |
| board | FK → Board | CASCADE, `related_name="slots"` |
| slot | PositiveSmallIntegerField | 1..`board.slot_count` (validated in `clean()`) |
| slot_type | CharField(10) | choices `word` / `category` / `nav` / `empty`; default `empty` |
| item | FK → Item | SET_NULL, null, blank, `related_name="board_slots"`; must be a default item (`user IS NULL`) |
| category | FK → Category | SET_NULL, null, blank, `related_name="board_slots"`; must be a default category (`user IS NULL`) |
| nav_target | CharField(50) | blank, default `""`; `back`, `categories`, or an existing `Board.key` |
| label | CharField(100) | blank, default `""`; nav tile label |
| staff_edited_at | DateTimeField | null, blank; set by the admin API (S-22); `seed_core_boards` never overwrites a slot with a value here |
| timestamps | | |

Meta: `db_table = 'board_slots'`, `ordering = ['board', 'slot']`; `UniqueConstraint(fields=['board', 'slot'], name='uniq_board_slot')` (also the lookup index).
Validation in `clean()` (called from `save()` for the type/reference fields): `word` needs `item` and nothing else; `category` needs `category`; `nav` needs `nav_target` in {`back`, `categories`} or a `Board.key`; `empty` has none. Choices and the slot range are enforced in Python, not as DB constraints.
Resolution at read time (not stored, S-21; S5 and Q-C10 approved 2026-12-07):
- The slot's default reference decides whether the slot is filled. `word`: a missing, deleted or inactive default item → `type: "empty"` in the same slot. `category`: a missing or deleted default category → `empty`; the category's `is_active` is **ignored**, because `is_active=False` is the "hidden from the category list" mechanism (§4.2).
- A filled slot shows the communicator's **active, non-deleted** copy (`Item.parent_item` / `Category.parent_category`) when one exists. A deleted or inactive copy is ignored and the slot shows the **default** word / category (S5: the same rule for words and categories, as in the legacy grids and search).
- The admin API (S-22) shows the raw default reference.

### 4.7 QuickSpeakSlot — table `quick_speak_slots` (Batch 3, planned; S-23, `dashboard/0003_quickspeakslot` + data `dashboard/0004_seed_quick_speak_slots`)
Fixed Quick Speak slots per communicator (Basic 3 / Pro 6), plus the staff default template.

| Field | Type | Options |
|---|---|---|
| id | BigAutoField PK | |
| communicator | FK → User | CASCADE, null, blank, `related_name="quick_speak_slots"`; **NULL = staff default template** (D-C5, the `user IS NULL` pattern) |
| slot | PositiveSmallIntegerField | 1..`settings.QUICK_SPEAK_SLOTS_PRO` (6), validated in `clean()` |
| item | FK → Item | SET_NULL, null, blank, `related_name="quick_speak_slots"` |
| quick_speak | FK → QuickSpeak | SET_NULL, null, blank, `related_name="quick_speak_slots"` |
| updated_by | FK → User | SET_NULL, null, blank, `related_name="+"` |
| timestamps | | |

Meta: `db_table = 'quick_speak_slots'`, `ordering = ['communicator', 'slot']`. Constraints:
- `UniqueConstraint(fields=['communicator', 'slot'], name='uniq_communicator_qs_slot')`;
- `UniqueConstraint(fields=['slot'], condition=Q(communicator__isnull=True), name='uniq_default_qs_slot')` (partial; needed because NULLs are distinct in a plain unique index; supported on PostgreSQL and SQLite);
- `CheckConstraint(check=Q(item__isnull=True) | Q(quick_speak__isnull=True), name='qs_slot_single_ref')` (at most one reference).

Semantics: both `item` and `quick_speak` NULL = an explicitly cleared slot; a missing row = empty too. A communicator with no rows follows the template; the first edit copies the template into the communicator's rows (copy-on-write, S-27). Rows for slots 4-6 are kept when Pro lapses (just not returned). Allowed references: default rows (`user IS NULL`) or rows owned by the communicator (`user = communicator`); the template (`communicator IS NULL`) may reference default rows only (S-28).
Resolution at read time (not stored; S5 extended to Quick Speak slots, approved 2026-12-07): a default `item` / `quick_speak` shows the communicator's active, non-deleted copy (`Item.parent_item` / `QuickSpeak.parent_quick_speak`) when one exists; a deleted or inactive copy is ignored and the **default** is shown. Only a missing, deleted or inactive default (or another user's row) gives `empty`. A communicator-owned reference that is deleted or inactive gives `empty` (no default behind it).
Not stored (computed in the API): `version` = unix **milliseconds** (int) of the newest `updated_at` among the resolved rows, `int(max(updated_at).timestamp() * 1000)`, 0 when there are none (D-C6 as changed by S2, approved 2026-12-07); `max_slots` from `QUICK_SPEAK_SLOTS_*` and the Pro rule `communicator.is_pro or any active connected caregiver.is_pro` (D-C7).

Data migration `0004_seed_quick_speak_slots` (`RunPython`, historical models, `.update()` / `bulk_create`, reverse no-op, one ASCII count line): (1) template rows for slots 1..6 from the default quick speaks (`user IS NULL`, active, not deleted) in `order`, `created_at`; (2) per-communicator rows (slots 1..6, `quick_speak` set) only for users with `profile.role = 'communicator'` who own at least one non-deleted `QuickSpeak`, from their combined order (own rows + defaults minus overridden `parent_quick_speak_id`); everyone else gets no rows.

---

## 5. notificaiton (`server/apps/notificaiton/models.py`)
Latest migration: `0002_usernotificationpreference_button_alerts_and_more`. Batch 2 (planned, S-14): `0003_…` (name chosen by `makemigrations`, for example `0003_schedulednotification_is_immediate_and_more`).

### 5.1 ScheduledNotification — table `notificaiton_schedulednotification`
| Field | Type | Options |
|---|---|---|
| title | CharField(255) | |
| message | TextField | |
| notification_types | JSONField | default `list` (values `push`, `in_app`, `email`, `sms`) |
| scheduled_at | DateTimeField | |
| created_by | FK → User | CASCADE, `related_name="created_schedules"` |
| recipient_type | CharField(20) | choices `all`, `specific`; default `all`. **Batch 2 (planned, S-14):** adds `caregivers`, `communicators` (active users filtered by `profile.role`). |
| specific_users | M2M → User | `related_name="scheduled_notifications"`, blank (join table `notificaiton_schedulednotification_specific_users`) |
| status | CharField(20) | choices `pending`, `sent`, `failed`, `cancelled`; default `pending`. **Batch 2 (planned, S-14):** adds `processing` (the task already writes it, K-B6). |
| is_immediate | BooleanField | **Batch 2 (planned, S-14)**: default False. True for campaigns created by `admin/send-immediate/` (S-15); False for `admin/schedule/` and all existing rows. |
| sent_at | DateTimeField | null, blank |
| sent_count | IntegerField | default 0 |
| failed_count | IntegerField | default 0 |
| data | JSONField | null, blank |
| timestamps | | |

Meta: `ordering = ["-scheduled_at"]`. Processed by Celery beat task `process-scheduled-notifications` (every minute).
Batch 2 (planned, S-14 / S-15):
- Every admin send (immediate or scheduled) is one row here.
- The fan-out creates one `Notification` per target user, with `scheduled_notification` pointing at this row (instead of one per channel).
- The migration is additive (one field with a default, plus choice changes, which on PostgreSQL alter no column). It does not touch existing rows.

### 5.2 Notification — table `notificaiton_notification`
| Field | Type | Options |
|---|---|---|
| scheduled_notification | FK → ScheduledNotification | SET_NULL, `related_name="sent_notifications"`, null, blank |
| user | FK → User | CASCADE, `related_name="notifications"`, null, blank |
| notification_type | CharField(20) | choices `push`, `in_app`, `email`, `sms`; default `push`; null, blank |
| title | CharField(255) | null, blank |
| message | TextField | null, blank |
| is_read | BooleanField | default False |
| data | JSONField | null, blank |
| sent_at | DateTimeField | null, blank |
| created_by | FK → User | CASCADE, `related_name="created_notification"`, null, blank |
| timestamps | | |

Meta: `ordering = ["-created_at"]`. No index on `(user, is_read)` although inbox and unread-count filter on it.
Batch 2 (planned): no schema change. Rows created by an admin campaign have `scheduled_notification` set. Legacy admin "immediate" rows (before S-15) have it NULL and `created_by` set to the admin.

### 5.3 UserNotificationPreference — table `notificaiton_usernotificationpreference`
| Field | Type | Options |
|---|---|---|
| user | OneToOne → User | CASCADE, `related_name="notification_preference"`, null, blank |
| push_enabled | BooleanField | default True |
| email_enabled | BooleanField | default False |
| sms_enabled | BooleanField | default False |
| in_app_enabled | BooleanField | default True |
| button_alerts | BooleanField | default True |
| sentence_alerts | BooleanField | default True |
| schedule_alerts | BooleanField | default True |
| timestamps | | |

Created lazily (`get_or_create`) by the preferences view and `NotificationService`.

### 5.4 FCMToken — table `notificaiton_fcmtoken`
| Field | Type | Options |
|---|---|---|
| user | FK → User | CASCADE, `related_name="fcm_tokens"`, null, blank (NULL when registered anonymously) |
| token | CharField(255) | **unique**, null, blank |
| device_type | CharField(50) | null, blank (API restricts to `ios`/`android`) |
| is_active | BooleanField | default True |
| timestamps | | |

Meta: `ordering = ["-created_at"]`; `unique_together = ("user", "token")` (redundant given `token` unique). Note: FCM tokens can exceed 255 characters; current length is a risk, not a confirmed issue.

---

## 6. setting (`server/apps/setting/models.py`)
Latest migration: `0001_initial`.

### 6.1 AppSetting — table `settings` (translatable)
Translated fields (table `settings_translation`, same parler structure as §4.4):
| Field | Type | Options |
|---|---|---|
| title | CharField(255) | |
| content | TextField | |

Shared fields:
| Field | Type | Options |
|---|---|---|
| user | FK → User | CASCADE, `related_name="settings"`, null, blank (unused by the API) |
| settings_type | CharField(20) | choices `privacy`, `terms`, `about_us`, `faq` |
| timestamps | | |

No unique constraint on `settings_type`; privacy/terms/about are treated as singletons by `get_or_create`/`first()` in views; FAQ has many rows.

---

## 7. subscription (`server/apps/subscription/models.py`)
Latest migration: `0004_subscriptionplan_max_profiles` (0002 added and 0003 removed `UserSubscription.is_active`).

### 7.1 SubscriptionPlan — table `subscription_subscriptionplan`
| Field | Type | Options |
|---|---|---|
| name | CharField(100) | null, blank |
| plan_type | CharField(20) | choices `free`, `monthly`, `yearly` |
| max_profiles | IntegerField | default 1 (number of communicators a caregiver may connect) |
| revenuecat_entitlement_id | CharField(100) | null, blank |
| revenuecat_product_id_android | CharField(100) | null, blank |
| revenuecat_product_id_ios | CharField(100) | null, blank |
| price | DecimalField(10,2) | null, blank |
| currency | CharField(3) | default `USD` |
| interval | CharField(10) | null, blank (`month`, `year`) |
| trial_period_days | IntegerField | default 7 |
| is_active | BooleanField | default True |
| timestamps | | |

Seeded by `POST /api/subscription/revenuecat/setup/plans/` and by the management command `server/apps/subscription/management/commands/seed_subscription_plans.py`. The two seed sources **differ**:
- **Monthly plan IDs.** The command uses entitlement `ChaterBee_Pro` and product `chatterbee_monthly_sub:monthly`. The view uses `premium` and `chatterbee_pro_monthly`.
- **`max_profiles`.** The command sets 1 / 5 / 10 for free / monthly / yearly. The view never sets it, so plans it creates get the default of 1.
- **Existing rows.** The view only creates missing plans; it overwrites just the name, plus the yearly price.

Which values production holds is unknown (see SPEC open questions).

Other management commands touching content: `server/apps/dashboard/management/commands/import_chatterbee_symbols.py` and `repair_customized_items.py`.

### 7.2 UserSubscription — table `subscription_usersubscription`
| Field | Type | Options |
|---|---|---|
| user | OneToOne → User | CASCADE, null, blank (reverse accessor `user.usersubscription`) |
| subscription_plan | FK → SubscriptionPlan | SET_NULL, null, blank |
| revenuecat_user_id | CharField(255) | null, blank |
| active_entitlements | JSONField | default `list` |
| revenuecat_original_transaction_id | CharField(255) | null, blank |
| status | CharField(20) | choices `trialing`, `active`, `past_due`, `canceled`, `unpaid`, `incomplete`, `incomplete_expired`, `pending`, `free`; default `free` |
| current_period_start | DateTimeField | null, blank |
| current_period_end | DateTimeField | null, blank |
| trial_start | DateTimeField | null, blank |
| trial_end | DateTimeField | null, blank |
| canceled_at | DateTimeField | null, blank |
| payment_status | CharField(20) | default `pending` (values used: `pending`, `paid`, `failed`) |
| last_payment_date | DateTimeField | null, blank |
| timestamps | | |

Property `is_pro` (`server/apps/subscription/models.py:70`): true when `status` is `active` or `trialing` AND (the plan's `plan_type` is `monthly`/`yearly` OR `active_entitlements` is non-empty). It does **not** check `current_period_end`; expiry relies on the webhook updating `status`. `User.is_pro` (`server/apps/accounts/models.py:63`) delegates to it, or returns False if there is no subscription. No index on `revenuecat_user_id` although the webhook looks rows up by it.

Batch 2 (planned), no schema change:
- **S-16 (`is_pro` and `canceled_at`):**
  - `is_pro` keeps today's rule and is also **False when `canceled_at` is set and `current_period_end` is in the past**. Rows with `canceled_at` NULL are unaffected, so a missed RENEWAL webhook cannot remove Pro.
  - `canceled_at` is set by `CANCELLATION` and cleared by `UNCANCELLATION` and by purchase/renewal events.
  - `current_period_end` is updated from the CANCELLATION event's `expiration_at_ms`.
  - `status` stays `active`/`trialing` until `EXPIRATION`.
- **S-10:** still no unique constraint on `revenuecat_user_id` (decision D5). `link-user` serialises by locking the caller's `accounts_user` row (`select_for_update`). Rows are created with `get_or_create(user=…)` under that lock; the OneToOne `user` constraint still guarantees one row per user.
- **S-18:** read-only management command `revenuecat_id_report` (counts of `revenuecat_user_id` kinds; no writes).

---

## 8. Third-party tables (installed apps)
- `rest_framework_simplejwt.token_blacklist`: `token_blacklist_outstandingtoken`, `token_blacklist_blacklistedtoken`.
- `rest_framework.authtoken`: `authtoken_token` (unused by the API).
- `allauth` / `dj_rest_auth`: `account_emailaddress`, `account_emailconfirmation`, `socialaccount_*` (not used by the custom auth views).
- `django_celery_beat`: `django_celery_beat_*` (periodic task schedule).
- `django_celery_results`: `django_celery_results_taskresult`, `…_groupresult`, `…_chordcounter`.
- Django core: `auth_group`, `auth_permission`, `django_admin_log`, `django_content_type`, `django_session`, `django_site` (`SITE_ID = 1` in `server/config/settings/base.py:120`).

---

## 9. Migration heads
| App | Latest migration | Batch 2 (planned) |
|---|---|---|
| accounts | `0004_alter_invitation_status` | `0005_userprofile_temp_email` (S-12) |
| activity | `0002_activity_status` | — |
| dashboard | `0001_initial` | — (Batch 3, planned: `0002_board_boardslot` (S-19), `0003_quickspeakslot` (S-23), `0004_seed_quick_speak_slots` (S-23, data); apply in this order) |
| notificaiton | `0002_usernotificationpreference_button_alerts_and_more` | `0003_…` (S-14: `is_immediate`, status `processing`, recipient types `caregivers` / `communicators`) |
| setting | `0001_initial` | — |
| subscription | `0004_subscriptionplan_max_profiles` | — |
| caregiver, communicatior, core | none (no models) | — |

Rule (CLAUDE.md): never edit a committed migration; every model change ships its own new migration.
