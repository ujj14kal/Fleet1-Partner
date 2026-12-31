import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'track_point.dart';
import '../errors/error_report.dart';

/// Points the server has not taken yet, oldest first, kept in a file so they
/// survive a closed app or an empty battery. A new point adds one line.
class TrackQueue {
  final File _file;
  TrackQueue(this._file);

  /// About two days without network, at one point every 30 seconds.
  static const limit = 5000;

  final List<TrackPoint> _points = [];
  final List<TrackPoint> _unsaved = [];
  Future<void> _work = Future.value();

  /// Sent points that are still in the file. Writing the file again for each
  /// one costs battery. After a restart they are sent twice, which the server
  /// ignores.
  int _left = 0;
  static const tidyEvery = 50;

  int get length => _points.length;

  /// Done when everything so far is in the file.
  Future<void> get saved => _work;

  /// File work happens one step after another. A full disk must not stop the
  /// trip: the points are still in memory then.
  Future<void> _then(Future<void> Function() step) => _work = _work
      .then((_) => step())
      .catchError(
        (Object e, StackTrace s) => noteError(e, stack: s, what: 'keep_track'),
      );

  Future<void> open() => _then(() async {
    if (!await _file.exists()) return;
    _points.insertAll(0, [
      for (final line in const LineSplitter().convert(
        utf8.decode(await _file.readAsBytes(), allowMalformed: true),
      ))
        ?TrackPoint.tryParse(line),
    ]);
  });

  Future<void> add(TrackPoint point) {
    _points.add(point);
    if (_points.length > limit) return remove(first(100));
    _unsaved.add(point);
    return _then(() async {
      if (_unsaved.isEmpty) return;
      final lines = _lines(_unsaved);
      _unsaved.clear();
      await _file.writeAsString(lines, mode: FileMode.append);
    });
  }

  static String _lines(List<TrackPoint> points) =>
      points.map((p) => '${jsonEncode(p.toJson())}\n').join();

  List<TrackPoint> first(int count) => _points.take(count).toList();

  Future<void> remove(List<TrackPoint> points) {
    _points.removeWhere(points.toSet().contains);
    _left += points.length;
    if (_left < tidyEvery) return _work;
    _left = 0;
    // Written beside the old file and then swapped, so it is never half there.
    return _then(() async {
      final next = File('${_file.path}.new');
      _unsaved.clear();
      await next.writeAsString(_lines(_points), flush: true);
      await next.rename(_file.path);
    });
  }

  Future<void> clear() {
    _points.clear();
    _unsaved.clear();
    _left = 0;
    return _then(() async {
      if (await _file.exists()) await _file.delete();
    });
  }
}
