import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:http/http.dart' as http;

import '../model/civic_report.dart';
import '../model/field_worker.dart';
import 'cloudinary_service.dart';
import 'firebase_bootstrap.dart';

/// Reads field worker accounts and moves their assigned reports through the
/// central worker, so the citizen gets push, email and history for every phase.
class FieldWorkerService {
  const FieldWorkerService({this.client, this.idToken, this.baseUrl});

  static const String collection = 'field_workers';

  /// Injectable for tests; production uses the default client and token.
  final http.Client? client;
  final Future<String?> Function()? idToken;
  final String? baseUrl;

  static const String backendUrl = String.fromEnvironment(
    'CENTRAL_WORKER_URL',
    defaultValue: 'https://nagarsathi-central.sohailk2064.workers.dev',
  );

  /// Most proof photos a worker may attach when marking a job resolved.
  static const int maxResolutionPhotos = 5;

  /// Finds an active worker account by worker ID, or null when none matches.
  Future<FieldWorker?> findActiveByWorkerId(String workerId) async {
    final clean = FieldWorker.normalizeId(workerId);
    if (clean.isEmpty || !FieldWorker.isValidId(clean)) return null;
    if (!FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    // Any ward can assign a worker, so the lookup is not limited by ward.
    final snapshot = await FirebaseFirestore.instance
        .collection(collection)
        .where('workerIdLower', isEqualTo: clean.toLowerCase())
        .limit(1)
        .get();
    if (snapshot.docs.isEmpty) return null;
    final doc = snapshot.docs.first;
    final worker = FieldWorker.fromFirestore(doc.data(), id: doc.id);
    return worker.active ? worker : null;
  }

  /// Loads the signed-in worker's own account, or null when unavailable.
  Future<FieldWorker?> loadCurrentWorker() async {
    if (!FirebaseBootstrap.isReady) return null;
    final user = fb.FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(collection)
          .doc(user.uid)
          .get();
      if (snapshot.exists) {
        return FieldWorker.fromFirestore(snapshot.data() ?? {}, id: user.uid);
      }
    } catch (_) {
      // Fall through to the email lookup below.
    }
    final email = user.email?.trim().toLowerCase();
    if (email == null || email.isEmpty) return null;
    try {
      final query = await FirebaseFirestore.instance
          .collection(collection)
          .where('emailLower', isEqualTo: email)
          .limit(1)
          .get();
      if (query.docs.isEmpty) return null;
      final doc = query.docs.first;
      return FieldWorker.fromFirestore(doc.data(), id: doc.id);
    } catch (_) {
      return null;
    }
  }

  /// The assigned worker starts the job: the OTP worker moves the report from
  /// Assigned to In Progress and notifies the citizen and supporters.
  Future<void> startWork(String reportId) async {
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    await _postStatus({
      'reportId': id,
      'status': SubmittedReport.statusInProgress,
    });
  }

  /// The assigned worker marks the job resolved with proof photos. The report
  /// closes right away; no ward approval step.
  Future<void> submitResolution({
    required String reportId,
    required String workerId,
    required List<Uint8List> photos,
    String? note,
    CloudinaryService? cloudinary,
  }) async {
    if (client == null && !FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }
    if (photos.isEmpty) {
      throw ArgumentError.value(
        photos,
        'photos',
        'Add at least one photo of the finished work.',
      );
    }
    if (photos.length > maxResolutionPhotos) {
      throw ArgumentError.value(
        photos,
        'photos',
        'Add at most $maxResolutionPhotos photos.',
      );
    }
    final service = cloudinary ?? CloudinaryService.instance;
    final id = reportId.trim();
    if (id.isEmpty) {
      throw ArgumentError.value(
        reportId,
        'reportId',
        'A report id is required.',
      );
    }
    final urls = <String>[];
    for (final bytes in photos) {
      final uploaded = await service.uploadReportPhoto(bytes, reportId: id);
      urls.add(uploaded.url);
    }
    final text = (note ?? '').trim();
    await _postStatus({
      'reportId': id,
      'status': SubmittedReport.statusResolved,
      'resolutionPhotos': urls,
      if (text.isNotEmpty) 'resolutionNote': text,
    });
  }

  /// Posts one status change to the OTP worker with the worker's bearer token.
  Future<void> _postStatus(Map<String, Object?> body) async {
    final injected = client;
    if (injected == null && !FirebaseBootstrap.isReady) {
      throw StateError('Firebase is not initialized.');
    }

    String? token;
    try {
      token = idToken != null
          ? await idToken!()
          : await fb.FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (_) {
      token = null;
    }
    if (token == null || token.trim().isEmpty) {
      throw StateError('Sign in again to change a report.');
    }

    final uri = Uri.parse('${baseUrl ?? backendUrl}/reports/status');
    final httpClient = injected ?? http.Client();
    final http.Response response;
    try {
      final request = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..headers['Authorization'] = 'Bearer $token'
        ..body = jsonEncode(body);
      final streamed = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw StateError('The status change timed out. Try again.');
    } catch (_) {
      throw StateError('Could not reach NagarSathi. Check your connection.');
    } finally {
      if (injected == null) httpClient.close();
    }

    if (response.statusCode >= 200 && response.statusCode < 300) return;

    var message = 'Could not update report status.';
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] is String) {
        final text = (decoded['error'] as String).trim();
        if (text.isNotEmpty) message = text;
      }
    } catch (_) {
      // Keep the default message.
    }
    if (response.statusCode == 401) {
      throw StateError('Sign in again to change a report.');
    }
    throw StateError(message);
  }

  /// Live list of reports assigned to [workerId], newest first.
  Stream<List<SubmittedReport>> watchWorkerReports(String workerId) {
    return FirebaseFirestore.instance
        .collection('reports')
        .where('assignedWorkerId', isEqualTo: workerId)
        .snapshots()
        .map((snapshot) {
          final reports = <SubmittedReport>[];
          for (final doc in snapshot.docs) {
            final raw = Map<String, dynamic>.from(doc.data())..['id'] = doc.id;
            for (final field in ['createdAt', 'updatedAt']) {
              if (raw[field] is Timestamp) {
                raw[field] = (raw[field] as Timestamp)
                    .toDate()
                    .toUtc()
                    .toIso8601String();
              }
            }
            final report = SubmittedReport.tryFromJson(raw);
            if (report != null && !report.isCancelled) reports.add(report);
          }
          reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return reports;
        });
  }
}
