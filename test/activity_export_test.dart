import 'package:flutter_test/flutter_test.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/services/activity_export.dart';

void main() {
  final activity = Activity(
    id: 'test',
    type: SportType.run,
    title: '=Lari "pagi" & sore',
    description: 'Baris pertama,\nbaris kedua',
    startTime: DateTime.utc(2026, 12, 9, 1),
    movingSeconds: 600,
    distanceMeters: 1500,
    points: const [
      TrackPoint(-6.90, 107.60, 0, 0),
      TrackPoint(-6.91, 107.61, 20, 0),
      TrackPoint(-6.92, 107.62, 30, 1),
    ],
  );

  test('CSV mengutip catatan dan menetralkan rumus spreadsheet', () {
    final csv = ActivityExportFormat.csv.encode(activity);
    expect(csv, contains('"\'=Lari ""pagi"" & sore"'));
    expect(csv, contains('"Baris pertama,\nbaris kedua"'));
    expect(csv, contains('2026-12-09T01:00:00.000Z'));
  });

  test('GPX memisahkan segmen dan mengutip karakter XML', () {
    final gpx = ActivityExportFormat.gpx.encode(activity);
    expect(RegExp(r'<trkseg>').allMatches(gpx), hasLength(2));
    expect(RegExp(r'<trkpt ').allMatches(gpx), hasLength(3));
    expect(gpx, contains('&amp; sore</name>'));
    expect(gpx, isNot(contains('<time>')));
  });
}