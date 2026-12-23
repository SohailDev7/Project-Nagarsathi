import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectnagarsathi/model/official_comment.dart';

void main() {
  group('OfficialComment.tryFromMap', () {
    test('reads id, author, text and a Firestore timestamp', () {
      final at = DateTime.utc(2026, 12, 15, 8, 30);
      final comment = OfficialComment.tryFromMap('comment_1', {
        'authorName': '  Ward Officer ',
        'text': '  Team checked the bin. ',
        'createdAt': Timestamp.fromDate(at),
      });

      expect(comment, isNotNull);
      expect(comment!.id, 'comment_1');
      expect(comment.authorName, 'Ward Officer');
      expect(comment.text, 'Team checked the bin.');
      expect(comment.createdAt.toUtc(), at);
    });

    test('falls back to a neutral author name and accepts an ISO string', () {
      final comment = OfficialComment.tryFromMap('comment_2', {
        'authorName': '   ',
        'text': 'Scheduled pickup.',
        'createdAt': '2026-12-15T08:30:00.000Z',
      });

      expect(comment, isNotNull);
      expect(comment!.authorName, 'Ward Officer');
      expect(comment.createdAt.toUtc(), DateTime.utc(2026, 12, 15, 8, 30));
    });

    test('drops rows without readable text or a date', () {
      expect(
        OfficialComment.tryFromMap('c1', {
          'text': '   ',
          'createdAt': '2026-12-15T08:30:00.000Z',
        }),
        isNull,
      );
      expect(
        OfficialComment.tryFromMap('c2', {
          'text': 'Team checked the bin.',
        }),
        isNull,
      );
      expect(
        OfficialComment.tryFromMap('c3', {
          'text': 42,
          'createdAt': 'not-a-date',
        }),
        isNull,
      );
    });
  });
}
