import 'dart:math';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fleet1_driver/core/location/point_sender.dart';
import 'package:fleet1_driver/core/location/track_point.dart';
import 'package:fleet1_driver/core/location/track_queue.dart';
import 'package:fleet1_driver/core/location/trip_tracker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _t0 = DateTime.utc(2026, 12, 23, 6);

/// About 111 metres north for every 0.001.
TrackPoint point(
  int second, {
  double lat = 20,
  double speed = 40,
  double accuracy = 5,
}) => TrackPoint(
  latitude: lat,
  longitude: 77,
  speedKmh: speed,
  heading: 0,
  accuracy: accuracy,
  at: _t0.add(Duration(seconds: second)),
);

class FakeSource implements LocationSource {
  final List<Pace> asked = [];
  StreamController<TrackPoint> phone = StreamController();
  @override
  bool paced = true;
  @override
  Stream<TrackPoint> listen(Pace pace) {
    asked.add(pace);
    phone = StreamController();
    return phone.stream;
  }
}

/// Waits exactly as long as planned.
class _NoRandom implements Random {
  @override
  double nextDouble() => 0;
  @override
  bool nextBool() => false;
  @override
  int nextInt(int max) => 0;
}

void main() {
  late Directory folder;
  late File file;
  late FakeSource source;
  late TripTracker tracker;
  late DateTime now;
  late List<List<TrackPoint>> sent;
  late SendAnswer Function(String token) answer;
  late List<String> ended;
  late List<TrackStatus> told;
  late List<Duration> pauses;
  bool Function(TrackPoint p)? unreadable;

  /// Lets everything that is on its way finish.
  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await pumpEventQueue();
      await tracker.queue.saved;
    }
  }

  TripTracker make() => TripTracker(
    token: 'one',
    queue: TrackQueue(file),
    source: source,
    send: (token, points) async {
      final a = points.any(unreadable ?? (_) => false)
          ? const SendAnswer(SendOutcome.refused)
          : answer(token);
      if (a.outcome == SendOutcome.taken) sent.add(points);
      return a;
    },
    onEnded: ended.add,
    onStatus: told.add,
    now: () => now,
    random: _NoRandom(),
    pause: (d) async => pauses.add(d),
  );

  setUp(() {
    folder = Directory.systemTemp.createTempSync('track');
    file = File('${folder.path}/points.jsonl');
    source = FakeSource();
    now = _t0;
    sent = [];
    ended = [];
    told = [];
    pauses = [];
    unreadable = null;
    answer = (_) => const SendAnswer(SendOutcome.taken);
    tracker = make();
  });
  tearDown(() async {
    await tracker.stop();
    await settle();
    folder.deleteSync(recursive: true);
  });

  Future<void> hear(TrackPoint p) async {
    now = p.at;
    source.phone.add(p);
    await settle();
  }

  List<int> seconds() => [
    for (final p in sent.expand((b) => b)) p.at.difference(_t0).inSeconds,
  ];

  test('sends points while driving, and leaves out useless ones', () async {
    await tracker.start();
    await hear(point(0));
    await hear(point(3, lat: 20.001)); // too soon
    await hear(point(10, lat: 20.001));
    await hear(point(20, lat: 20.5, accuracy: 900)); // not exact
    await hear(point(5, lat: 20.002)); // older
    await hear(point(30, lat: 20.003));
    expect(seconds(), [0, 10, 30]);
    expect(told.last.waiting, 0);
    expect(told.last.sentAt, now);
  });

  test('offline: keeps everything in order and sends it afterwards', () async {
    answer = (_) => const SendAnswer(SendOutcome.later);
    await tracker.start();
    for (var i = 0; i < 6; i++) {
      await hear(point(i * 10, lat: 20 + i * .001));
    }
    expect(sent, isEmpty);
    expect(told.last.waiting, greaterThan(0));
    // The phone is switched off and on: a new tracker reads the file.
    await tracker.stop();
    tracker = make();
    answer = (_) => const SendAnswer(SendOutcome.taken);
    await tracker.start();
    await settle();
    expect(seconds(), [0, 10, 20, 30, 40, 50]);
    expect(tracker.queue.length, 0);
  });

  test(
    'a long queue goes in several requests, thinner while waiting',
    () async {
      final queue = TrackQueue(file);
      for (var i = 0; i < 450; i++) {
        await queue.add(point(i - 500));
      }
      answer = (_) => const SendAnswer(SendOutcome.later);
      await tracker.start();
      await hear(point(0, lat: 20.1));
      await hear(point(10, lat: 20.101)); // one in 30 seconds is enough now
      await hear(point(30, lat: 20.103));
      answer = (_) => const SendAnswer(SendOutcome.taken);
      now = _t0.add(const Duration(minutes: 3));
      tracker.tick();
      await settle();
      expect(sent.map((b) => b.length), [200, 200, 52]);
      expect(pauses.length, 2, reason: 'not all at once');
    },
  );

  test(
    'waits longer after each failure, and as long as the server asks',
    () async {
      var tries = 0;
      SendAnswer later([Duration? d]) {
        tries++;
        return SendAnswer(SendOutcome.later, d);
      }

      answer = (_) => later();
      await tracker.start();
      await hear(point(0)); // try 1, next after 15 s
      Future<void> at(int second) async {
        now = _t0.add(Duration(seconds: second));
        tracker.tick();
        await settle();
      }

      await at(10);
      expect(tries, 1);
      await at(15); // try 2, next after 30 s
      await at(40);
      expect(tries, 2);
      answer = (_) => later(const Duration(seconds: 50));
      await at(45); // try 3, the server says 50 s
      await at(90);
      expect(tries, 3);
      answer = (_) => const SendAnswer(SendOutcome.taken);
      await at(95);
      expect(seconds(), [0]);
    },
  );

  test('points the server cannot read do not block the rest', () async {
    await tracker.start();
    answer = (_) => const SendAnswer(SendOutcome.refused);
    await hear(point(0));
    answer = (_) => const SendAnswer(SendOutcome.taken);
    await hear(point(10, lat: 20.001));
    expect(seconds(), [10]);
  });

  test('one unreadable point costs only that point', () async {
    final queue = TrackQueue(file);
    for (var i = 0; i < 300; i++) {
      await queue.add(point(i - 400));
    }
    unreadable = (p) => p.at == point(77 - 400).at;
    now = _t0.add(const Duration(minutes: 3));
    await tracker.start();
    for (var i = 0; i < 20; i++) {
      await settle();
    }
    expect(seconds(), [
      for (var i = 0; i < 300; i++)
        if (i != 77) i - 400,
    ]);
  });

  test('a server in trouble is asked less and less often', () async {
    var tries = 0;
    answer = (_) {
      tries++;
      return const SendAnswer.busy();
    };
    await tracker.start();
    await hear(point(0));
    for (var s = 15; s <= 3600; s += 15) {
      now = _t0.add(Duration(seconds: s));
      tracker.tick();
      await settle();
    }
    expect(tries, inInclusiveRange(15, 20), reason: 'not 120 in an hour');
  });

  test('queue: the file is written again only now and then', () async {
    final queue = TrackQueue(file);
    for (var i = 0; i < TrackQueue.tidyEvery; i++) {
      await queue.add(point(i));
      if (i < TrackQueue.tidyEvery - 1) await queue.remove(queue.first(1));
    }
    expect(file.readAsLinesSync().length, TrackQueue.tidyEvery);
    await queue.remove(queue.first(1));
    expect(file.readAsStringSync(), isEmpty);
  });

  test('stands still: asks less often and stays on one spot', () async {
    await tracker.start();
    await hear(point(0, speed: 0));
    for (var s = 10; s <= 120; s += 10) {
      await hear(point(s, lat: 20 + (s % 20) * .00001, speed: 1));
    }
    expect(source.asked, [Pace.moving, Pace.still]);
    expect(seconds(), [0, 30, 60, 90]);
    sent.clear();
    for (var s = 150; s <= 480; s += 30) {
      await hear(point(s, lat: 20.0002, speed: 1));
    }
    expect(seconds(), [270, 450], reason: 'a sign of life every 3 minutes');
    expect(sent.expand((b) => b).every((p) => p.latitude == 20), isTrue);
    await hear(point(510, lat: 20.002));
    expect(source.asked.last, Pace.moving);
    expect(seconds().last, 510);
  });

  test('the phone goes quiet or says no: it is asked again', () async {
    await tracker.start();
    void at(int second) {
      now = _t0.add(Duration(seconds: second));
      tracker.tick();
    }

    at(15);
    expect(source.asked, hasLength(1));
    at(21); // nothing at all since the start
    await settle();
    expect(source.asked, hasLength(2));
    await hear(point(30));
    at(100);
    await settle();
    expect(source.asked, hasLength(2));
    at(151);
    await settle();
    expect(source.asked, hasLength(3));

    source.phone.addError(LocationTrouble.off);
    await settle();
    expect(told.last.trouble, LocationTrouble.off);
    at(160);
    await settle();
    expect(source.asked, hasLength(4));
    await hear(point(170, lat: 20.01));
    expect(told.last.trouble, isNull);
  });

  test('stops when the server says the trip is over, once', () async {
    await tracker.start();
    answer = (_) => const SendAnswer(SendOutcome.ended);
    await hear(point(0));
    expect(ended, ['one']);
    await tracker.stop();
    source.phone.add(point(20, lat: 20.01));
    tracker.tick();
    await settle();
    expect(ended, ['one']);
    expect(source.phone.hasListener, isFalse);
  });

  test('a new token during a request is not mistaken for the end', () async {
    await tracker.start();
    answer = (token) {
      if (token != 'one') return const SendAnswer(SendOutcome.taken);
      tracker.token = 'two';
      return const SendAnswer(SendOutcome.ended);
    };
    await hear(point(0));
    expect(ended, isEmpty);
    expect(seconds(), [0]);
  });

  test('queue: a broken line is skipped and the size has a limit', () async {
    file.writeAsStringSync('${jsonEncode(point(1).toJson())}\n{"latitude":2');
    final queue = TrackQueue(file);
    await queue.open();
    expect(queue.length, 1);
    for (var i = 0; i < TrackQueue.limit; i++) {
      unawaited(queue.add(point(10 + i)));
    }
    expect(queue.length, TrackQueue.limit - 99);
    expect(queue.first(1).single.at, point(109).at, reason: 'oldest go first');
    await queue.clear();
    expect(file.existsSync(), isFalse);
  });

  group('requests', () {
    Future<SendAnswer> ask(http.Response Function(http.Request) reply) =>
        PointSender(
          'https://x.test',
          'public-key',
          client: MockClient((r) async => reply(r)),
        ).call('tok', [point(0)]);

    test('carry the token and no login', () async {
      late http.Request seen;
      final a = await ask((r) {
        seen = r;
        return http.Response('{"active": true, "saved": 1}', 200);
      });
      expect(a.outcome, SendOutcome.taken);
      expect(seen.url.path, '/rest/v1/rpc/send_truck_positions');
      expect(seen.headers['apikey'], 'public-key');
      expect(seen.headers.containsKey('authorization'), isFalse);
      expect(jsonDecode(seen.body), {
        'p_token': 'tok',
        'p_points': [
          {
            'latitude': 20.0,
            'longitude': 77.0,
            'speed_kmh': 40.0,
            'heading': 0,
            'recorded_at': '2026-12-23T06:00:00.000Z',
          },
        ],
      });
    });

    test('every answer has one meaning', () async {
      Future<SendOutcome> of(int code, String body) async =>
          (await ask((_) => http.Response(body, code))).outcome;
      expect(await of(200, '{"active": false}'), SendOutcome.ended);
      expect(
        await of(400, '{"message": "INVALID_INPUT"}'),
        SendOutcome.refused,
      );
      for (final code in [401, 404, 429, 500, 503]) {
        final a = await ask((_) => http.Response('', code));
        expect(a.outcome, SendOutcome.later, reason: '$code');
        expect(a.busy, isTrue, reason: '$code');
      }
      expect(await of(200, 'a login page of some wifi'), SendOutcome.later);
      final busy = await ask(
        (_) => http.Response(
          '{"active": true, "saved": 0, "wait_seconds": 20}',
          200,
        ),
      );
      expect(busy.outcome, SendOutcome.later);
      expect(busy.wait, const Duration(seconds: 20));
      expect(
        (await ask((_) => throw http.ClientException('no network'))).outcome,
        SendOutcome.later,
      );
    });
  });
}
