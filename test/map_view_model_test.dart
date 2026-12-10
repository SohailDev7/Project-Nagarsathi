import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/features/map/view_models/map_view_model.dart';
import 'package:projectnagarsathi/models/civic_report.dart';
import 'package:projectnagarsathi/models/issue_category.dart';
import 'package:projectnagarsathi/services/report_service.dart';

/// Returns canned lists so the map's filtering can be exercised without
/// Firestore, and deliberately hands back withdrawn reports to prove the view
/// model drops them even when a stale cache still holds one.
class _FakeReportService extends ReportService {
  _FakeReportService({this.mine = const [], this.community = const []});

  final List<SubmittedReport> mine;
  final List<SubmittedReport> community;

  @override
  Future<List<SubmittedReport>> myReports({int limit = 20}) async => mine;

  @override
  Future<List<SubmittedReport>> allReports({int limit = 50}) async =>
      community;
}

SubmittedReport _report(
  String id, {
  String status = SubmittedReport.statusReported,
  IssueCategory category = IssueCategory.pothole,
}) => SubmittedReport(
  id: id,
  category: category,
  description: 'Report $id',
  createdAt: DateTime(2026, 1, 1),
  latitude: 27.7172,
  longitude: 85.3240,
  status: status,
);

void main() {
  group('MapViewModel withdrawn reports', () {
    test('stay out of pins, heat and the filter catalogue', () async {
      final visible = _report('visible');
      final withdrawn = _report(
        'withdrawn',
        status: SubmittedReport.statusCancelled,
        category: IssueCategory.streetlight,
      );
      final vm = MapViewModel(
        reportService: _FakeReportService(
          mine: [visible, withdrawn],
          community: [visible, withdrawn],
        ),
      );
      addTearDown(vm.dispose);

      await vm.loadCommunityReports();
      await vm.loadReports();

      expect(vm.pinReports.map((report) => report.id), ['visible']);
      expect(vm.heatReports.map((report) => report.id), ['visible']);
      expect(
        vm.categoriesInPlay.map((category) => category.key),
        isNot(contains(IssueCategory.streetlight.key)),
      );
      // The pins are the same reports that feed the heat, so zooming into a
      // hotspot always reveals a pin at the exact spot.
      expect(
        vm.pinReports.map((report) => report.id).toSet(),
        vm.heatReports.map((report) => report.id).toSet(),
      );
    });

    test('fall back to the author pins when the community feed is empty', () async {
      final mine = _report('mine');
      final withdrawn = _report(
        'mine-withdrawn',
        status: SubmittedReport.statusCancelled,
      );
      final vm = MapViewModel(
        reportService: _FakeReportService(mine: [mine, withdrawn]),
      );
      addTearDown(vm.dispose);

      await vm.loadCommunityReports();
      await vm.loadReports();

      expect(vm.heatReports.map((report) => report.id), ['mine']);
      expect(vm.pinReports.map((report) => report.id), ['mine']);
    });
  });
}
