# GRE LexiCoach — Implementation Plan

> **Target:** Private Android app, sideloaded only. No Play Store. No cloud.  
> **Stack:** Flutter (Dart) + local SQLite (WordNet read-only + separate app DB)  
> **Current state:** WordNet DB ready at `reference_db/wordnet_app.db` (47.5 MB, 155k words). Flutter project folder exists but is empty.

---

## Table of Contents

1. [Folder Structure](#1-folder-structure)
2. [Packages Needed](#2-packages-needed)
3. [Database Strategy](#3-database-strategy)
4. [App Database Schema](#4-app-database-schema)
5. [WordNet Lookup Approach](#5-wordnet-lookup-approach)
6. [Screens](#6-screens)
7. [Models](#7-models)
8. [Services](#8-services)
9. [Phased Build Plan](#9-phased-build-plan)
10. [Testing Checklist](#10-testing-checklist)
11. [Common Risks](#11-common-risks)
12. [Next Prompts for Implementation](#12-next-prompts-for-implementation)

---

## 1. Folder Structure

```
gre_lexicoach_app/
├── android/                         # Android-specific config (auto-generated)
├── assets/
│   └── db/
│       └── wordnet_app.db           # Copy of WordNet DB shipped with the app
├── lib/
│   ├── main.dart                    # App entry point
│   ├── app.dart                     # MaterialApp setup, theme, routes
│   │
│   ├── core/
│   │   ├── constants/
│   │   │   ├── app_colors.dart      # Color palette
│   │   │   ├── app_strings.dart     # All UI text strings
│   │   │   └── app_theme.dart       # ThemeData definition
│   │   └── utils/
│   │       ├── word_normalizer.dart # Lowercase, trim, strip punctuation
│   │       └── date_utils.dart      # Unix timestamp helpers
│   │
│   ├── data/
│   │   ├── models/
│   │   │   ├── word_sense.dart      # One sense: definition, examples, synonyms, antonyms
│   │   │   ├── wordnet_entry.dart   # One POS group: word + partOfSpeech + list of senses
│   │   │   ├── gre_word.dart        # My personal GRE word record
│   │   │   ├── flashcard.dart       # Spaced-repetition state for one word
│   │   │   └── review_log.dart      # One review event (again/hard/good/easy)
│   │   │
│   │   ├── database/
│   │   │   ├── wordnet_database.dart   # Opens wordnet_app.db read-only, raw queries
│   │   │   └── app_database.dart       # Opens/creates app.db, handles migrations
│   │   │
│   │   └── repositories/
│   │       ├── wordnet_repository.dart    # WordNet lookup logic, returns WordnetEntry list
│   │       ├── gre_word_repository.dart   # CRUD for gre_words table
│   │       ├── flashcard_repository.dart  # CRUD + due-card queries for flashcards table
│   │       └── stats_repository.dart      # Aggregation queries for the Stats screen
│   │
│   ├── providers/
│   │   ├── wordnet_provider.dart       # Exposes WordNet lookup state
│   │   ├── gre_word_provider.dart      # Word list state
│   │   ├── flashcard_provider.dart     # Review session state
│   │   └── stats_provider.dart         # Stats aggregation state
│   │
│   └── screens/
│       ├── home/
│       │   └── home_screen.dart
│       ├── add_words/
│       │   ├── add_words_screen.dart
│       │   └── word_preview_card.dart   # Preview before saving
│       ├── word_list/
│       │   ├── word_list_screen.dart
│       │   └── word_list_tile.dart
│       ├── flashcard_review/
│       │   ├── review_screen.dart
│       │   └── flashcard_widget.dart
│       ├── word_detail/
│       │   └── word_detail_screen.dart
│       ├── stats/
│       │   └── stats_screen.dart
│       └── settings/
│           └── settings_screen.dart
│
├── test/
│   ├── wordnet_lookup_test.dart
│   ├── spaced_repetition_test.dart
│   └── word_normalizer_test.dart
│
└── pubspec.yaml
```

> **Note on the WordNet DB asset:** The file is 47.5 MB. Flutter bundles assets inside the APK. On first launch the app copies it from assets to the device's internal storage and opens it from there. This is the standard approach for large SQLite assets in Flutter — it keeps the DB accessible by sqflite.

---

## 2. Packages Needed

Add these to `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter

  # SQLite — the only database driver needed
  sqflite: ^2.3.3

  # Locate device file paths (for copying the DB asset)
  path_provider: ^2.1.3

  # Dart path manipulation utilities
  path: ^1.9.0

  # State management — simple and beginner-friendly
  provider: ^6.1.2

  # Simple key-value settings storage (review batch size, theme, etc.)
  shared_preferences: ^2.3.1

  # Date/time formatting for display
  intl: ^0.19.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^4.0.0
```

**Why these choices (and what was skipped):**

| Decision | Reason |
|---|---|
| `sqflite` only | Both DBs are SQLite; one package handles both |
| `provider` not Riverpod/Bloc | Simplest for a beginner; easy to replace later |
| No HTTP package | App is fully offline; no network calls in Phase 1–4 |
| No `flutter_card_swiper` | Custom flip card is ~30 lines; no extra dependency needed |
| No `isar` or `hive` | sqflite is sufficient and matches the existing DB tech |

---

## 3. Database Strategy

### Two completely separate database files

| Database | File name | Location | Mode |
|---|---|---|---|
| **WordNet** (reference) | `wordnet_app.db` | Copied from assets to `getApplicationDocumentsDirectory()` on first launch | **Read-only** |
| **App DB** (my data) | `lexicoach_app.db` | Created fresh in `getApplicationDocumentsDirectory()` | Read-write |

### First-launch DB copy flow

```
App starts
  └─ Check if wordnet_app.db exists in documents directory
       ├─ NO → Copy from assets/db/wordnet_app.db (one-time, ~2–3 seconds on first launch)
       └─ YES → Skip copy, open directly
```

A `SharedPreference` flag (`wordnet_db_ready: true`) prevents re-copying on every launch.

### Why not keep the DB in assets permanently?

Flutter's asset system treats files as read-only blobs. `sqflite` requires a real file path on the filesystem. The copy-on-first-launch pattern is the standard Flutter solution.

---

## 4. App Database Schema

```sql
-- My personal GRE word list
CREATE TABLE gre_words (
  id              INTEGER PRIMARY KEY AUTOINCREMENT,
  word            TEXT    NOT NULL UNIQUE,
  normalized_word TEXT    NOT NULL,
  added_at        INTEGER NOT NULL,   -- Unix timestamp (milliseconds)
  status          TEXT    NOT NULL DEFAULT 'new'
  -- status values: new | learning | weak | familiar | strong | mastered
);

-- Flashcard: spaced-repetition state per word
CREATE TABLE flashcards (
  id                  INTEGER PRIMARY KEY AUTOINCREMENT,
  word_id             INTEGER NOT NULL REFERENCES gre_words(id) ON DELETE CASCADE,
  primary_definition  TEXT,           -- first sense definition, cached here for speed
  all_senses_json     TEXT NOT NULL,  -- full JSON snapshot from WordNet at time of adding
  interval_days       INTEGER NOT NULL DEFAULT 0,   -- current SRS interval
  ease_factor         REAL    NOT NULL DEFAULT 2.5, -- multiplier (SM-2 style, for Phase 2+)
  next_review_at      INTEGER NOT NULL,  -- Unix timestamp; due when <= NOW
  last_reviewed_at    INTEGER,           -- NULL until first review
  review_count        INTEGER NOT NULL DEFAULT 0
);

-- History of every review action
CREATE TABLE review_logs (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  flashcard_id  INTEGER NOT NULL REFERENCES flashcards(id) ON DELETE CASCADE,
  reviewed_at   INTEGER NOT NULL,  -- Unix timestamp
  rating        TEXT    NOT NULL   -- again | hard | good | easy
);

-- Indexes
CREATE INDEX idx_flashcards_word_id      ON flashcards(word_id);
CREATE INDEX idx_flashcards_next_review  ON flashcards(next_review_at);
CREATE INDEX idx_review_logs_card        ON review_logs(flashcard_id);
CREATE INDEX idx_gre_words_status        ON gre_words(status);
```

### Word status progression rules

Status is updated automatically after each review based on this logic:

| Current Status | Rating received → New Status |
|---|---|
| `new` | any rating → `learning` |
| `learning` | again → `learning`, hard → `weak`, good → `familiar`, easy → `familiar` |
| `weak` | again → `weak`, hard → `weak`, good → `familiar`, easy → `familiar` |
| `familiar` | again → `weak`, hard → `familiar`, good → `strong`, easy → `strong` |
| `strong` | again → `familiar`, hard → `strong`, good → `mastered`, easy → `mastered` |
| `mastered` | again → `familiar`, hard → `strong`, good → `mastered`, easy → `mastered` |

---

## 5. WordNet Lookup Approach

### Normalization

Before any lookup, normalize the input word:
1. Lowercase
2. Trim whitespace
3. Strip leading/trailing punctuation

Example: `"  Laconic! "` → `"laconic"`

### SQL query sequence

**Step 1 — Find matching word rows (handles multiple parts of speech):**

```sql
SELECT id, word, normalized_word, part_of_speech
FROM words
WHERE normalized_word = ?
```

This returns 1–3 rows (e.g., "aberrant" returns both adjective and noun rows).

**Step 2 — For each word row, fetch all senses:**

```sql
SELECT id, synset_id, sense_number, definition
FROM senses
WHERE word_id = ?
ORDER BY sense_number ASC
```

**Step 3 — For each sense, fetch examples, synonyms, antonyms in parallel:**

```sql
-- Examples
SELECT example_text FROM examples WHERE sense_id = ?

-- Synonyms
SELECT synonym FROM synonyms WHERE sense_id = ?

-- Antonyms
SELECT antonym FROM antonyms WHERE sense_id = ?
```

### Display rule

- **Primary meaning** = first sense of the most common part-of-speech group
- **Collapsed by default:** show only the primary meaning on the flashcard and word list
- **Expandable:** "Show X more meanings" reveals all senses and other POS groups

### Words not found in WordNet

Some very rare or specialized words may not be in the database. The app should:
1. Show a "Not found in WordNet" message
2. Still allow the user to save the word manually with a custom definition (Phase 2 enhancement)

---

## 6. Screens

### 6.1 Home Screen

**Purpose:** Quick overview and the main entry into review.

**Shows:**
- Words due for review today (count + "Start Review" button)
- Total words added
- Words by status (horizontal bar or row of colored chips)
- Last review date
- Quick "Add Words" shortcut button

### 6.2 Add Words Screen

**Purpose:** Enter one or many words at once.

**Flow:**
1. User types words (one per line, or comma-separated)
2. Tap "Look Up" — app normalizes each word and queries WordNet
3. Results preview: each word shown as a card with primary definition and POS badge
4. Words not found shown with a warning badge
5. User taps "Save All" to save all found words
6. Duplicate words (already in list) are flagged and skipped

**Input box supports:**
- Single word: `laconic`
- Multiple words: `laconic, obdurate, equivocal` or one per line

### 6.3 Word List Screen

**Purpose:** Browse all added GRE words.

**Features:**
- Searchable by word text
- Filterable by status (chips: All / New / Learning / Weak / Familiar / Strong / Mastered)
- Each tile shows: word, POS badge, status badge, next review date
- Tap to open Word Detail screen

### 6.4 Flashcard Review Screen

**Purpose:** Core revision loop.

**Flow:**
1. Load all cards due today (next_review_at <= now), shuffled
2. Show word on front of card
3. User taps "Show Meaning"
4. Reveal: primary definition, POS, 2–3 synonyms
5. User taps one of four buttons: **Again / Hard / Good / Easy**
6. Next card loads
7. Session ends when queue is empty → show summary (cards reviewed, breakdown by rating)

**Rating → interval mapping (Phase 1 fixed intervals):**

| Button | Next Review |
|---|---|
| **Again** | +10 minutes (review again same session or in ~1 hour) |
| **Hard** | +1 day |
| **Good** | +3 days |
| **Easy** | +7 days |

### 6.5 Word Detail Screen

**Purpose:** Full reference card for one word.

**Shows:**
- Word, normalized form, POS badge
- Status badge (editable via dropdown)
- Next review date
- All senses, each with: definition, examples, synonyms, antonyms
- Review history (last 5 entries)
- "Delete word" option (with confirmation)

### 6.6 Stats Screen

**Purpose:** Track progress over time.

**Shows:**
- Total words by status (bar chart or colored count grid)
- Reviews done today / this week
- Current review streak (consecutive days)
- Most recently reviewed words
- Accuracy breakdown (% Easy + Good vs. Again + Hard)

### 6.7 Settings Screen

**Purpose:** App preferences.

**Options:**
- Max cards per review session (default: 20)
- Show synonyms on flashcard front (toggle)
- Theme: Light / Dark / System
- About section (app version, DB word count)

---

## 7. Models

### `WordSense` (data/models/word_sense.dart)

```
synsetId: String
senseNumber: int
definition: String
examples: List<String>
synonyms: List<String>
antonyms: List<String>
```

### `WordnetEntry` (data/models/wordnet_entry.dart)

```
word: String
normalizedWord: String
partOfSpeech: String           // "noun", "verb", "adjective", "adverb"
senses: List<WordSense>
```
Helper getter: `primarySense` → `senses.first`

### `GreWord` (data/models/gre_word.dart)

```
id: int?
word: String
normalizedWord: String
addedAt: DateTime
status: WordStatus             // enum: new, learning, weak, familiar, strong, mastered
```

### `Flashcard` (data/models/flashcard.dart)

```
id: int?
wordId: int
primaryDefinition: String
allSensesJson: String          // serialized List<WordnetEntry>
intervalDays: int
easeFactor: double
nextReviewAt: DateTime
lastReviewedAt: DateTime?
reviewCount: int
```
Helper getter: `isDueNow` → `nextReviewAt.isBefore(DateTime.now())`

### `ReviewLog` (data/models/review_log.dart)

```
id: int?
flashcardId: int
reviewedAt: DateTime
rating: ReviewRating           // enum: again, hard, good, easy
```

### Enums

```dart
// lib/core/constants/enums.dart
enum WordStatus { newWord, learning, weak, familiar, strong, mastered }
enum ReviewRating { again, hard, good, easy }
```

---

## 8. Services

### `WordLookupService` (data/repositories/wordnet_repository.dart)

Wraps the raw WordNet DB queries. Public interface:

```
Future<List<WordnetEntry>> lookupWord(String rawWord)
Future<List<WordnetEntry>> lookupMany(List<String> rawWords)
```

Internally: normalize → query words → query senses → query examples/synonyms/antonyms in batch.

### `SpacedRepetitionService` (a plain Dart class, no DB access)

Pure logic — no async, no DB. Input: current flashcard + rating chosen. Output: updated interval and next review date.

```
Flashcard applyRating(Flashcard card, ReviewRating rating)
```

Phase 1 fixed-interval logic (can be upgraded to SM-2 in Phase 3):

```
again → interval = 0,  nextReview = now + 10 minutes
hard  → interval = 1,  nextReview = now + 1 day
good  → interval = 3,  nextReview = now + 3 days
easy  → interval = 7,  nextReview = now + 7 days
```

### `WordStatusService` (a plain Dart class)

Pure logic. Input: current status + rating. Output: new status.

```
WordStatus computeNewStatus(WordStatus current, ReviewRating rating)
```

Uses the status transition table from Section 4.

### `StatsRepository` (data/repositories/stats_repository.dart)

Aggregation queries against the app DB:

```
Future<Map<WordStatus, int>> wordCountsByStatus()
Future<int> reviewsTodayCount()
Future<int> currentStreak()        // consecutive days with at least 1 review
Future<List<ReviewLog>> recentLogs(int limit)
```

---

## 9. Phased Build Plan

Each phase produces a working, testable build.

---

### Phase 1 — Project scaffold + WordNet lookup

**Goal:** Flutter project runs on device and can look up any word in WordNet.

**Tasks:**
1. Run `flutter create gre_lexicoach_app` inside `D:\app\GRE-Lexicoach\`
2. Add all packages to `pubspec.yaml`
3. Copy `wordnet_app.db` to `assets/db/` and register it in `pubspec.yaml`
4. Write `WordnetDatabase` class: first-launch copy logic + read-only open
5. Write `word_normalizer.dart`
6. Write `WordnetRepository`: all 4 SQL queries
7. Write `WordnetEntry`, `WordSense` models with `fromMap()` constructors
8. Write a temporary debug screen that lets you type a word and see the raw lookup result
9. Unit test: `wordnet_lookup_test.dart` — test "laconic", "obdurate", "equivocal"

**Deliverable:** You can type "laconic" and see its definition on screen.

---

### Phase 2 — App database + Add Words screen

**Goal:** You can add GRE words and they are saved locally.

**Tasks:**
1. Write `AppDatabase` class with `onCreate` SQL and migration support
2. Write all three table creation scripts
3. Write `GreWordRepository`: insert, getAll, getByWord, delete
4. Write `FlashcardRepository`: insert (from WordnetEntry), getById
5. Write `GreWord`, `Flashcard` models
6. Build Add Words screen: text input → lookup preview → save
7. Handle duplicate detection (word already in gre_words)
8. Handle "not found in WordNet" case gracefully
9. Build Word List screen: shows all saved words, status badge, search bar
10. Integration test: add "laconic" → verify it appears in word list

**Deliverable:** You can add words and see them in a scrollable list.

---

### Phase 3 — Flashcard Review screen + Spaced Repetition

**Goal:** You can do a full review session with the four rating buttons.

**Tasks:**
1. Write `SpacedRepetitionService` (pure logic, no DB)
2. Write `WordStatusService` (pure logic, no DB)
3. Write `FlashcardProvider`: loads due cards, manages session state
4. Build Flashcard Review screen: front face (word), back face (definition + synonyms)
5. Implement flip animation (AnimatedSwitcher or AnimationController)
6. Wire up Again/Hard/Good/Easy buttons: call SRS service → update flashcard in DB → advance to next card
7. Build session-end summary screen
8. Update `gre_words.status` after each review via `WordStatusService`
9. Unit test: `spaced_repetition_test.dart` — test all four rating paths

**Deliverable:** Full review loop works end-to-end.

---

### Phase 4 — Word Detail screen + Home screen

**Goal:** App feels complete and usable day-to-day.

**Tasks:**
1. Build Word Detail screen: all senses expanded, review history, delete
2. Build Home screen: due-card count, status summary, last review date
3. Connect Word List tiles to Word Detail screen (navigation)
4. Add bottom navigation bar (Home / Add / List / Review)
5. Polish flashcard flip animation
6. Add "next review" date display to Word List tiles

**Deliverable:** All core screens functional and connected.

---

### Phase 5 — Stats screen + Settings + Polish

**Goal:** Production-quality personal app.

**Tasks:**
1. Write `StatsRepository` aggregation queries
2. Build Stats screen: status bar chart, streak, today's reviews
3. Build Settings screen: session size, theme, about
4. Implement dark/light theme toggle using `ThemeMode`
5. Persist settings via `shared_preferences`
6. Add empty-state UI for Word List and Review (when no words / no cards due)
7. Add loading spinners during DB operations
8. Final end-to-end test across all screens

**Deliverable:** Fully polished app ready for daily use.

---

### Phase 6 (Future) — AI features

Deferred by design. Do not build in Phases 1–5.

- Microphone permission + speech-to-text
- Gemini API integration for spoken meaning validation
- AI scoring of user's example sentence
- Possibly: AI-generated mnemonic hints per word

---

## 10. Testing Checklist

### Unit tests (write alongside each phase)

- [ ] `word_normalizer_test`: "  Laconic! " → "laconic", "VERBOSE" → "verbose"
- [ ] `wordnet_lookup_test`: "laconic" returns 1 adjective sense; "aberrant" returns adjective + noun
- [ ] `spaced_repetition_test`: Again → 10 min, Hard → 1 day, Good → 3 days, Easy → 7 days
- [ ] `word_status_test`: all status transition combinations from the table in Section 4
- [ ] `date_utils_test`: timestamp round-trip, "due today" logic

### Manual device tests

- [ ] First launch: WordNet DB copies without error (check logcat)
- [ ] Second launch: DB is not re-copied (flag check works)
- [ ] Add single word: "laconic" → preview shows definition → save → appears in list
- [ ] Add multiple words: "obdurate, equivocal, prosaic" → all 3 saved
- [ ] Add duplicate word: "laconic" again → flagged, not double-saved
- [ ] Add unknown word: "xyzfoo123" → shows "not found" gracefully
- [ ] Review session: tap "Show Meaning" reveals definition
- [ ] Rating "Again" brings card back in same session
- [ ] Rating "Easy" sets next review to 7 days out
- [ ] Word status updates correctly after ratings
- [ ] Word Detail shows all senses for "equivocal" (3 senses expected)
- [ ] Delete word: removed from list and flashcards table
- [ ] Dark mode toggle: no UI overflow or broken colors
- [ ] Settings: change session size to 5, verify only 5 cards in next session

---

## 11. Common Risks

### Risk 1: WordNet DB copy is slow on first launch

**Problem:** 47.5 MB copy from assets takes 2–4 seconds. If the user taps things before it finishes, they may see errors.

**Mitigation:** Show a full-screen loading screen with a progress message ("Setting up dictionary for the first time…") while the copy runs. Do this in a `FutureBuilder` before the main app loads.

---

### Risk 2: Word has no entry in WordNet

**Problem:** Some GRE words (especially proper nouns or highly specialized terms) may not be in the WordNet DB.

**Mitigation:** Show a clear "Not found in dictionary" message with an option to save the word anyway with an empty definition (user can manually add notes later in Phase 4+).

---

### Risk 3: Word has too many senses (cluttered UI)

**Problem:** Common words like "run" or "set" have 30+ senses in WordNet.

**Mitigation:** Display only the first 3 senses by default, with a "Show all X meanings" expand button. The flashcard uses only the primary (first) sense.

---

### Risk 4: Multiple parts-of-speech for the same word

**Problem:** "aberrant" is both an adjective and a noun. Which POS goes on the flashcard?

**Mitigation:** Use the first row returned (WordNet ordering reflects frequency). Show POS as a chip. In Word Detail, show all POS groups in separate sections.

---

### Risk 5: App DB schema changes during development

**Problem:** If you add a column mid-development, old installs may crash.

**Mitigation:** Always increment `SCHEMA_VERSION` in `AppDatabase` and write a migration in `onUpgrade`. Even for personal use, this avoids having to reinstall from scratch every time.

---

### Risk 6: Large `all_senses_json` field in flashcards table

**Problem:** Storing the full JSON snapshot for every word may be slightly redundant.

**Mitigation:** Acceptable for a personal app with a few hundred words max. The benefit is that Word Detail can render without re-querying WordNet every time. If performance becomes an issue, remove the cache and query live.

---

### Risk 7: `sqflite` concurrent access

**Problem:** Opening two connections to the same DB file can cause locking issues.

**Mitigation:** Use a singleton pattern for both `WordnetDatabase` and `AppDatabase`. Open the DB once at app start and reuse the same connection.

---

## 12. Next Prompts for Implementation

Use these prompts in order. Each one maps to a phase.

---

### Prompt 1 — Phase 1: Project Setup

```
We are building the GRE LexiCoach Flutter Android app described in IMPLEMENTATION_PLAN.md.

Start Phase 1.

The Flutter project folder already exists at D:\app\GRE-Lexicoach\gre_lexicoach_app but is empty.
The WordNet DB is at D:\app\GRE-Lexicoach\reference_db\wordnet_app.db.

Tasks for Phase 1:
1. Initialize the Flutter project (run flutter create)
2. Set up pubspec.yaml with all packages from the plan
3. Copy wordnet_app.db to assets/db/ and register the asset
4. Create the folder structure under lib/ as defined in the plan
5. Implement WordnetDatabase singleton (first-launch copy + read-only open)
6. Implement word_normalizer.dart
7. Implement WordnetRepository with all 4 queries
8. Implement WordSense and WordnetEntry models with fromMap() constructors
9. Add a temporary debug screen: type a word, tap Lookup, see raw results
10. Add unit tests for the normalizer and WordNet lookup

Do not build any other screens yet. Just make the lookup work and verified.
```

---

### Prompt 2 — Phase 2: App DB + Add Words

```
Phase 1 is complete. The WordNet lookup works.

Now implement Phase 2 from IMPLEMENTATION_PLAN.md:
1. AppDatabase singleton with full schema (gre_words, flashcards, review_logs, indexes)
2. GreWord and Flashcard models with fromMap() / toMap()
3. GreWordRepository: insert, getAll, getByNormalizedWord, delete
4. FlashcardRepository: insertFromWordnetEntry, getById, getCardsDueNow
5. Add Words screen: multi-word input → WordNet lookup preview cards → Save All
6. Duplicate detection when saving
7. Word List screen: scrollable list with status badge, POS badge, search bar
8. Navigation between screens using Navigator and bottom nav bar

Connect Add Words and Word List to the app's main navigation.
```

---

### Prompt 3 — Phase 3: Flashcard Review + SRS

```
Phase 2 is complete. Words can be added and listed.

Now implement Phase 3 from IMPLEMENTATION_PLAN.md:
1. SpacedRepetitionService: pure Dart class, applyRating() method, fixed intervals
2. WordStatusService: pure Dart class, computeNewStatus() method, full transition table
3. FlashcardProvider: load due cards, manage session index and state
4. Flashcard Review screen:
   - Front: word + POS chip
   - Back: primary definition + synonyms (2-3) + antonyms (if any)
   - Flip animation using AnimatedSwitcher
   - Again / Hard / Good / Easy buttons (visible only on back face)
5. Session-end summary screen
6. After each rating: update flashcard in DB, update gre_word status in DB
7. Unit tests for SpacedRepetitionService and WordStatusService
```

---

### Prompt 4 — Phase 4: Word Detail + Home Screen

```
Phase 3 is complete. The review loop works.

Now implement Phase 4 from IMPLEMENTATION_PLAN.md:
1. Word Detail screen:
   - Shows all senses grouped by POS
   - Each sense: definition, examples, synonyms, antonyms
   - Status chip (tappable to change manually)
   - Next review date
   - Last 5 review log entries
   - Delete word button with confirmation dialog
2. Home screen:
   - Due-cards count + Start Review button
   - Status summary row (count per status as colored chips)
   - Total words added
   - Quick Add Words button
3. Wire Word List tiles → Word Detail screen
4. Bottom navigation bar: Home / Add / List / Review (4 tabs)
5. Replace the debug lookup screen with the real Home screen as the default route
```

---

### Prompt 5 — Phase 5: Stats + Settings + Polish

```
Phase 4 is complete. All main screens are functional.

Now implement Phase 5 from IMPLEMENTATION_PLAN.md:
1. StatsRepository: wordCountsByStatus(), reviewsTodayCount(), currentStreak(), recentLogs()
2. Stats screen: status breakdown, reviews today, streak, recent activity
3. Settings screen: session size (shared_prefs), theme toggle (light/dark/system), about section
4. AppTheme: define both light and dark ThemeData
5. ThemeProvider: reads from shared_prefs, notifies listeners
6. Empty states: Word List (no words yet), Review screen (no cards due), Stats (no history)
7. Loading indicators for all async DB operations
8. Final manual test of all items in the Testing Checklist from the plan
```

---

*End of IMPLEMENTATION_PLAN.md*
