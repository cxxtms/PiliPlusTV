import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/tv/cast/upnp.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

/// Lets phones on the same network find the TV (SSDP, UDP port 1900).
class SsdpResponder {
  SsdpResponder({
    required this.uuid,
    required this.httpPort,
    this.port = 1900,
  });

  final String uuid;
  final int httpPort;
  final int port;

  static final _group = InternetAddress('239.255.255.250');
  static const _maxAge = 1800;
  static const _maxPending = 32;
  static final _notHome = RegExp('^(?:tun|tap|ppp|rmnet|ccmni|dummy|wg)');
  static const _server = 'Android/1.0 UPnP/1.0 PiliPlusTV/1.0';

  /// Often enough that a TV that changed networks is found again soon.
  static const _announceEvery = Duration(seconds: 30);

  RawDatagramSocket? _socket;
  Timer? _timer;
  bool _stopped = false;
  int _pending = 0;
  List<InternetAddress> _addresses = const [];

  late final _targets = [
    'upnp:rootdevice',
    'uuid:$uuid',
    Upnp.deviceType,
    ...Upnp.services.values,
  ];

  Future<void> start() async {
    // Shares the port with other apps that answer searches.
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    if (_stopped) {
      socket.close();
      return;
    }
    socket
      ..multicastHops = 4
      ..listen(_onEvent, onError: (_) {});
    _socket = socket;
    await _announce();
    if (_stopped) return;
    _timer = Timer.periodic(_announceEvery, (_) => _announce());
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    if (_socket case final socket?) {
      for (final address in _addresses) {
        _notify(address, 'ssdp:byebye');
      }
      socket.close();
    }
    _socket = null;
  }

  Future<void> _announce() async {
    await _joinNetworks();
    for (final address in _addresses) {
      _notify(address, 'ssdp:alive');
    }
  }

  Future<void> _joinNetworks() async {
    List<NetworkInterface> interfaces;
    try {
      interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
    } catch (_) {
      return;
    }
    final socket = _socket;
    if (socket == null) return;
    final addresses = <InternetAddress>[];
    for (final interface in interfaces) {
      // A phone at home can't reach the TV through a VPN or mobile data.
      if (_notHome.hasMatch(interface.name)) continue;
      addresses.addAll(interface.addresses);
      try {
        // Again each time: a network that was gone has forgotten it.
        socket.joinMulticast(_group, interface);
      } catch (_) {
        // Already joined.
      }
    }
    _addresses = addresses;
  }

  void _notify(InternetAddress address, String kind) {
    final socket = _socket;
    if (socket == null) return;
    try {
      socket.setRawOption(
        RawSocketOption(
          RawSocketOption.levelIPv4,
          RawSocketOption.IPv4MulticastInterface,
          address.rawAddress,
        ),
      );
    } catch (_) {}
    for (final target in _targets) {
      final lines = [
        'NOTIFY * HTTP/1.1',
        'HOST: ${_group.address}:$port',
        'NT: $target',
        'NTS: $kind',
        'USN: ${_usn(target)}',
        'LOCATION: ${_location(address)}',
        'CACHE-CONTROL: max-age=$_maxAge',
        'SERVER: $_server',
        '',
        '',
      ];
      _send(lines, _group, port);
    }
  }

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    while (true) {
      final datagram = _socket?.receive();
      if (datagram == null) return;
      _onSearch(datagram);
    }
  }

  void _onSearch(Datagram datagram) {
    final request = parseSearch(
      utf8.decode(datagram.data, allowMalformed: true),
    );
    if (request == null) return;
    final address = localAddressFor(datagram.address, _addresses);
    if (address == null) return;
    final targets = request.target == 'ssdp:all'
        ? _targets
        : _targets.where((target) => target == request.target).toList();
    if (targets.isEmpty || _pending >= _maxPending) return;
    _pending++;
    // Spread the answers, as the sender asks with MX.
    final wait = math.Random().nextInt(
      math.min(1000, 200 * request.maxWait),
    );
    Timer(Duration(milliseconds: wait), () {
      _pending--;
      for (final target in targets) {
        _send(
          [
            'HTTP/1.1 200 OK',
            'CACHE-CONTROL: max-age=$_maxAge',
            'DATE: ${HttpDate.format(DateTime.now())}',
            'EXT:',
            'LOCATION: ${_location(address)}',
            'SERVER: $_server',
            'ST: $target',
            'USN: ${_usn(target)}',
            '',
            '',
          ],
          datagram.address,
          datagram.port,
        );
      }
    });
  }

  String _usn(String target) =>
      target.startsWith('uuid:') ? target : 'uuid:$uuid::$target';

  String _location(InternetAddress address) =>
      'http://${address.address}:$httpPort/device.xml';

  void _send(List<String> lines, InternetAddress to, int port) {
    try {
      _socket?.send(utf8.encode(lines.join('\r\n')), to, port);
    } catch (_) {}
  }

  /// What a phone searches for, or null if [message] is no search.
  @visibleForTesting
  static ({String target, int maxWait})? parseSearch(String message) {
    final lines = message.split('\n');
    if (!lines.first.trim().toUpperCase().startsWith('M-SEARCH')) return null;
    String? target;
    var maxWait = 1;
    for (final line in lines.skip(1)) {
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      final value = line.substring(colon + 1).trim();
      switch (line.substring(0, colon).trim().toUpperCase()) {
        case 'ST':
          target = value;
        case 'MX':
          maxWait = (int.tryParse(value) ?? 1).clamp(1, 5);
      }
    }
    return target == null ? null : (target: target, maxWait: maxWait);
  }

  /// The address of this TV that [peer] can reach: the one that shares the
  /// longest prefix with it.
  @visibleForTesting
  static InternetAddress? localAddressFor(
    InternetAddress peer,
    List<InternetAddress> addresses,
  ) {
    if (addresses.contains(peer)) return peer;
    int commonBits(InternetAddress address) {
      final own = address.rawAddress;
      final other = peer.rawAddress;
      var bits = 0;
      for (var i = 0; i < math.min(own.length, other.length); i++) {
        final difference = own[i] ^ other[i];
        if (difference == 0) {
          bits += 8;
          continue;
        }
        return bits + 8 - difference.bitLength;
      }
      return bits;
    }

    InternetAddress? best;
    for (final address in addresses) {
      if (best == null || commonBits(address) > commonBits(best)) {
        best = address;
      }
    }
    return best;
  }
}
