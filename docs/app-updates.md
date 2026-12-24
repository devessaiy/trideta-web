# Forcing app updates

The app checks `public.app_release` (one row per platform) on every launch and whenever it comes back to the foreground (at most every 30 minutes). It works the same with or without the Play Store.

| Column | Meaning |
|---|---|
| `min_build` | Builds **below** this are blocked with a full-screen "Update required" page. Back is disabled. |
| `latest_build` | Builds below this (but at or above `min_build`) get a skippable "Update available" prompt, once per launch. |
| `latest_version` | Shown to the user, e.g. `2.2.0`. |
| `update_url` | Where **Update now** goes. Before the Play Store: a direct APK download link. After: `https://play.google.com/store/apps/details?id=<applicationId>`. |
| `message` | Optional custom text. |

**Build number** = the number after `+` in `pubspec.yaml` → `version: 2.1.0+10` is build 10. Raise it for every release (the Play Store requires this anyway).

## Building on GitHub (no build PC needed)
`.github/workflows/android-release.yml` builds, signs and publishes the APK.
1. Bump `version` in `pubspec.yaml` (e.g. `2.2.9+20`) on the commit to release and push it.
2. Push the matching tag: `git tag v2.2.9` then `git push origin v2.2.9`.
3. GitHub builds the APK, checks it is signed with the same key as the current
   release (otherwise phones refuse it), and publishes it on a new latest
   release as three files with the same build number: `trideta.apk` (all
   phones), `trideta-arm64-v8a.apk` (64-bit phones) and
   `trideta-armeabi-v7a.apk` (32-bit phones). Watch it under the repository's
   **Actions** tab.

   The app's in-app updater downloads the smaller file for its own phone type
   and falls back to `trideta.apk` when that file is missing or not right, so
   keep `update_url` pointing at `.../releases/latest/download/trideta.apk`.
   Versions released before this change only know `trideta.apk`, which is why
   it is always published too. Because all three carry the same build number,
   a phone can move between them in either direction.
4. Then set the update rules below (optional or forced).

The release key lives in four repository secrets (Settings > Secrets and
variables > Actions): `ANDROID_KEYSTORE_BASE64` (the .jks file, base64),
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. To set
them from the build PC in PowerShell (gh asks for each password, so it never
lands in the shell history):

```powershell
gh secret set ANDROID_KEYSTORE_BASE64 -R devessaiy/trideta-web --body ([Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\path\to\trideta-release.jks")))
gh secret set ANDROID_KEYSTORE_PASSWORD -R devessaiy/trideta-web
gh secret set ANDROID_KEY_ALIAS -R devessaiy/trideta-web
gh secret set ANDROID_KEY_PASSWORD -R devessaiy/trideta-web
```

Pushes to other branches that change the Android build only check that the APK
still builds; nothing is signed or published.

## Releasing a version
1. Bump `version` in `pubspec.yaml` (e.g. `2.2.0+11`), build, and publish (or use GitHub, above).
2. Once the new build is downloadable, set `latest_build = 11`, `latest_version = '2.2.0'` and `update_url`.
3. To **force** it, also set `min_build = 11`. Everyone on an older build is blocked until they update.
   Leave `min_build` as it is for an **optional** update: older builds get the skippable prompt.

```sql
update public.app_release
set latest_build = 11, latest_version = '2.2.0', min_build = 11,
    update_url = 'https://play.google.com/store/apps/details?id=YOUR.APP.ID',
    updated_at = now()
where platform = 'android';
```

Only set `min_build` **after** the new build is actually downloadable, or users are blocked with nowhere to go. To undo a block, lower `min_build`. Users press **Check again** and continue.

## Safety rules built in
- No network: the phone uses the last rules it saw, so a blocked build stays blocked offline.
- No rules ever seen (e.g. first launch while offline): the app opens normally. A server problem never locks schools out.
- The check runs alongside startup, so it adds no wait when the network is normal. At most 4 seconds when it is very slow.
- Web is never gated. The web app is always the latest.

## Limitation
Only builds that **contain this code** can be forced. Copies already installed from before it (sideloaded APKs) can't be blocked remotely. Ask those schools to install the new build once by hand.
