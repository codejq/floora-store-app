# Floora Store app (متجر فلورا للماركات)

Flutter mobile app (Android + iOS) for [floorastore.com](https://floorastore.com).

## Features
- The full store inside a fast in-app web view (`flutter_inappwebview`)
- Native Arabic (RTL) bottom tab bar: Home, Offers, Cart, Account, More
- **Offline mode:** every store page you visit is saved on the device, and
  the home and offers pages are saved in the background. With no internet the
  app shows the saved copy, or a native offline screen listing saved pages.
  Cart, checkout and account pages are never saved.
- Pull to refresh, Android back button, share page, open in browser
- WhatsApp, Instagram, phone and similar links open their apps
- Apple Pay is kept working in checkout (iOS)
- Branded splash screen and app icon

All store-specific settings are in [`lib/config.dart`](lib/config.dart).

## Builds (GitHub Actions)
| Workflow | What it does |
|---|---|
| `bootstrap.yml` | One-time: generates `android/` and `ios/` with `flutter create` |
| `build.yml` | On every push: Android APK + AAB (signed when secrets exist) and an iOS build |

Download the APK and AAB from the workflow run's **Artifacts**.

### Required secrets (Settings → Secrets and variables → Actions)
| Secret | Purpose |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | Base64 of the upload keystore (`.p12`) |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore and key password |
| `ANDROID_KEY_ALIAS` | Key alias (`upload`) |

iOS signing secrets will be added once the Apple Developer account is ready.
