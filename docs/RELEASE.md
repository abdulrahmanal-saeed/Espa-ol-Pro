# Release

## What is needed once

A signing key. Android only updates an installed app when the new APK is signed
with the same key. **CI debug APKs are signed with a throwaway key each time**,
so moving from one to another, or to a release build, means uninstalling:

1. In the app: Settings → export a backup. Keep the file.
2. Uninstall, install the new APK, restore the backup.
3. Enter the AI keys again (they are never in a backup).

Create the key on your own computer and keep a copy somewhere safe. If it is
lost, the app can never be updated in place again.

```bash
keytool -genkey -v -keystore espanol-pro.jks -keyalg RSA -keysize 2048 -validity 10000 -alias espanol
```

### Option A: build on your computer

`android/key.properties` (git-ignored, as are `*.jks` and `*.keystore`):

```properties
storeFile=/full/path/espanol-pro.jks
storePassword=…
keyAlias=espanol
keyPassword=…
```

```bash
flutter build apk --release
```

### Option B: build on GitHub

Add these repository secrets; CI then signs the release APK with your key:
`ANDROID_KEYSTORE_BASE64` (the `.jks` file in base64), `ANDROID_STORE_PASSWORD`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Secrets are not readable from the
repository even though it is public. Without them the release APK is still
built, signed with a throwaway key, for testing only.

## Checklist

- [ ] CI green on the exact commit
- [ ] `version` raised in `pubspec.yaml` (the number after `+` must grow)
- [ ] Device checks below done on the release APK
- [ ] Native Spanish review done, or its absence accepted by the owner
- [ ] Owner approves the merge to `main`

## Device checks for this release

Automated tests cannot cover these:

1. Install, open, finish one lesson with Spanish audio.
2. Speaking step: allow the microphone, record, play, delete. Then deny the
   permission and confirm the lesson still works.
3. Interview coach: record an answer, show the model answer, compare.
4. Tutor: add a key, fetch models, send one message, keep one correction, turn
   the switch off and confirm it stops.
5. Airplane mode: everything except the tutor works; the tutor explains why.
6. Export a backup, reset progress, restore.
7. Reminder arrives at the chosen time.
