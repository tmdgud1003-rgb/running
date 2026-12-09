# Running Raid Flutter app

This folder is the Flutter mobile application. The repository root one level above is a separate Expo scaffold and is not the Flutter project root.

## Run locally

Run `flutter pub get` in this directory, then:

- Windows desktop and web preview: the default API address is `http://localhost:3000`.
- Android emulator: `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000`
- Physical Android device on the same Wi-Fi: replace `10.0.2.2` with the PC's LAN IPv4 address.

`SOCKET_URL` defaults to `API_BASE_URL`. If the API and Socket.IO use different hosts, pass both `--dart-define` values. On Android, the debug manifest allows cleartext HTTP for local development; use HTTPS/WSS for a public tunnel or production.

Add `GOOGLE_MAPS_API_KEY=<key>` to this project's `android/local.properties` for Android maps. Do not commit the key.

## Validation

Run `flutter analyze` from this directory. Physical-device GPS, permissions, and backend connectivity should be tested after local API integration is complete.
