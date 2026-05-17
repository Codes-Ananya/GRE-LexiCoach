import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/ai_constants.dart';

/// Persistent storage for user-configurable app settings.
///
/// Two backends are used:
///   • FlutterSecureStorage — Android Keystore–backed encrypted storage for
///     the Gemini API key (sensitive).
///   • SharedPreferences — plain key-value storage for non-sensitive settings
///     (model name, AI toggle, last test status).
///
/// IMPORTANT — personal / sideloaded use only:
///   The API key is stored in Android's EncryptedSharedPreferences (via
///   FlutterSecureStorage). On a rooted device the key COULD be extracted,
///   but for a personal sideloaded app this is an acceptable trade-off.
///   Never commit your API key to source control or share the APK.
class SettingsStorageService {
  SettingsStorageService._();

  /// Singleton — use this throughout the app.
  static final SettingsStorageService instance = SettingsStorageService._();

  // API key uses secure storage (Android Keystore).
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      // Uses EncryptedSharedPreferences on Android 6+ (API 23+).
      // Falls back to Keystore-wrapped keys on older versions.
      encryptedSharedPreferences: true,
    ),
  );

  // ---------------------------------------------------------------------------
  // API Key (secure storage)
  // ---------------------------------------------------------------------------

  /// Returns the saved Gemini API key, or null if not yet set.
  Future<String?> getApiKey() async {
    try {
      return await _secureStorage.read(key: AiConstants.keyApiKey);
    } catch (e) {
      debugPrint('[Settings] getApiKey error: $e');
      return null;
    }
  }

  /// Save [key] into secure storage.
  /// Trims whitespace so copy-paste mistakes don't cause hard-to-debug errors.
  Future<void> saveApiKey(String key) async {
    try {
      await _secureStorage.write(key: AiConstants.keyApiKey, value: key.trim());
    } catch (e) {
      debugPrint('[Settings] saveApiKey error: $e');
    }
  }

  /// Remove the saved API key and disable AI validation.
  Future<void> clearApiKey() async {
    try {
      await _secureStorage.delete(key: AiConstants.keyApiKey);
      await setAiEnabled(false);
    } catch (e) {
      debugPrint('[Settings] clearApiKey error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Model name (SharedPreferences)
  // ---------------------------------------------------------------------------

  Future<String> getModelName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AiConstants.keyModelName) ??
        AiConstants.defaultModelName;
  }

  Future<void> saveModelName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AiConstants.keyModelName, name.trim());
  }

  // ---------------------------------------------------------------------------
  // AI enabled toggle
  // ---------------------------------------------------------------------------

  Future<bool> isAiEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(AiConstants.keyAiEnabled) ?? false;
  }

  Future<void> setAiEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AiConstants.keyAiEnabled, enabled);
  }

  // ---------------------------------------------------------------------------
  // Last test result (SharedPreferences)
  // ---------------------------------------------------------------------------

  /// Record the outcome of the most recent "Test API Key" attempt.
  Future<void> saveTestResult({required bool success}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AiConstants.keyLastTestStatus, success);
    await prefs.setString(
        AiConstants.keyLastTestAt, DateTime.now().toIso8601String());
  }

  Future<bool?> getLastTestStatus() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(AiConstants.keyLastTestStatus);
  }

  Future<String?> getLastTestAt() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AiConstants.keyLastTestAt);
  }

  // ---------------------------------------------------------------------------
  // Convenience: load everything at once
  // ---------------------------------------------------------------------------

  /// Load all AI-related settings in one call.
  /// Returns a map with keys: apiKey, modelName, aiEnabled, testStatus, testAt.
  Future<Map<String, dynamic>> loadAll() async {
    final results = await Future.wait([
      getApiKey(),
      getModelName(),
      isAiEnabled(),
      getLastTestStatus(),
      getLastTestAt(),
    ]);
    return {
      'apiKey': results[0],
      'modelName': results[1],
      'aiEnabled': results[2],
      'testStatus': results[3],
      'testAt': results[4],
    };
  }
}
