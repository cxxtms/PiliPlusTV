import 'package:PiliPlus/tv/cast/cast_resolver.dart';
import 'package:PiliPlus/tv/cast/upnp.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:dlna_dart/xmlParser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('commands of the phone app', () {
    // Made by the library the phone app casts with.
    const url =
        'https://upos-hz.bilivideo.com/upgcxcode/21/43/12345674321/'
        '12345674321-1-192.mp4?e=ig8&deadline=1&os=<x>&sign="a"';
    const title = '【4K】Tom & Jerry <猫和老鼠> \'1\'';
    final body = XmlText.setPlayURLXml(url, title: title, type: VideoMime.any);

    test('action, address and title come back unchanged', () {
      expect(Upnp.actionOf(null, body), 'SetAVTransportURI');
      expect(Upnp.value(body, 'CurrentURI'), url);
      final metadata = Upnp.value(body, 'CurrentURIMetaData')!;
      expect(Upnp.value(metadata, 'title'), title);
    });

    test('seek', () {
      final seek = XmlText.seekToXml('01:02:03');
      expect(Upnp.actionOf('"urn:x:service:AVTransport:1#Seek"', seek), 'Seek');
      expect(
        Upnp.parseTime(Upnp.value(seek, 'Target')),
        const Duration(hours: 1, minutes: 2, seconds: 3),
      );
    });
  });

  test('the phone app reads the description', () {
    final info = DeviceInfoParser(
      Upnp.description(
        friendlyName: 'TV <客厅> & more',
        uuid: '1-2',
        version: '1.0',
      ),
    ).parse(Uri.parse('http://10.0.0.5:4000/device.xml'));
    final device = DLNADevice(info);
    expect(info.friendlyName, 'TV <客厅> & more');
    expect(
      device.controlURL('AVTransport'),
      'http://10.0.0.5:4000/AVTransport/control',
    );
    expect(
      device.controlURL('RenderingControl'),
      'http://10.0.0.5:4000/RenderingControl/control',
    );
  });

  test('escapes are undone once', () {
    expect(Upnp.unescape('&amp;lt;b&amp;gt; &#20013;&#x6587;'), '&lt;b&gt; 中文');
    expect(
      Upnp.unescape(Upnp.escape('<a href="x">\'&amp;')),
      '<a href="x">\'&amp;',
    );
  });

  test('times', () {
    expect(
      Upnp.formatTime(const Duration(minutes: 65, seconds: 7)),
      '01:05:07',
    );
    expect(
      Upnp.parseTime('0:00:01.5'),
      const Duration(milliseconds: 1500),
    );
    for (final bad in ['', '12', '1:2', 'a:b:c', '0:0:-1', '0:0:NaN']) {
      expect(Upnp.parseTime(bad), isNull, reason: bad);
    }
  });

  test('every service has a description', () {
    for (final service in Upnp.services.keys) {
      expect(Upnp.serviceDescription(service), contains('<action>'));
    }
  });

  group('cid in the address of a stream', () {
    final cases = {
      'https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/65/43/1234564365/'
              '1234564365-1-192.mp4?a=1':
          1234564365,
      'https://xy1x2x3x4xy.mcdn.bilivideo.cn:8082/v1/resource/'
              '987654321-1-30080.m4s?agrr=0':
          987654321,
      'https://a.bilivideo.com/upgcxcode/65/43/1234564365/'
              '1234564365_nb3-1-16.mp4':
          1234564365,
      'http://192.168.1.4:9000/movie.mp4': null,
      'https://example.com/2024-1-1.mp4': null,
    };
    cases.forEach((url, cid) {
      test(url, () => expect(CastResolver.cidOf(Uri.parse(url)), cid));
    });
  });

  group('what else may arrive', () {
    test('an empty tag, CDATA in pieces, no end', () {
      expect(Upnp.value('<a><Uri x="1"/><b>2</b></a>', 'Uri'), '');
      expect(
        Upnp.value('<t><![CDATA[a]]]]><![CDATA[>b]]> &amp; c</t>', 't'),
        'a]]>b & c',
      );
      expect(Upnp.value('<t>x', 't'), isNull);
      expect(Upnp.value('<title2>x</title2>', 'title'), isNull);
    });

    test('characters XML does not allow are left out', () {
      final text = Upnp.unescape('a&#0;b&#x8;c&#10;d');
      expect(Upnp.escape(text), 'abc\nd');
    });

    test('a moment before the start is the start', () {
      expect(Upnp.formatTime(const Duration(milliseconds: -40)), '00:00:00');
    });

    test('hostile input takes no time', () {
      final watch = Stopwatch()..start();
      final line = '_' * 5000;
      CastResolver.cidOf(Uri.parse('http://a.bilivideo.com/12345${line}z'));
      Upnp.value('<CurrentURI>' * 20000, 'CurrentURI');
      expect(watch.elapsedMilliseconds, lessThan(500));
    });

    test('videos from elsewhere are not looked up', () {
      final own = Uri.parse('http://nas.local/20250101-1-2.mp4');
      expect(CastResolver.cidOf(own), isNull);
      expect(
        CastResolver.isBilibili(Uri.parse('https://a.akamaized.net/x')),
        isFalse,
      );
      expect(
        CastResolver.isBilibili(
          Uri.parse('https://upos-hz-mirrorakam.akamaized.net/x'),
        ),
        isTrue,
      );
    });
  });
}
