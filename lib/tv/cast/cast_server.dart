import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;

import 'package:PiliPlus/tv/cast/upnp.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

enum CastState {
  noMedia('NO_MEDIA_PRESENT'),
  stopped('STOPPED'),
  loading('TRANSITIONING'),
  playing('PLAYING'),
  paused('PAUSED_PLAYBACK'),
  ;

  const CastState(this.code);

  final String code;
}

/// What a phone sent to play.
typedef CastMedia = ({Uri uri, String? title, String metadata});

/// What the server controls.
abstract interface class CastTarget {
  CastState get state;
  CastMedia? get media;
  Duration get position;
  Duration get duration;
  int get volume;
  bool get muted;

  /// Null: nothing is to be played any more.
  void setMedia(CastMedia? media);
  void play();
  void pause();
  void stop();
  void seek(Duration position);
  void next();
  void previous();
  void setVolume(int percent);
  void setMuted(bool muted);
}

/// The HTTP side of a DLNA renderer: description, commands and events.
class CastServer {
  CastServer({
    required this.target,
    required this.friendlyName,
    required this.uuid,
    required this.version,
  });

  final CastTarget target;
  final String friendlyName;
  final String uuid;
  final String version;

  static const _maxBody = 256 * 1024;
  static const _maxUri = 8 * 1024;
  static const _maxMetadata = 16 * 1024;
  static const _maxTitle = 200;
  static const _answerTime = Duration(seconds: 5);
  static const _maxRequests = 32;
  static const _requestTime = Duration(seconds: 10);
  static const _maxSubscribers = 32;
  static const _maxSubscribersPerPhone = 8;
  static const _subscriptionTime = Duration(minutes: 30);

  HttpServer? _server;
  int get port => _server!.port;

  final Map<String, _Subscriber> _subscribers = {};
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 3)
    ..idleTimeout = const Duration(seconds: 5)
    ..maxConnectionsPerHost = 4
    ..findProxy = (_) => 'DIRECT';
  final _random = math.Random.secure();
  int _requests = 0;

  /// Phones go on using the port they found, also after the app was away.
  static int _lastPort = 0;

  Future<void> start() async {
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.anyIPv4, _lastPort);
    } on SocketException {
      server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _server = server;
    _lastPort = server.port;
    server.listen(
      (request) => _onRequest(request).catchError((Object error) {
        debugPrint('Cast request failed: $error');
      }),
      onError: (_) {},
    );
  }

  Future<void> stop() async {
    _subscribers.clear();
    _client.close(force: true);
    await _server?.close(force: true);
    _server = null;
  }

  // ---- requests ---- //

  Future<void> _onRequest(HttpRequest request) async {
    final response = request.response;
    if (_requests >= _maxRequests) {
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close();
      return;
    }
    _requests++;
    // Closing at once is the simplest thing every controller copes with.
    response.persistentConnection = false;
    final path = request.uri.pathSegments;
    try {
      switch ((request.method, path)) {
        case ('GET' || 'HEAD', ['device.xml']):
          _writeXml(
            response,
            Upnp.description(
              friendlyName: friendlyName,
              uuid: uuid,
              version: version,
            ),
          );
        case ('GET' || 'HEAD', [final service, 'scpd.xml'])
            when Upnp.services.containsKey(service):
          _writeXml(response, Upnp.serviceDescription(service)!);
        case ('POST', [final service, 'control'])
            when Upnp.services.containsKey(service):
          await _onControl(request, service);
        case ('SUBSCRIBE', [final service, 'event'])
            when Upnp.services.containsKey(service):
          _onSubscribe(request, service);
        case ('UNSUBSCRIBE', [_, 'event']):
          final id = request.headers.value('SID');
          if (_subscribers[id]?.isFrom(request) ?? false) {
            _subscribers.remove(id);
          } else {
            response.statusCode = HttpStatus.preconditionFailed;
          }
        default:
          response.statusCode = HttpStatus.notFound;
      }
    } on _UpnpError catch (error) {
      response.statusCode = HttpStatus.internalServerError;
      _writeXml(response, Upnp.fault(error.code, error.description));
    } catch (error) {
      debugPrint('Cast request failed: $error');
      response.statusCode = HttpStatus.internalServerError;
    } finally {
      _requests--;
      try {
        await response.close();
      } catch (_) {
        // The phone has gone.
      }
    }
  }

  void _writeXml(HttpResponse response, String xml) {
    final bytes = utf8.encode(xml);
    response.headers
      ..set(HttpHeaders.contentTypeHeader, 'text/xml; charset="utf-8"')
      ..contentLength = bytes.length;
    response.add(bytes);
  }

  Future<void> _onControl(HttpRequest request, String service) async {
    final bytes = BytesBuilder(copy: false);
    final watch = Stopwatch()..start();
    await for (final chunk in request.timeout(_requestTime)) {
      bytes.add(chunk);
      if (bytes.length > _maxBody || watch.elapsed > _requestTime) {
        throw const _UpnpError(501, 'Too long');
      }
    }
    final body = utf8.decode(bytes.takeBytes(), allowMalformed: true);
    final action = Upnp.actionOf(request.headers.value('SOAPACTION'), body);
    if (action == null) throw const _UpnpError(401, 'Invalid Action');
    final values = switch (service) {
      'AVTransport' => _onTransport(action, body),
      'RenderingControl' => _onRendering(action, body),
      _ => _onConnection(action),
    };
    if (values == null) throw const _UpnpError(401, 'Invalid Action');
    _writeXml(
      request.response,
      Upnp.response(Upnp.services[service]!, action, values),
    );
  }

  Map<String, Object>? _onTransport(String action, String body) {
    switch (action) {
      case 'SetAVTransportURI':
        final address = Upnp.value(body, 'CurrentURI');
        if (address == null) throw const _UpnpError(402, 'Invalid Args');
        if (address.isEmpty) {
          target.setMedia(null);
          return const {};
        }
        final uri = address.length > _maxUri ? null : Uri.tryParse(address);
        if (uri == null || !isStream(uri)) {
          throw const _UpnpError(716, 'Resource not found');
        }
        final metadata = Upnp.value(body, 'CurrentURIMetaData') ?? '';
        final title = Upnp.value(metadata, 'title');
        target.setMedia((
          uri: uri,
          title: title == null || title.length <= _maxTitle
              ? title
              : title.substring(0, _maxTitle),
          // It goes into every answer about the position.
          metadata: metadata.length > _maxMetadata ? '' : metadata,
        ));
        return const {};
      case 'Play':
        if (target.media == null) {
          throw const _UpnpError(701, 'Transition not available');
        }
        target.play();
        return const {};
      case 'Pause':
        target.pause();
        return const {};
      case 'Stop':
        target.stop();
        return const {};
      case 'Seek':
        final unit = Upnp.value(body, 'Unit');
        if (unit != 'REL_TIME' && unit != 'ABS_TIME') {
          throw const _UpnpError(710, 'Seek mode not supported');
        }
        final time = Upnp.parseTime(Upnp.value(body, 'Target'));
        if (time == null) throw const _UpnpError(711, 'Illegal seek target');
        target.seek(time);
        return const {};
      case 'Next':
        target.next();
        return const {};
      case 'Previous':
        target.previous();
        return const {};
      case 'GetTransportInfo':
        return {
          'CurrentTransportState': target.state.code,
          'CurrentTransportStatus': 'OK',
          'CurrentSpeed': '1',
        };
      case 'GetPositionInfo':
        final media = target.media;
        final position = Upnp.formatTime(target.position);
        return {
          'Track': media == null ? 0 : 1,
          'TrackDuration': Upnp.formatTime(target.duration),
          'TrackMetaData': media?.metadata ?? '',
          'TrackURI': media?.uri ?? '',
          'RelTime': position,
          'AbsTime': position,
          'RelCount': 2147483647,
          'AbsCount': 2147483647,
        };
      case 'GetMediaInfo':
        final media = target.media;
        return {
          'NrTracks': media == null ? 0 : 1,
          'MediaDuration': Upnp.formatTime(target.duration),
          'CurrentURI': media?.uri ?? '',
          'CurrentURIMetaData': media?.metadata ?? '',
          'NextURI': '',
          'NextURIMetaData': '',
          'PlayMedium': 'NETWORK',
          'RecordMedium': 'NOT_IMPLEMENTED',
          'WriteStatus': 'NOT_IMPLEMENTED',
        };
      case 'GetDeviceCapabilities':
        return const {
          'PlayMedia': 'NETWORK',
          'RecMedia': 'NOT_IMPLEMENTED',
          'RecQualityModes': 'NOT_IMPLEMENTED',
        };
      case 'GetTransportSettings':
        return const {
          'PlayMode': 'NORMAL',
          'RecQualityMode': 'NOT_IMPLEMENTED',
        };
      case 'GetCurrentTransportActions':
        return {
          'Actions': target.media == null
              ? ''
              : 'Play,Pause,Stop,Seek,Next,Previous',
        };
    }
    return null;
  }

  /// `127.1`, `0x7f.1` and the like are addresses to the player as well.
  static final _numeric = RegExp(r'(?:^|\.)(?:0x[0-9a-f]*|[0-9]+)$');

  /// Only streams from elsewhere: a phone must not make the TV open its own
  /// files, or what it offers to itself alone.
  @visibleForTesting
  static bool isStream(Uri uri) {
    if (!uri.isScheme('http') && !uri.isScheme('https')) return false;
    var host = uri.host.toLowerCase();
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty || host == 'localhost' || host.endsWith('.localhost')) {
      return false;
    }
    final address = InternetAddress.tryParse(host);
    if (address == null) {
      return !host.contains(':') && !_numeric.hasMatch(host);
    }
    var bytes = address.rawAddress;
    // An IPv4 address in the form of an IPv6 one.
    if (bytes.length == 16 && bytes.take(10).every((byte) => byte == 0)) {
      bytes = bytes.sublist(12);
      if (address.isLoopback) return false;
    }
    if (bytes.length == 4) {
      return bytes[0] != 127 &&
          bytes[0] != 0 &&
          bytes[0] < 224 &&
          !(bytes[0] == 169 && bytes[1] == 254);
    }
    return !address.isLinkLocal && !address.isMulticast;
  }

  Map<String, Object>? _onRendering(String action, String body) {
    switch (action) {
      case 'GetVolume':
        return {'CurrentVolume': target.volume};
      case 'SetVolume':
        final volume = int.tryParse(Upnp.value(body, 'DesiredVolume') ?? '');
        if (volume == null) throw const _UpnpError(402, 'Invalid Args');
        target.setVolume(volume.clamp(0, 100));
        return const {};
      case 'GetMute':
        return {'CurrentMute': target.muted ? 1 : 0};
      case 'SetMute':
        final muted = Upnp.value(body, 'DesiredMute')?.toLowerCase();
        target.setMuted(muted == '1' || muted == 'true' || muted == 'yes');
        return const {};
      case 'ListPresets':
        return const {'CurrentPresetNameList': 'FactoryDefaults'};
      case 'SelectPreset':
        return const {};
    }
    return null;
  }

  Map<String, Object>? _onConnection(String action) => switch (action) {
    'GetProtocolInfo' => {'Source': '', 'Sink': Upnp.sinkProtocols.join(',')},
    'GetCurrentConnectionIDs' => const {'ConnectionIDs': '0'},
    'GetCurrentConnectionInfo' => const {
      'RcsID': 0,
      'AVTransportID': 0,
      'ProtocolInfo': '',
      'PeerConnectionManager': '',
      'PeerConnectionID': -1,
      'Direction': 'Input',
      'Status': 'OK',
    },
    _ => null,
  };

  // ---- events ---- //

  static final _callback = RegExp(r'<(http://[^>]+)>');

  void _onSubscribe(HttpRequest request, String service) {
    final response = request.response;
    final now = DateTime.now();
    _subscribers.removeWhere((_, subscriber) => subscriber.until.isBefore(now));
    final until = now.add(_subscriptionTime);
    var id = request.headers.value('SID');
    if (id != null) {
      final subscriber = _subscribers[id];
      if (subscriber == null || !subscriber.isFrom(request)) {
        response.statusCode = HttpStatus.preconditionFailed;
        return;
      }
      subscriber.until = until;
    } else {
      final peer = request.connectionInfo?.remoteAddress.address;
      // Events go back to whoever asked, never to a third machine. A phone
      // may name several addresses of its own.
      Uri? callback;
      for (final match in _callback.allMatches(
        request.headers['CALLBACK']?.join() ?? '',
      )) {
        final uri = Uri.tryParse(match[1]!);
        if (uri == null || uri.host != peer) continue;
        callback = uri;
        break;
      }
      if (callback == null) {
        response.statusCode = HttpStatus.preconditionFailed;
        return;
      }
      final own = _subscribers.values.where((other) => other.isFrom(request));
      if (_subscribers.length >= _maxSubscribers ||
          own.length >= _maxSubscribersPerPhone) {
        response.statusCode = HttpStatus.serviceUnavailable;
        return;
      }
      id = 'uuid:${_randomId()}';
      final subscriber = _subscribers[id] = _Subscriber(
        id,
        service,
        callback,
        until,
      );
      _sendEvent(subscriber);
    }
    response.headers
      ..set('SID', id)
      ..set('TIMEOUT', 'Second-${_subscriptionTime.inSeconds}');
  }

  /// Tells the phones that follow along what changed.
  void notifyChange() {
    final now = DateTime.now();
    _subscribers.removeWhere((_, subscriber) => subscriber.until.isBefore(now));
    for (final subscriber in _subscribers.values.toList()) {
      _sendEvent(subscriber);
    }
  }

  String _randomId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  /// One after the other, as they are numbered. What changes while one is on
  /// its way goes into the next.
  void _sendEvent(_Subscriber subscriber) {
    if (subscriber.isDue) return;
    subscriber
      ..isDue = true
      ..sending = subscriber.sending.then((_) {
        subscriber.isDue = false;
        return _deliver(subscriber);
      });
  }

  Future<void> _deliver(_Subscriber subscriber) async {
    final values = switch (subscriber.service) {
      'AVTransport' => <String, Object>{
        'TransportState': target.state.code,
        'TransportStatus': 'OK',
        'CurrentTrackDuration': Upnp.formatTime(target.duration),
        'AVTransportURI': target.media?.uri ?? '',
        'CurrentTrackURI': target.media?.uri ?? '',
      },
      'RenderingControl' => <String, Object>{
        'Volume': target.volume,
        'Mute': target.muted ? 1 : 0,
      },
      _ => <String, Object>{
        'SourceProtocolInfo': '',
        'SinkProtocolInfo': Upnp.sinkProtocols.join(','),
        'CurrentConnectionIDs': '0',
      },
    };
    if (!_subscribers.containsKey(subscriber.id)) return;
    try {
      final request = await _client.openUrl('NOTIFY', subscriber.callback);
      final body = utf8.encode(
        subscriber.service == 'ConnectionManager'
            ? Upnp.propertySet(values)
            : Upnp.lastChange(subscriber.service, values),
      );
      // Nor does it go where the phone sends it on to.
      request.followRedirects = false;
      request.headers
        ..set(HttpHeaders.contentTypeHeader, 'text/xml; charset="utf-8"')
        ..set('NT', 'upnp:event')
        ..set('NTS', 'upnp:propchange')
        ..set('SID', subscriber.id)
        ..set('SEQ', '${subscriber.sequence++}')
        ..contentLength = body.length;
      request.add(body);
      final answer = await request.close().timeout(
        _answerTime,
        onTimeout: () {
          request.abort();
          throw TimeoutException('No answer');
        },
      );
      // Whatever it says does not matter, however long it is.
      await answer.listen(null).cancel();
    } catch (_) {
      _subscribers.remove(subscriber.id);
    }
  }
}

class _Subscriber {
  _Subscriber(this.id, this.service, this.callback, this.until);

  final String id;
  final String service;
  final Uri callback;
  DateTime until;
  int sequence = 0;
  bool isDue = false;

  /// The first event comes after the answer to the request for it.
  Future<void> sending = Future.delayed(const Duration(milliseconds: 100));

  bool isFrom(HttpRequest request) =>
      callback.host == request.connectionInfo?.remoteAddress.address;
}

class _UpnpError implements Exception {
  const _UpnpError(this.code, this.description);

  final int code;
  final String description;
}
