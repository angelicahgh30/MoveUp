import 'dart:convert';

import 'package:moveup/models/activity.dart';

enum ActivityExportFormat {
  csv('text/csv'),
  gpx('application/gpx+xml');

  const ActivityExportFormat(this.mimeType);

  final String mimeType;

  String encode(Activity activity) => switch (this) {
    csv => _csv(activity),
    gpx => _gpx(activity),
  };
}

String _csv(Activity activity) {
  final fields = [
    _csvText(activity.title),
    _csvText(activity.type.label),
    _csvText(activity.startTime.toUtc().toIso8601String()),
    activity.movingSeconds.toString(),
    activity.distanceMeters.toString(),
    _csvText(activity.description),
  ];
  return 'Judul,Olahraga,Waktu mulai (UTC),Durasi (detik),Jarak (meter),Catatan\r\n'
      '${fields.join(',')}\r\n';
}

String _csvText(String value) {
  final unsafe = RegExp(r'^[\s\uFEFF]*[=+@-]').hasMatch(value);
  final text = unsafe ? "'$value" : value;
  return '"${text.replaceAll('"', '""')}"';
}

String _gpx(Activity activity) {
  final output = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="MoveUp" xmlns="http://www.topografix.com/GPX/1/1">')
    ..writeln('  <trk>')
    ..writeln('    <name>${htmlEscape.convert(activity.title)}</name>');
  int? segment;
  for (final point in activity.points) {
    if (!point.lat.isFinite ||
        !point.lng.isFinite ||
        point.lat.abs() > 90 ||
        point.lng < -180 ||
        point.lng >= 180) {
      continue;
    }
    if (point.segment != segment) {
      if (segment != null) output.writeln('    </trkseg>');
      output.writeln('    <trkseg>');
      segment = point.segment;
    }
    output.writeln('      <trkpt lat="${point.lat}" lon="${point.lng}" />');
  }
  if (segment == null) throw StateError('Rute tidak punya titik GPS valid.');
  return (output
        ..writeln('    </trkseg>')
        ..writeln('  </trk>')
        ..writeln('</gpx>'))
      .toString();
}