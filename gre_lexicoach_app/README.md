# gre_lexicoach_app

Flutter application source for GRE LexiCoach.

See the [project root README](../README.md) for full documentation, architecture overview, and build instructions.

## Quick start

```bash
flutter pub get
flutter analyze
flutter build apk --release
```

## Key dependencies

| Package | Purpose |
|---|---|
| `sqflite` | SQLite for WordNet (read-only) and app data |
| `provider` | State management |
| `speech_to_text` | Android native speech recognition |
| `http` | Gemini AI REST API client |
| `flutter_secure_storage` | Android Keystore for API key |
| `shared_preferences` | Non-sensitive settings |
