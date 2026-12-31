import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/tv/cast/cast_server.dart';
import 'package:PiliPlus/tv/cast/ssdp_responder.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTarget implements CastTarget {
  final calls = <String>[];

  @override
  CastState state = CastState.noMedia;
  @override
  CastMedia? media;
  @override
  Duration position = const Duration(seconds: 65);
  @override
  Duration duration = const Duration(minutes: 10);
  @override
  int volume = 40;
  @override
  bool muted = false;

  @override
  void setMedia(CastMedia? media) => this.media = media;
  @override
  void play() {
    calls.add('play');
    state = CastState.playing;
  }

  @override
  void pause() => calls.add('pause');
  @override
  void stop() => calls.add('stop');
  @override
  void seek(Duration position) => calls.add('seek $position');
  @override
  void next() => calls.add('next');
  @override
  void previous() => calls.add('previous');
  @override
  void setVolume(int percent) => volume = percent;
  @override
  void setMuted(bool muted) => this.muted = muted;
}

void main() {
  // The real network, not the one widget tests fake.
  HttpOverrides.global = null;

  late _FakeTarget target;
  late CastServer server;
  late DLNADevice phone;

  setUp(() async {
    target = _FakeTarget();
    server = CastServer(
      target: target,
      friendlyName: '客厅电视',
      uuid: 'test',
      version: '1',
    );
    await server.start();
    final uri = Uri.parse('http://127.0.0.1:${server.port}/device.xml');
    phone = DLNADevice(DeviceInfoParser(await DLNAHttp.get(uri)).parse(uri));
  });

  tearDown(() => server.stop());

  test('what the phone app does: address, then play', () async {
    await phone.setUrl('https://example.com/a.mp4?x=1&y=2', title: '标题');
    await phone.play();
    expect(target.media!.uri, Uri.parse('https://example.com/a.mp4?x=1&y=2'));
    expect(target.media!.title, '标题');
    expect(target.calls, ['play']);
  });

  test('controls and state', () async {
    await phone.setUrl('http://example.com/a.mp4');
    await phone.play();
    await phone.pause();
    await phone.seek('00:01:30');
    await phone.volume(140);
    await phone.mute(true);
    await phone.stop();
    expect(target.calls, ['play', 'pause', 'seek 0:01:30.000000', 'stop']);
    expect(target.volume, 100);
    expect(target.muted, isTrue);
    expect(await phone.getTransportInfo(), contains('PLAYING'));
    final position = PositionParser(await phone.position());
    expect(position.TrackDuration, '00:10:00');
    expect(position.RelTime, '00:01:05');
  });

  test('play without an address is refused', () async {
    await expectLater(phone.play(), throwsException);
    expect(target.calls, isEmpty);
  });

  test('only streams from the network are taken', () async {
    for (final url in ['file:///sdcard/a.mp4', 'content://x/1', 'nonsense']) {
      await expectLater(phone.setUrl(url), throwsException, reason: url);
    }
    expect(target.media, isNull);
  });

  test('unknown paths and actions are errors, not crashes', () async {
    final client = HttpClient();
    final base = 'http://127.0.0.1:${server.port}';
    final missing = await (await client.getUrl(Uri.parse('$base/x'))).close();
    expect(missing.statusCode, HttpStatus.notFound);
    final request = await client.postUrl(
      Uri.parse('$base/AVTransport/control'),
    );
    request.write('not xml');
    expect(
      (await request.close()).statusCode,
      HttpStatus.internalServerError,
    );
    client.close();
  });

  test('nothing the TV offers to itself alone', () {
    for (final url in [
      'http://localhost/a',
      'http://127.0.0.1:8080/a',
      'http://127.1/a',
      'http://0x7f.0.0.1/a',
      'http://0x7f.1/a',
      'http://localhost./a',
      'http://[::ffff:0.0.0.0]/a',
      'http://[::]/a',
      'http://[::1%25lo]/a',
      'http://2130706433/a',
      'http://0x7f000001/a',
      'http://0.0.0.0/a',
      'http://169.254.1.1/a',
      'http://[::1]/a',
      'http://[::ffff:127.0.0.1]/a',
      'http://[fe80::1]/a',
      'http://224.0.0.1/a',
      'ftp://example.com/a',
    ]) {
      expect(CastServer.isStream(Uri.parse(url)), isFalse, reason: url);
    }
    for (final url in [
      'http://192.168.1.5:8200/a.mp4',
      'http://10.0.0.7/a',
      'https://upos-sz-mirrorali.bilivideo.com/a',
      'http://[2001:db8::1]/a',
    ]) {
      expect(CastServer.isStream(Uri.parse(url)), isTrue, reason: url);
    }
  });

  test('a time no video has is refused', () async {
    await phone.setUrl('http://example.com/a.mp4');
    for (final time in ['00:00:1e308', '9223372036854775807:00:00', 'x']) {
      await expectLater(phone.seek(time), throwsException, reason: time);
    }
    expect(target.calls, isEmpty);
  });

  test('an absurd waiting time in a search does no harm', () {
    final search = SsdpResponder.parseSearch(
      'M-SEARCH * HTTP/1.1\r\nMX: 9223372036854775807\r\nST: ssdp:all\r\n\r\n',
    );
    expect(search!.maxWait, 5);
  });

  test('an empty address clears what was sent', () async {
    await phone.setUrl('http://example.com/a.mp4');
    await phone.setUrl('');
    expect(target.media, isNull);
  });

  test('a HEAD request gets the headers alone', () async {
    final socket = await Socket.connect('127.0.0.1', server.port);
    socket.write('HEAD /device.xml HTTP/1.1\r\nHost: tv\r\n\r\n');
    final answer = await utf8.decodeStream(socket);
    expect(answer, startsWith('HTTP/1.1 200'));
    expect(answer.toLowerCase(), contains('content-length: '));
    expect(answer, endsWith('\r\n\r\n'));
  });

  test('every service has a first event, in order, for its owner', () async {
    final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final events = StreamController<(String, String)>();
    listener.listen((request) async {
      final body = await utf8.decodeStream(request);
      events.add((request.headers.value('SEQ')!, body));
      await request.response.close();
    });
    final client = HttpClient();
    final request = await client.openUrl(
      'SUBSCRIBE',
      Uri.parse('http://127.0.0.1:${server.port}/ConnectionManager/event'),
    );
    request.headers.set(
      'CALLBACK',
      '<http://10.1.2.3/e><http://127.0.0.1:${listener.port}/e>',
    );
    final answer = await request.close();
    expect(answer.statusCode, 200);
    final id = answer.headers.value('SID')!;
    server
      ..notifyChange()
      ..notifyChange();
    final received = StreamIterator(events.stream);
    await received.moveNext().timeout(const Duration(seconds: 5));
    expect(received.current.$1, '0');
    expect(received.current.$2, contains('<SinkProtocolInfo>http-get'));
    server.notifyChange();
    await received.moveNext().timeout(const Duration(seconds: 5));
    expect(received.current.$1, '1');

    Future<int> unsubscribe(String id) async {
      final request = await client.openUrl(
        'UNSUBSCRIBE',
        Uri.parse('http://127.0.0.1:${server.port}/ConnectionManager/event'),
      );
      request.headers.set('SID', id);
      return (await request.close()).statusCode;
    }

    expect(await unsubscribe('uuid:test-0'), 412);
    expect(await unsubscribe(id), 200);
    client.close();
    await listener.close(force: true);
  });

  test('comes back on the port phones know', () async {
    final port = server.port;
    await server.stop();
    server = CastServer(
      target: target,
      friendlyName: '客厅电视',
      uuid: 'test',
      version: '1',
    );
    await server.start();
    expect(server.port, port);
  });

  test('events go to who asked, and nowhere else', () async {
    final listener = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final event = Completer<String>();
    listener.listen((request) async {
      final body = await utf8.decodeStream(request);
      request.response.close();
      if (!event.isCompleted) event.complete('${request.method} $body');
    });
    final client = HttpClient();
    Future<int> subscribe(String callback) async {
      final request = await client.openUrl(
        'SUBSCRIBE',
        Uri.parse('http://127.0.0.1:${server.port}/AVTransport/event'),
      );
      request.headers
        ..set('CALLBACK', '<$callback>')
        ..set('NT', 'upnp:event');
      return (await request.close()).statusCode;
    }

    expect(await subscribe('http://10.1.2.3:80/'), 412);
    expect(await subscribe('http://127.0.0.1:${listener.port}/e'), 200);
    expect(
      await event.future.timeout(const Duration(seconds: 5)),
      allOf(startsWith('NOTIFY'), contains('TransportState')),
    );
    client.close(force: true);
    await listener.close(force: true);
  });

  group('search', () {
    test('is read as phones write it', () {
      final search = SsdpResponder.parseSearch(
        'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n'
        'MAN: "ssdp:discover"\r\nmx: 3\r\nST: ssdp:all\r\n\r\n',
      );
      expect(search, (target: 'ssdp:all', maxWait: 3));
      expect(SsdpResponder.parseSearch('NOTIFY * HTTP/1.1\r\n'), isNull);
    });

    test('is answered with the address on the network of the phone', () {
      final own = [
        InternetAddress('172.16.0.9'),
        InternetAddress('192.168.1.20'),
      ];
      expect(
        SsdpResponder.localAddressFor(InternetAddress('192.168.1.77'), own),
        own[1],
      );
      expect(
        SsdpResponder.localAddressFor(InternetAddress('192.168.1.77'), []),
        isNull,
      );
    });
  });
}
