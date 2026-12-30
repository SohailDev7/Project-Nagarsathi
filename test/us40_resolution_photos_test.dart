import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projectnagarsathi/constants/app_theme.dart';
import 'package:projectnagarsathi/model/civic_report.dart';
import 'package:projectnagarsathi/model/issue_category.dart';
import 'package:projectnagarsathi/model/resolution_verification.dart';
import 'package:projectnagarsathi/repo/cloudinary_service.dart';
import 'package:projectnagarsathi/repo/ward_triage_service.dart';
import 'package:projectnagarsathi/view/ward_case_detail_screen.dart';
import 'package:projectnagarsathi/viewmodel/ward_triage_view_model.dart';

class _FakeCloudinaryService extends CloudinaryService {
  _FakeCloudinaryService();

  int uploadCalls = 0;

  @override
  Future<CloudinaryPhoto> uploadReportPhoto(
    Uint8List bytes, {
    required String reportId,
  }) async {
    uploadCalls++;
    return CloudinaryPhoto(
      url: 'https://cdn.example.com/$reportId/after-$uploadCalls.jpg',
      thumbnailUrl:
          'https://cdn.example.com/$reportId/after-$uploadCalls-thumb.jpg',
      publicId: 'reports/$reportId/after-$uploadCalls',
    );
  }
}

class _FakeWardTriageService extends WardTriageService {
  _FakeWardTriageService({required this.resolvedUrls});

  final List<String> resolvedUrls;
  int resolveCalls = 0;

  @override
  Future<List<String>> resolveReport({
    required String reportId,
    required String note,
    required List<Uint8List> photos,
    CloudinaryService? cloudinary,
  }) async {
    if (photos.isEmpty) {
      throw ArgumentError('Add at least one photo of the finished work.');
    }
    if (note.trim().length < 5) {
      throw ArgumentError('Resolution note too short.');
    }
    resolveCalls++;
    return resolvedUrls;
  }
}

void main() {
  final samplePhoto = Uint8List.fromList([1, 2, 3, 4]);
  final reportCreated = DateTime.utc(2026, 12, 20, 10, 0);

  group('US-40 Verifiable Before/After Resolution', () {
    test('ResolutionExifVerifier validates timestamp and GPS coordinates', () {
      final ok = ResolutionExifVerifier.verifyMetadata(
        capturedAt: reportCreated.add(const Duration(hours: 2)),
        photoLatitude: 27.7175,
        photoLongitude: 85.3242,
        reportCreatedAt: reportCreated,
        reportLatitude: 27.7172,
        reportLongitude: 85.3240,
        now: reportCreated.add(const Duration(hours: 3)),
      );
      expect(ok.status, ResolutionExifStatus.verified);
      expect(ok.isBlocking, isFalse);
      expect(ok.isVerified, isTrue);

      final early = ResolutionExifVerifier.verifyMetadata(
        capturedAt: reportCreated.subtract(const Duration(hours: 1)),
        photoLatitude: 27.7172,
        photoLongitude: 85.3240,
        reportCreatedAt: reportCreated,
        reportLatitude: 27.7172,
        reportLongitude: 85.3240,
        now: reportCreated.add(const Duration(hours: 3)),
      );
      expect(early.status, ResolutionExifStatus.timestampMismatch);
      expect(early.isBlocking, isTrue);

      final far = ResolutionExifVerifier.verifyMetadata(
        capturedAt: reportCreated.add(const Duration(hours: 2)),
        photoLatitude: 27.7300,
        photoLongitude: 85.3400,
        reportCreatedAt: reportCreated,
        reportLatitude: 27.7172,
        reportLongitude: 85.3240,
        now: reportCreated.add(const Duration(hours: 3)),
      );
      expect(far.status, ResolutionExifStatus.locationMismatch);
      expect(far.isBlocking, isTrue);

      final missing = ResolutionExifVerifier.verifyMetadata(
        reportCreatedAt: reportCreated,
        reportLatitude: 27.7172,
        reportLongitude: 85.3240,
      );
      expect(missing.status, ResolutionExifStatus.noExifMetadata);
      expect(missing.isBlocking, isFalse);
    });

    test('WardTriageService.resolveReport enforces photo and posts resolved', () async {
      final cloudinary = _FakeCloudinaryService();
      Map<String, dynamic>? postedBody;

      final service = WardTriageService(
        baseUrl: 'https://worker.example.com',
        idToken: () async => 'test-token',
        client: MockClient((request) async {
          postedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200);
        }),
      );

      await expectLater(
        () => service.resolveReport(
          reportId: 'rep-40',
          photos: const [],
          note: 'Replaced broken streetlight fixture and tested.',
          cloudinary: cloudinary,
        ),
        throwsArgumentError,
      );

      final urls = await service.resolveReport(
        reportId: 'rep-40',
        photos: [samplePhoto],
        note: 'Replaced broken streetlight fixture and verified illumination.',
        cloudinary: cloudinary,
      );

      expect(cloudinary.uploadCalls, 1);
      expect(urls, ['https://cdn.example.com/rep-40/after-1.jpg']);
      expect(postedBody, isNotNull);
      expect(postedBody!['reportId'], 'rep-40');
      expect(postedBody!['status'], SubmittedReport.statusResolved);
      expect(postedBody!['resolutionPhotos'], urls);
      expect(
        postedBody!['resolutionNote'],
        'Replaced broken streetlight fixture and verified illumination.',
      );
    });

    test('WardTriageViewModel.resolveReport updates local report state', () async {
      final service = _FakeWardTriageService(
        resolvedUrls: const ['https://cdn.example.com/rep-40/after-1.jpg'],
      );
      final vm = WardTriageViewModel(
        service: service,
        onNewReportChime: () {},
      );
      addTearDown(vm.dispose);

      vm.bindToWard(16);
      vm.ingestReports([
        SubmittedReport(
          id: 'rep-40',
          category: IssueCategory.pothole,
          description: 'Deep pothole near ward office.',
          createdAt: reportCreated,
          ward: 16,
          status: SubmittedReport.statusInProgress,
        ),
      ]);

      final failEmpty = await vm.resolveReport(
        reportId: 'rep-40',
        photos: const [],
        note: 'Completed full asphalt patching and leveled surface.',
      );
      expect(failEmpty, isFalse);
      expect(vm.actionError, isNotNull);

      final ok = await vm.resolveReport(
        reportId: 'rep-40',
        photos: [samplePhoto],
        note: 'Completed full asphalt patching and leveled surface.',
      );
      expect(ok, isTrue);
      expect(service.resolveCalls, 1);
      final updated = vm.filteredReports.firstWhere((r) => r.id == 'rep-40');
      expect(updated.status, SubmittedReport.statusResolved);
      expect(updated.resolutionPhotos, [
        'https://cdn.example.com/rep-40/after-1.jpg',
      ]);
      expect(
        updated.resolutionNote,
        'Completed full asphalt patching and leveled surface.',
      );
    });

    testWidgets(
      'WardCaseDetailScreen Resolve sheet enforces 20-char summary and After photo',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final service = _FakeWardTriageService(
          resolvedUrls: const ['https://cdn.example.com/rep-40/after-1.jpg'],
        );
        final vm = WardTriageViewModel(
          service: service,
          onNewReportChime: () {},
        );
        addTearDown(vm.dispose);

        final report = SubmittedReport(
          id: 'rep-40',
          category: IssueCategory.pothole,
          description: 'Deep pothole near ward office.',
          createdAt: reportCreated,
          ward: 16,
          status: SubmittedReport.statusInProgress,
        );
        vm.bindToWard(16);
        vm.ingestReports([report]);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: WardCaseDetailScreen(
              report: report,
              viewModel: vm,
              triageService: service,
            ),
          ),
        );
        await tester.pump();

        final btn = find.byKey(const Key('triage-resolve-btn'));
        expect(btn, findsOneWidget);
        await tester.ensureVisible(btn);
        await tester.pump();
        await tester.tap(btn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Mark report resolved'), findsOneWidget);
        expect(find.byKey(const Key('resolve-add-gallery')), findsOneWidget);
        expect(find.byKey(const Key('resolve-add-camera')), findsOneWidget);
        expect(find.byKey(const Key('resolve-note')), findsOneWidget);
        expect(find.textContaining('0/20 min characters'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('resolve-confirm')))
              .onPressed,
          isNull,
        );
      },
    );
  });
}
