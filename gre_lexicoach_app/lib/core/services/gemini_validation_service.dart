import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../data/models/ai_validation_result.dart';
import '../constants/ai_constants.dart';
import 'ai_prompt_builder.dart';

// ---------------------------------------------------------------------------
// TestResult
//
// Returned by testConnection() so the Settings UI can show the exact reason
// for failure instead of a generic "Connection failed" message.
// ---------------------------------------------------------------------------

class TestResult {
  final bool success;

  /// Human-readable failure reason — null when success is true.
  final String? reason;

  const TestResult._({required this.success, this.reason});

  factory TestResult.ok() => const TestResult._(success: true);
  factory TestResult.fail(String reason) =>
      TestResult._(success: false, reason: reason);
}

// ---------------------------------------------------------------------------
// GeminiValidationService
//
// Uses raw HTTP POST — identical to the PowerShell call that the user
// verified works — instead of the google_generative_ai SDK.
//
// Why raw HTTP?
//   • Full visibility into status codes and response bodies.
//   • No SDK version compatibility issues with newer models.
//   • Error messages come from the actual API response, not wrapped exceptions.
//   • Endpoint, method, headers, and body exactly match the working curl/PS call.
//
// Endpoint:
//   POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={apiKey}
//   Content-Type: application/json
//   Body: { "contents": [{ "parts": [{ "text": "..." }] }] }
//
// Response:
//   { "candidates": [{ "content": { "parts": [{ "text": "..." }] } }] }
// ---------------------------------------------------------------------------

class GeminiValidationService {
  final String apiKey;
  final String modelName;

  GeminiValidationService({
    required this.apiKey,
    required this.modelName,
  });

  // ---------------------------------------------------------------------------
  // Public — Meaning validation
  // ---------------------------------------------------------------------------

  Future<AiValidationResult> validateMeaning({
    required String word,
    required String partOfSpeech,
    required String primaryDefinition,
    required List<String> synonyms,
    required List<String> antonyms,
    required List<String> examples,
    required String userAnswerText,
  }) async {
    final prompt = AiPromptBuilder.meaningValidation(
      word: word,
      partOfSpeech: partOfSpeech,
      primaryDefinition: primaryDefinition,
      synonyms: synonyms,
      antonyms: antonyms,
      examples: examples,
      userAnswerText: userAnswerText,
    );
    return _callGemini(prompt);
  }

  // ---------------------------------------------------------------------------
  // Public — Sentence validation
  // ---------------------------------------------------------------------------

  Future<AiValidationResult> validateSentence({
    required String word,
    required String partOfSpeech,
    required String primaryDefinition,
    required List<String> synonyms,
    required List<String> examples,
    required String userSentenceText,
  }) async {
    final prompt = AiPromptBuilder.sentenceValidation(
      word: word,
      partOfSpeech: partOfSpeech,
      primaryDefinition: primaryDefinition,
      synonyms: synonyms,
      examples: examples,
      userSentenceText: userSentenceText,
    );
    return _callGemini(prompt);
  }

  // ---------------------------------------------------------------------------
  // Public static — Connection test
  //
  // Sends the minimal prompt "Reply with only this word: working" and checks
  // that candidates[0].content.parts[0].text is non-empty.
  // Returns a TestResult so the UI can display the exact failure reason.
  // ---------------------------------------------------------------------------

  static Future<TestResult> testConnection(
      String apiKey, String modelName) async {
    final maskedKey = _maskKey(apiKey);
    final effectiveModel =
        modelName.trim().isEmpty ? AiConstants.defaultModelName : modelName.trim();

    debugPrint('[Gemini] testConnection '
        'model=$effectiveModel key=$maskedKey keyLen=${apiKey.length}');

    try {
      final uri = _buildUri(effectiveModel, apiKey);
      final body = _buildBody(AiPromptBuilder.connectionTest());

      final response = await http
          .post(uri, headers: _jsonHeaders, body: body)
          .timeout(AiConstants.testTimeout);

      debugPrint('[Gemini] testConnection HTTP ${response.statusCode}');

      if (response.statusCode == 200) {
        final json = _decodeBody(response.body);
        if (json == null) {
          return TestResult.fail(
              'HTTP 200 but response body could not be parsed as JSON.');
        }
        final text = _extractText(json);
        debugPrint('[Gemini] testConnection text=${text?.substring(0, text.length.clamp(0, 40))}');
        if (text != null && text.trim().isNotEmpty) {
          return TestResult.ok();
        }
        // Candidates came back but no text — show what we got.
        final candidateCount =
            ((json['candidates'] as List?) ?? []).length;
        return TestResult.fail(
            'HTTP 200 — $candidateCount candidate(s) returned but text was empty. '
            'Model: $effectiveModel');
      }

      return TestResult.fail(_buildErrorMessage(response.statusCode,
          response.body, effectiveModel));
    } on TimeoutException {
      return TestResult.fail(
          'Request timed out after ${AiConstants.testTimeout.inSeconds}s. '
          'Check your internet connection.');
    } on SocketException catch (e) {
      return TestResult.fail('Network error: ${e.message}. '
          'Check Wi-Fi / mobile data.');
    } catch (e) {
      debugPrint('[Gemini] testConnection unexpected: $e');
      return TestResult.fail('Unexpected error (${e.runtimeType}). '
          'See debug console for details.');
    }
  }

  // ---------------------------------------------------------------------------
  // Private — core HTTP call shared by both validation methods
  // ---------------------------------------------------------------------------

  Future<AiValidationResult> _callGemini(String prompt) async {
    final maskedKey = _maskKey(apiKey);
    final effectiveModel =
        modelName.trim().isEmpty ? AiConstants.defaultModelName : modelName.trim();

    debugPrint('[Gemini] _callGemini '
        'model=$effectiveModel key=$maskedKey keyLen=${apiKey.length}');

    try {
      final uri = _buildUri(effectiveModel, apiKey);
      final body = _buildBody(prompt);

      final response = await http
          .post(uri, headers: _jsonHeaders, body: body)
          .timeout(AiConstants.requestTimeout);

      debugPrint('[Gemini] _callGemini HTTP ${response.statusCode}');

      if (response.statusCode != 200) {
        final msg = _buildErrorMessage(
            response.statusCode, response.body, effectiveModel);
        debugPrint('[Gemini] error: $msg');
        return AiValidationResult.error(msg);
      }

      final json = _decodeBody(response.body);
      if (json == null) {
        return AiValidationResult.error(
            'HTTP 200 but response body was not valid JSON. '
            'Please try again or grade manually.');
      }

      final text = _extractText(json);
      if (text == null || text.trim().isEmpty) {
        final candidateCount =
            ((json['candidates'] as List?) ?? []).length;
        debugPrint('[Gemini] empty text — candidates=$candidateCount '
            'keys=${json.keys.toList()}');
        return AiValidationResult.error(
            'Gemini responded but returned no text '
            '($candidateCount candidate(s)). Please grade manually.');
      }

      return _parseJsonResponse(text);
    } on TimeoutException {
      return AiValidationResult.error(
          'Request timed out (${AiConstants.requestTimeout.inSeconds}s). '
          'Check your internet connection.');
    } on SocketException catch (e) {
      return AiValidationResult.error('Network error: ${e.message}.');
    } catch (e) {
      debugPrint('[Gemini] _callGemini unexpected: $e');
      return AiValidationResult.error(
          'Unexpected error (${e.runtimeType}). '
          'Please try again or grade manually.');
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers — HTTP plumbing
  // ---------------------------------------------------------------------------

  /// Build the Gemini generateContent endpoint URI.
  ///
  /// POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={apiKey}
  static Uri _buildUri(String model, String key) => Uri.parse(
        'https://generativelanguage.googleapis.com'
        '/v1beta/models/$model:generateContent'
        '?key=$key',
      );

  static const Map<String, String> _jsonHeaders = {
    'Content-Type': 'application/json',
  };

  /// Build the JSON request body.
  ///
  /// { "contents": [{ "parts": [{ "text": "..." }] }] }
  static String _buildBody(String promptText) => jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': promptText},
            ],
          },
        ],
      });

  // ---------------------------------------------------------------------------
  // Private helpers — response parsing
  // ---------------------------------------------------------------------------

  /// Safely decode a JSON string, returning null on any error.
  static Map<String, dynamic>? _decodeBody(String body) {
    try {
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('[Gemini] JSON decode error: $e');
      return null;
    }
  }

  /// Extract candidates[0].content.parts[0].text with defensive null checks.
  static String? _extractText(Map<String, dynamic> json) {
    try {
      final candidates = json['candidates'] as List?;
      if (candidates == null || candidates.isEmpty) {
        debugPrint('[Gemini] _extractText: candidates null or empty');
        return null;
      }
      final first = candidates[0] as Map<String, dynamic>?;
      if (first == null) {
        debugPrint('[Gemini] _extractText: candidates[0] is null');
        return null;
      }
      final content = first['content'] as Map<String, dynamic>?;
      if (content == null) {
        // finishReason may be SAFETY or other — log it
        debugPrint('[Gemini] _extractText: content is null, '
            'finishReason=${first['finishReason']}');
        return null;
      }
      final parts = content['parts'] as List?;
      if (parts == null || parts.isEmpty) {
        debugPrint('[Gemini] _extractText: parts null or empty');
        return null;
      }
      return (parts[0] as Map<String, dynamic>?)?['text'] as String?;
    } catch (e) {
      debugPrint('[Gemini] _extractText unexpected: $e');
      return null;
    }
  }

  /// Build a human-readable error message from a non-200 HTTP response.
  /// Never includes the API key.
  static String _buildErrorMessage(
      int statusCode, String body, String model) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final error = json['error'] as Map<String, dynamic>?;
      final apiStatus = (error?['status'] as String? ?? '').toUpperCase();
      final apiMessage = error?['message'] as String? ?? '';
      final short = apiMessage.isNotEmpty
          ? apiMessage.substring(0, apiMessage.length.clamp(0, 140))
          : 'no message';

      debugPrint('[Gemini] HTTP $statusCode status=$apiStatus msg=$short');

      if (statusCode == 429 || apiStatus.contains('RESOURCE_EXHAUSTED')) {
        return 'Quota exhausted (HTTP 429). '
            'Wait until midnight (PT) or create a new key at '
            'aistudio.google.com/app/apikey';
      }
      if (statusCode == 400 && apiStatus.contains('INVALID_ARGUMENT')) {
        return 'Bad request (HTTP 400): $short\n'
            'Check model name — using: $model';
      }
      if (statusCode == 400) {
        return 'HTTP 400 Bad Request: $short';
      }
      if (statusCode == 401 || statusCode == 403 ||
          apiStatus.contains('UNAUTHENTICATED') ||
          apiStatus.contains('PERMISSION_DENIED')) {
        return 'Authentication failed (HTTP $statusCode). '
            'Check your API key at aistudio.google.com/app/apikey';
      }
      if (statusCode == 404 || apiStatus.contains('NOT_FOUND')) {
        return 'Model "$model" not found (HTTP 404). '
            'Try: gemini-2.5-flash-lite or gemini-2.0-flash';
      }
      return 'API error HTTP $statusCode ($apiStatus): $short';
    } catch (_) {
      return 'HTTP $statusCode — could not parse error body.';
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers — JSON response → AiValidationResult
  // ---------------------------------------------------------------------------

  AiValidationResult _parseJsonResponse(String rawText) {
    try {
      // Strip markdown code fences that some models add despite JSON mode.
      var text = rawText.trim();
      if (text.startsWith('```')) {
        text = text
            .replaceFirst(RegExp(r'^```json?\s*'), '')
            .replaceFirst(RegExp(r'```\s*$'), '')
            .trim();
      }

      final map = jsonDecode(text) as Map<String, dynamic>;

      final result = map['result'] as String? ?? 'error';
      if (!['correct', 'almost', 'wrong'].contains(result)) {
        debugPrint('[Gemini] unrecognised result field: "$result"');
        return AiValidationResult.error(
            'AI response not recognised. Please grade manually.');
      }

      return AiValidationResult(
        result: result,
        score: (map['score'] as num?)?.toInt() ?? 0,
        feedback: map['feedback'] as String? ?? '',
        betterAnswer: map['betterAnswer'] as String?,
        detectedIssue: map['detectedIssue'] as String?,
        shouldAutoGrade: map['shouldAutoGrade'] as bool? ?? true,
      );
    } catch (e) {
      debugPrint('[Gemini] _parseJsonResponse error: $e  raw="$rawText"');
      return AiValidationResult.error(
          'Could not read AI response. Please grade manually.');
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers — key masking
  // ---------------------------------------------------------------------------

  /// Returns e.g.  AIza****GNfg  — enough to identify without exposing.
  static String _maskKey(String key) {
    if (key.length <= 8) return '****';
    return '${key.substring(0, 4)}****${key.substring(key.length - 4)}';
  }
}
