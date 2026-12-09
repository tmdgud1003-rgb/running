# Running Raid

## Project layout

- The repository root contains the Node.js/TypeScript API and `database/schema.sql`.
- The Flutter application is at `runningFeedbackver2/src/app/running_raid_frontend`.
- `runningFeedbackver2` also contains an Expo scaffold; use the nested Flutter directory for the Running Raid mobile client.

## Backend setup

1. Copy `.env.example` to `.env` and set the Supabase session-pooler URL and a private JWT secret.
2. Apply `database/schema.sql` to the Supabase project.
3. Run `npm ci`, then `npm run dev`.
4. Check `http://localhost:3000/health` for API and database availability.

## Flutter setup

From `runningFeedbackver2/src/app/running_raid_frontend`, run `flutter pub get`.

- Android emulator: `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:3000`
- Physical phone on the same Wi-Fi: use the PC's LAN IPv4 address instead of `10.0.2.2`, and allow inbound TCP port 3000 in Windows Firewall.

The Socket.IO endpoint defaults to `API_BASE_URL`. Set `SOCKET_URL` separately only when the socket server uses another address.
Set `GOOGLE_MAPS_API_KEY` in the Flutter project's `android/local.properties` to display Google Maps on Android.

## Checks

- Backend typecheck: `npm run typecheck`
- Flutter analyzer: `flutter analyze` from the Flutter project directory

There is not yet an automated unit/integration test suite. Real-device API and GPS testing remains a separate final milestone.