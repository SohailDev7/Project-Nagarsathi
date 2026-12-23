import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// The opaque values an anonymous post keeps instead of the author's identity.
///
/// [cipher] is the backend-encrypted identity. [tag] is a keyed pseudonym the
/// app can use to find and manage its own anonymous posts.
class AnonymousIdentity {
  const AnonymousIdentity({required this.cipher, required this.tag});

  final String cipher;
  final String tag;
}

/// Thrown when the backend cannot protect or manage an anonymous identity.
class AnonymousIdentityException implements Exception {
  const AnonymousIdentityException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Asks the OTP worker to encrypt an anonymous author's identity (US-35).
///
/// The encryption key stays in the worker. The app only receives the sealed
/// identity and its own keyed tag, so no readable UID, name, phone or email is
/// written to a public report or comment document.
class AnonymousIdentityService {
  AnonymousIdentityService({this.endpoint, this.client});

  static final AnonymousIdentityService instance = AnonymousIdentityService();

  static const String defaultEndpoint = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  final String? endpoint;
  final http.Client? client;
  final Map<String, String> _tags = {};

  String get _base => (endpoint ?? defaultEndpoint).trim().replaceAll(
    RegExp(r'/+$'),
    '',
  );

  String? get _uid {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  /// The signed-in citizen's own keyed tag, when it is already loaded.
  String? get cachedOwnerTag {
    final uid = _uid;
    return uid == null ? null : _tags[uid];
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object?> body,
  ) async {
    String? token;
    try {
      token = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.isEmpty) {
      throw const AnonymousIdentityException('Sign in to continue.');
    }

    final http.Response response;
    try {
      response = await (client ?? http.Client())
          .post(
            Uri.parse('$_base$path'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const AnonymousIdentityException(
        'Could not reach NagarSathi. Check your connection and try again.',
      );
    }

    var payload = const <String, dynamic>{};
    if (response.body.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    if (response.statusCode != 200) {
      final message = payload['error'];
      throw AnonymousIdentityException(
        message is String && message.trim().isNotEmpty
            ? message.trim()
            : 'Could not protect your identity. Try again.',
      );
    }
    return payload;
  }

  /// Returns the encrypted identity and keyed tag for a new anonymous report
  /// or comment. The target ID must match the document the post is saved to.
  Future<AnonymousIdentity> issue({
    required String kind,
    required String id,
    String? reportId,
  }) async {
    final payload = await _post('/anonymous/identity', {
      'kind': kind,
      'id': id,
      'reportId': ?reportId,
    });
    final cipher = payload['identityCipher'];
    final tag = payload['identityTag'];
    if (cipher is! String ||
        cipher.isEmpty ||
        tag is! String ||
        tag.isEmpty) {
      throw const AnonymousIdentityException(
        'Could not protect your identity. Try again.',
      );
    }
    final uid = _uid;
    if (uid != null) _tags[uid] = tag;
    return AnonymousIdentity(cipher: cipher, tag: tag);
  }

  /// Loads and caches the signed-in citizen's own tag, for listing and
  /// managing their anonymous posts. Returns null when it cannot be loaded.
  Future<String?> ensureOwnerTag() async {
    final uid = _uid;
    if (uid == null) return null;
    final cached = _tags[uid];
    if (cached != null && cached.isNotEmpty) return cached;
    try {
      final payload = await _post('/anonymous/identity', const {
        'kind': 'owner',
      });
      final tag = payload['identityTag'];
      if (tag is String && tag.isNotEmpty) {
        _tags[uid] = tag;
        return tag;
      }
    } catch (_) {
      // Listing falls back to the plain reporter ID query.
    }
    return null;
  }

  /// Deletes one of the caller's own anonymous comments through the backend.
  Future<void> deleteAnonymousComment({
    required String reportId,
    required String commentId,
  }) async {
    await _post('/comments/delete', {
      'reportId': reportId,
      'commentId': commentId,
    });
  }
}
