You are working in the ChatterBee mobile app codebase. Connect the app to the ChatterBee backend as described below and fix what does not match. The attached file `mobile-integration-batch3.md` is the full API reference (request and response shapes). Read it first. If it and this prompt disagree, this prompt is newer.

## Rules
- The app is live in the App Store and Play Store. Keep existing features and local user data working.
- Do not invent endpoints or fields. If something is missing or behaves differently, report it with method, path, status code and response body. Never include tokens or passwords in a report.
- First inspect the existing API client, auth and push code, then list your findings and plan before changing code.

## Connection
- Base URL: `https://api.chatterbeeapp.com` (production). Use only the test accounts that were sent to you separately.
- Send `Authorization: Bearer <access>` on authenticated calls.
- Paths end with a trailing slash.
- Success envelope: `{"success": true, "message": "...", "timestamp": "...", "status_code": 200, "data": {...}}`.
- Errors normally have `success: false` and `message`. Some 401s are a bare `{"detail": "..."}`.

## Auth
1. `POST /api/auth/login/` with `{"email": "...", "password": "..."}`. Tokens are in `data.access` and `data.refresh`; the user is in `data.user`.
2. `POST /api/auth/token/refresh/` with `{"refresh": "..."}`. The response is NOT wrapped: `{"access": "...", "refresh": "..."}`. The refresh token rotates and the old one stops working, so always store the new one.
3. Switch account: `POST /api/auth/connections/switch/` with `{"target_user_id": <id>}`. Replace both stored tokens with the returned ones. To switch back, call it with the caregiver's id using the switched token.

## Push notifications
- Register the device: `POST /api/notification/fcm-tokens/` with `{"token": "<fcm token>", "device_type": "ios" or "android"}`, while logged in. Firebase project: `chatterbee-9f4a0`; confirm the app's Firebase config files belong to it.
- Ignore `board_updated` data pushes in any build that does not handle them. Never show or speak them.

## Check these (changed on the backend on 2026-12-08)
1. Notifications
    - `POST /api/communicator/content/pressed/` (word or Quick Speak tap) notifies only when `speech_mode` is `speak_immediately_only`. Otherwise it returns 200 with `notified_users: 0`. This is expected.
    - `POST /api/communicator/sentence/pressed/` with `{"sentence": "I want fries"}` must be called every time Speak is pressed, including one-word sentences.
    - Confirm that `speak_words_immediately` and `build_sentence_then_speak` both have a Speak button. Report it if either does not.
2. Quick Speak editing
    - Load slots with `GET /api/communicator/quick-speak-slots/`. Show the Edit button from `data.can_edit`, not from the account role.
    - Save with `PUT /api/communicator/quick-speak-slots/<slot>/`; search words with `GET /api/communicator/search/`.
    - A caregiver on their own account sends `?communicator_id=<id>`. In a switched session, omit it or send the communicator's own id.
3. Pro images and voices
    - Find where a ChatterBee Pro caregiver can add their own image and voice recording. Report the screen path, or that it does not exist.
    - Backend: `POST /api/caregiver/content/upload-custom-image/` (image) and `POST /api/caregiver/content/create-item/` (image and audio). Use them from the caregiver's own account.

## Done when
- Login, token refresh and account switch work.
- Tapping "I", "want", "fries" and then Speak gives the caregiver exactly one notification.
- A caregiver can change a Quick Speak slot both from their own account and after switching.
- You have reported the answer for item 3 and anything that failed.