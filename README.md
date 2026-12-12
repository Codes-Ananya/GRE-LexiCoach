# GRE LexiCoach

I built GRE LexiCoach as an offline-first Android vocabulary trainer. You can find words in a bundled WordNet dictionary, build a personal list, and practice with flashcards or spoken recall. The Explore tab lets you discover and quiz yourself on words before adding them.

**[Try it on Android · download the latest APK](https://github.com/Codes-Ananya/GRE-LexiCoach/releases/latest)**

![Study workflow diagram showing WordNet lookup, a personal word list, and scheduled review](docs/study-workflow.svg)

**Design decision.** I separated the read-only WordNet dictionary from the writable SQLite database for study progress. Lookup and flashcard scheduling work locally. Optional Gemini feedback for spoken answers requires internet access and a user-supplied API key.


## Features

### Core Vocabulary Engine
- **WordNet-powered lookup** — 155,000+ English words with definitions, examples, synonyms, and antonyms sourced from the Princeton WordNet database
- **Batch word import** — add one word or dozens at once (comma-separated or one per line)
- **Duplicate detection** — silently skips words already in your list
- **6-tier status tracking** — New → Learning → Weak → Familiar → Strong → Mastered

### Spaced Repetition Review
- **Flashcard review** with flip animation (front: word; back: definition + synonyms + antonyms)
- **4-button rating** — Again / Hard / Good / Easy with fixed-interval scheduling
- **Automatic status progression** — word status updates after every rating
- **Session summary** — breakdown of today's ratings after each session

### Spoken Review (Voice)
- **Microphone-based answer entry** — speak your definition or example sentence instead of typing
- **Two modes**: Spoken Meaning (define the word) and Spoken Sentence (use it in a sentence)
- **Live speech-to-text** via Android's native SpeechRecognizer — works offline on modern devices

### AI Validation (optional, requires internet)
- **Gemini API integration** — AI reads your spoken answer and grades it: Correct / Almost / Wrong
- **Score out of 100** with written feedback and a suggested better answer
- **Auto-grade or override** — accept the AI's suggested grade or grade manually
- **AI feedback stored** in review history for later review
- **Works with any model** — configurable model name (default: `gemini-2.5-flash-lite`)

### Word Detail & History
- Full WordNet data per word: all senses grouped by part-of-speech, with examples and antonyms
- Complete review history with ratings and AI feedback per entry
- Manual status override
- Delete word with confirmation

### Stats & Progress
- Status breakdown across your entire word list
- Reviews completed today and all-time
- Voice reviews and AI-checked counts
- Progress bar for AI validation coverage

### Settings
- Configurable review session size
- AI validation toggle with API key management (stored in Android Keystore)
- Gemini model name override
- One-tap connection test with specific error messages (quota, auth, model not found)
- JSON export of your full word list

---

## Tech Stack

| Layer | Technology |
|---|---|
| Framework | Flutter 3.41.9 / Dart 3.11.5 |
| Platform | Android only (sideloaded APK) |
| UI | Material 3, custom theme |
| State management | `provider` ^6.1.2 |
| Local database | `sqflite` ^2.3.3 (two separate DBs) |
| Reference dictionary | Princeton WordNet (SQLite, 47 MB) |
| Speech recognition | `speech_to_text` ^7.0.0 (Android native) |
| AI validation | Gemini REST API via `http` ^1.0.0 (raw POST, no SDK) |
| Secure key storage | `flutter_secure_storage` ^9.2.2 (Android Keystore) |
| Preferences | `shared_preferences` ^2.3.3 |

---

## Architecture

```
lib/
├── main.dart                          # App entry, DB init, provider setup
├── app.dart                           # MaterialApp, theme, bottom navigation
│
├── core/
│   ├── constants/
│   │   ├── ai_constants.dart          # Gemini model, timeouts, thresholds
│   │   ├── app_colors.dart            # Colour palette
│   │   └── review_mode.dart           # ReviewMode enum (flashcard / spoken)
│   └── services/
│       ├── ai_prompt_builder.dart     # Builds structured prompts for Gemini
│       ├── gemini_validation_service.dart  # Raw HTTP Gemini client
│       ├── settings_storage_service.dart   # Reads/writes all settings
│       ├── spaced_repetition_service.dart  # SM-2 interval logic
│       └── speech_recognition_service.dart # Wraps speech_to_text
│
├── data/
│   ├── database/
│   │   ├── wordnet_database.dart      # Opens WordNet DB (read-only, copy-on-first-launch)
│   │   └── user_database.dart         # Creates / migrates app DB
│   ├── models/
│   │   ├── ai_validation_result.dart  # AI grade + feedback + JSON serialisation
│   │   ├── review_history.dart        # One review event
│   │   ├── user_word.dart             # A word in the user's list + flashcard state
│   │   ├── word_sense.dart            # One WordNet sense
│   │   └── wordnet_entry.dart         # One POS group from WordNet
│   └── repositories/
│       ├── review_history_repository.dart
│       ├── user_word_repository.dart
│       └── wordnet_repository.dart
│
├── providers/
│   └── user_word_provider.dart        # Word list state, due-card count
│
└── screens/
    ├── home/          home_screen.dart
    ├── add_words/     add_words_screen.dart
    ├── word_list/     word_list_screen.dart
    ├── review/        review_screen.dart        (flashcard mode)
    ├── spoken_review/ spoken_review_screen.dart (voice + AI mode)
    ├── word_detail/   word_detail_screen.dart
    ├── stats/         stats_screen.dart
    └── settings/      settings_screen.dart
```

### Database design

Two completely separate SQLite files:

| Database | File | Mode | Contents |
|---|---|---|---|
| **WordNet** | `wordnet_app.db` (47 MB, bundled asset) | Read-only | 155k words, definitions, examples, synonyms, antonyms |
| **App DB** | `lexicoach_app.db` (created at runtime) | Read-write | `gre_words`, `flashcards`, `review_history` |

The WordNet DB is copied from app assets to the device's documents directory on first launch (one-time, ~2–3 seconds), then opened directly by `sqflite` on every subsequent launch.

### Spaced repetition

Fixed intervals from the most recent review:

| Rating | Next review |
|---|---|
| Again | Next day |
| Hard | Next day |
| Good | +3 days |
| Easy | +7 days |

Word status advances through: **New → Learning → Weak → Familiar → Strong → Mastered** based on rating history.

### Gemini AI integration

The AI client is a **raw HTTP POST** — not the `google_generative_ai` SDK. This gives complete visibility into HTTP status codes and error bodies, and works with any model string including `gemini-2.5-flash-lite`.

```
POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={apiKey}
Content-Type: application/json
{ "contents": [{ "parts": [{ "text": "<structured prompt>" }] }] }
```

The API key is stored in Android Keystore via `flutter_secure_storage` — never in source code, SharedPreferences, or logcat output (masked to `AIza****last4` in debug logs).

---

## Download & Install (Pre-built APK)

A ready-to-install APK is available on the [Releases page](https://github.com/Codes-Ananya/GRE-LexiCoach/releases/latest) — no build tools required.

**Direct download:** [app-release.apk](https://github.com/Codes-Ananya/GRE-LexiCoach/releases/latest/download/app-release.apk)

**To install:**
1. Download the APK to your Android device
2. Go to **Settings → Apps → Install unknown apps** and allow installs from your browser or file manager
3. Open the downloaded APK and tap **Install**

> Tested on Samsung Galaxy S21+ (Android 14). Requires Android 5.0 (API 21) or higher.

---

## Building from Source

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) 3.x
- Android SDK (API 21+)
- Java 17+

### Setup

```bash
# Clone the repository
git clone https://github.com/Codes-Ananya/GRE-LexiCoach.git
cd GRE-LexiCoach/gre_lexicoach_app

# Install dependencies
flutter pub get

# Verify setup
flutter doctor
flutter analyze
```

> **Note on the WordNet database:** `assets/db/wordnet_app.db` (47 MB) is tracked with Git LFS. Run `git lfs pull` after cloning if the file is a pointer stub.

### Build release APK

```bash
flutter build apk --release
# Output: build/app/outputs/flutter-apk/app-release.apk
```

### Sideload to device

```bash
# Find device serial (if multiple connected)
adb devices

# Install
adb -s <device-serial> install -r build/app/outputs/flutter-apk/app-release.apk
```

---

## Configuration

### AI Validation (optional)

1. Get a free Gemini API key at [aistudio.google.com/app/apikey](https://aistudio.google.com/app/apikey)
2. In the app: **Settings → AI Validation**
3. Enter your API key and model name (default: `gemini-2.5-flash-lite`)
4. Tap **Save**, then **Test Connection**

The free tier provides generous daily quota for personal use. The app shows specific quota/auth/model error messages if the test fails.

> **Security:** The API key is stored exclusively in Android Keystore. It is never written to SharedPreferences, logcat, or any file.

---

## Project Structure (top level)

```
GRE-LexiCoach/
├── gre_lexicoach_app/          # Flutter application
│   ├── assets/db/              # WordNet SQLite database (bundled)
│   ├── lib/                    # Dart source code
│   ├── android/                # Android project files
│   ├── pubspec.yaml
│   └── README.md
└── IMPLEMENTATION_PLAN.md      # Original design document (6-phase plan)
```

---

## Implementation Phases

The app was built across six phases, each producing a fully working build:

| Phase | Scope | Status |
|---|---|---|
| 1 | Project scaffold + WordNet lookup | ✅ Complete |
| 2 | App database + Add Words screen | ✅ Complete |
| 3 | Flashcard review + Spaced repetition | ✅ Complete |
| 4 | Word Detail + Home screen | ✅ Complete |
| 5 | Stats + Settings + Polish | ✅ Complete |
| 6 | Voice review + Gemini AI validation | ✅ Complete |

See [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) for the full design document.

---

## Privacy

This is a **fully offline, single-user, private app**. No data is sent to any server except:
- Gemini API calls when AI validation is enabled (opt-in, configurable, can be disabled)

No analytics, no crash reporting, no account required.

---

*Built for daily GRE vocabulary practice. Not affiliated with ETS, Princeton University, or Google.*
