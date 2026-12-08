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

## Releasing a version
1. Bump `version` in `pubspec.yaml` (e.g. `2.2.0+11`), build, and publish.
2. Once the new build is downloadable, set `latest_build = 11`, `latest_version = '2.2.0'` and `update_url`.
3. To **force** it, also set `min_build = 11`. Everyone on an older build is blocked until they update.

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
