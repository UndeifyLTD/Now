# app

The NOW phone app (Expo, React Native, TypeScript, Expo Router). Member screens, plus the admin screens built for web only (system architecture §4.1, §4.11). Set up by APP-01.

## Versions
- **Expo SDK 57** (57.0.27), React Native 0.86.3, React 19.2.3, all pinned exactly. pnpm installs only versions at least 7 days old (`pnpm-workspace.yaml`), so a few Expo patch releases may lag the newest by a week; `expo-doctor` reports that as a patch mismatch, which is expected.
- Minimum phones: **Android 7.0 (API 24)** and **iOS 16.4** (NFR-COMP-03). Move to SDK 58 once its final release is at least 7 days old.

## Run it
- `pnpm --filter @now/app start`: the development server for a **development build** (not Expo Go: MapLibre needs native code).
- Screens live in `src/app/` (Expo Router). The placeholder home is replaced by the map home (MAP-08).

## Builds (EAS, `eas.json`)
| Profile | For | Notes |
|---|---|---|
| `development` | Building and testing | Development client, Android APK, internal distribution |
| `preview` | Isaac and testers | Android APK, internal distribution |
| `production` | The stores | Version numbers kept by EAS |

**Over-the-air updates are off everywhere:** `expo-updates` is not installed, so no code can reach members' phones except through a new build (AD-23).
