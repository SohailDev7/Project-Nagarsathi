import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/constants/tracking_code.dart';

void main() {
  group('ReportTrackingCode', () {
    test('matches the fixed values the worker also asserts', () {
      // plain (workers/central-worker/src/report_status.js) must derive the same
      // codes, or the push shows a code the app does not know.
      expect(ReportTrackingCode.fromId('rep_1'), 'NS-MGK31S');
      expect(ReportTrackingCode.fromId('report-42'), 'NS-0T3BK9');
    });

    test('is stable and differs between reports', () {
      expect(
        ReportTrackingCode.fromId('rep_1'),
        ReportTrackingCode.fromId('rep_1'),
      );
      expect(
        ReportTrackingCode.fromId('rep_1'),
        isNot(ReportTrackingCode.fromId('rep_2')),
      );
    });

    test('uses the NS prefix and never the ambiguous letters', () {
      for (final id in ['rep_1', 'abcXYZ', '0', 'a-long-report-id_2026']) {
        final code = ReportTrackingCode.fromId(id);
        expect(code.startsWith('NS-'), isTrue);
        expect(code.substring(3), matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{6}$')));
      }
    });
  });
}
