import 'package:flutter_test/flutter_test.dart';

import 'package:projectnagarsathi/repo/field_worker_service.dart';

void main() {
  test('watchWorkerReports returns an empty stream for a blank worker ID', () async {
    const service = FieldWorkerService();
    final reports = await service.watchWorkerReports('   ').first;
    expect(reports, isEmpty);
  });

  test('watchWorkerReports returns an empty stream for an empty worker ID', () async {
    const service = FieldWorkerService();
    final reports = await service.watchWorkerReports('').first;
    expect(reports, isEmpty);
  });
}
