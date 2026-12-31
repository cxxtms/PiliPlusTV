/// The XML side of a DLNA renderer: what it describes itself as, the
/// commands it reads and the answers it writes.
abstract final class Upnp {
  static const deviceType = 'urn:schemas-upnp-org:device:MediaRenderer:1';
  static const avTransport = 'urn:schemas-upnp-org:service:AVTransport:1';
  static const renderingControl =
      'urn:schemas-upnp-org:service:RenderingControl:1';
  static const connectionManager =
      'urn:schemas-upnp-org:service:ConnectionManager:1';

  static const services = {
    'AVTransport': avTransport,
    'RenderingControl': renderingControl,
    'ConnectionManager': connectionManager,
  };

  /// What controllers may send. Everything mpv plays, really.
  static const sinkProtocols = [
    'http-get:*:video/mp4:*',
    'http-get:*:video/x-flv:*',
    'http-get:*:video/x-matroska:*',
    'http-get:*:video/mpeg:*',
    'http-get:*:video/webm:*',
    'http-get:*:application/vnd.apple.mpegurl:*',
    'http-get:*:application/x-mpegURL:*',
    'http-get:*:audio/mp4:*',
    'http-get:*:audio/mpeg:*',
    'http-get:*:audio/flac:*',
    'http-get:*:*:*',
  ];

  /// Characters XML does not allow at all, not even escaped.
  static final _illegal = RegExp(
    '[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\uFFFE\\uFFFF]',
  );

  static String escape(String text) => text
      .replaceAll(_illegal, '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#\d+|\w+);');

  /// In one pass: `&amp;lt;` is `&lt;`, not `<`.
  static String unescape(String text) =>
      text.replaceAllMapped(_entity, (match) {
        final name = match[1]!;
        if (name.startsWith('#')) {
          final code = name.startsWith('#x')
              ? int.tryParse(name.substring(2), radix: 16)
              : int.tryParse(name.substring(1));
          return code == null ||
                  code > 0x10ffff ||
                  (code >= 0xd800 && code < 0xe000)
              ? match[0]!
              : String.fromCharCode(code);
        }
        return switch (name) {
          'amp' => '&',
          'lt' => '<',
          'gt' => '>',
          'quot' => '"',
          'apos' => "'",
          _ => match[0]!,
        };
      });

  /// The text of the first [tag] in [xml], whatever its namespace prefix.
  static String? value(String xml, String tag) {
    final name = '(?:[\\w.-]+:)?${RegExp.escape(tag)}';
    final open = RegExp('<$name(?=[\\s/>])').firstMatch(xml);
    if (open == null) return null;
    final start = xml.indexOf('>', open.end);
    if (start < 0) return null;
    if (xml[start - 1] == '/') return '';
    final close = RegExp('</$name\\s*>').allMatches(xml, start).firstOrNull;
    if (close == null) return null;
    return _text(xml.substring(start + 1, close.start).trim());
  }

  static const _cdata = '<![CDATA[';

  static String _text(String content) {
    final text = StringBuffer();
    var from = 0;
    while (true) {
      final start = content.indexOf(_cdata, from);
      if (start < 0) break;
      final end = content.indexOf(']]>', start);
      if (end < 0) break;
      text
        ..write(unescape(content.substring(from, start)))
        ..write(content.substring(start + _cdata.length, end));
      from = end + 3;
    }
    text.write(unescape(content.substring(from)));
    return '$text';
  }

  static final _soapAction = RegExp(r'#(\w+)"?\s*$');
  static final _bodyAction = RegExp(
    r'<(?:[\w.-]+:)?Body[^>]*>\s*<(?:[\w.-]+:)?(\w+)',
  );

  /// The command in a request; some controllers send a wrong header.
  static String? actionOf(String? header, String body) =>
      _bodyAction.firstMatch(body)?[1] ??
      _soapAction.firstMatch(header ?? '')?[1];

  static String response(
    String serviceType,
    String action,
    Map<String, Object> values,
  ) {
    final fields = values.entries
        .map(
          (field) => '<${field.key}>${escape('${field.value}')}</${field.key}>',
        )
        .join();
    return '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:${action}Response xmlns:u="$serviceType">$fields'
        '</u:${action}Response></s:Body></s:Envelope>';
  }

  static String fault(int code, String description) =>
      '<?xml version="1.0" encoding="utf-8"?>'
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
      's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
      '<s:Body><s:Fault><faultcode>s:Client</faultcode>'
      '<faultstring>UPnPError</faultstring><detail>'
      '<UPnPError xmlns="urn:schemas-upnp-org:control-1-0">'
      '<errorCode>$code</errorCode>'
      '<errorDescription>${escape(description)}</errorDescription>'
      '</UPnPError></detail></s:Fault></s:Body></s:Envelope>';

  static String propertySet(Map<String, Object> values) {
    final properties = values.entries.map((field) {
      final value = escape('${field.value}');
      return '<e:property><${field.key}>$value</${field.key}></e:property>';
    }).join();
    return '<?xml version="1.0" encoding="utf-8"?>'
        '<e:propertyset xmlns:e="urn:schemas-upnp-org:event-1-0">'
        '$properties</e:propertyset>';
  }

  /// The body of an event: the changed [values] of a service.
  static String lastChange(String service, Map<String, Object> values) {
    final namespace = service == 'AVTransport' ? 'AVT' : 'RCS';
    final fields = values.entries.map((field) {
      final channel = field.key == 'Volume' || field.key == 'Mute'
          ? ' channel="Master"'
          : '';
      return '<${field.key}$channel val="${escape('${field.value}')}"/>';
    }).join();
    final change =
        '<Event xmlns="urn:schemas-upnp-org:metadata-1-0/$namespace/">'
        '<InstanceID val="0">$fields</InstanceID></Event>';
    return propertySet({'LastChange': change});
  }

  static String formatTime(Duration time) {
    // mpv can report a moment before the start.
    if (time.isNegative) return '00:00:00';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.inHours)}:${two(time.inMinutes % 60)}:'
        '${two(time.inSeconds % 60)}';
  }

  /// `H+:MM:SS[.F]`, the only form a seek is sent in.
  static Duration? parseTime(String? text) {
    if (text == null) return null;
    final parts = text.trim().split(':');
    if (parts.length != 3) return null;
    final hours = int.tryParse(parts[0]);
    final minutes = int.tryParse(parts[1]);
    final seconds = double.tryParse(parts[2]);
    if (hours == null || minutes == null || seconds == null) return null;
    // Also keeps out what is too large to count with.
    bool isSane(num value) => value >= 0 && value < 100000;
    if (!isSane(hours) || !isSane(minutes) || !isSane(seconds)) return null;
    return Duration(
      hours: hours,
      minutes: minutes,
      milliseconds: (seconds * 1000).round(),
    );
  }

  static String description({
    required String friendlyName,
    required String uuid,
    required String version,
  }) {
    final list = services.entries.map((service) {
      final name = service.key;
      return '<service><serviceType>${service.value}</serviceType>'
          '<serviceId>urn:upnp-org:serviceId:$name</serviceId>'
          '<SCPDURL>/$name/scpd.xml</SCPDURL>'
          '<controlURL>/$name/control</controlURL>'
          '<eventSubURL>/$name/event</eventSubURL></service>';
    }).join();
    return '<?xml version="1.0" encoding="utf-8"?>'
        '<root xmlns="urn:schemas-upnp-org:device-1-0" '
        'xmlns:dlna="urn:schemas-dlna-org:device-1-0">'
        '<specVersion><major>1</major><minor>0</minor></specVersion>'
        '<device><deviceType>$deviceType</deviceType>'
        '<friendlyName>${escape(friendlyName)}</friendlyName>'
        '<manufacturer>PiliPlus TV</manufacturer>'
        '<modelName>PiliPlus TV</modelName>'
        '<modelNumber>${escape(version)}</modelNumber>'
        '<UDN>uuid:$uuid</UDN>'
        '<dlna:X_DLNADOC>DMR-1.50</dlna:X_DLNADOC>'
        '<serviceList>$list</serviceList></device></root>';
  }

  // ---- service descriptions ---- //

  /// Arguments as `name:variable`, answers after `>`.
  static const _actions = {
    'AVTransport': {
      'SetAVTransportURI':
          'InstanceID:A_ARG_TYPE_InstanceID CurrentURI:AVTransportURI '
          'CurrentURIMetaData:AVTransportURIMetaData',
      'GetMediaInfo':
          'InstanceID:A_ARG_TYPE_InstanceID > NrTracks:NumberOfTracks '
          'MediaDuration:CurrentMediaDuration CurrentURI:AVTransportURI '
          'CurrentURIMetaData:AVTransportURIMetaData '
          'NextURI:NextAVTransportURI '
          'NextURIMetaData:NextAVTransportURIMetaData '
          'PlayMedium:PlaybackStorageMedium '
          'RecordMedium:RecordStorageMedium '
          'WriteStatus:RecordMediumWriteStatus',
      'GetTransportInfo':
          'InstanceID:A_ARG_TYPE_InstanceID > '
          'CurrentTransportState:TransportState '
          'CurrentTransportStatus:TransportStatus '
          'CurrentSpeed:TransportPlaySpeed',
      'GetPositionInfo':
          'InstanceID:A_ARG_TYPE_InstanceID > Track:CurrentTrack '
          'TrackDuration:CurrentTrackDuration '
          'TrackMetaData:CurrentTrackMetaData TrackURI:CurrentTrackURI '
          'RelTime:RelativeTimePosition AbsTime:AbsoluteTimePosition '
          'RelCount:RelativeCounterPosition AbsCount:AbsoluteCounterPosition',
      'GetDeviceCapabilities':
          'InstanceID:A_ARG_TYPE_InstanceID > '
          'PlayMedia:PossiblePlaybackStorageMedia '
          'RecMedia:PossibleRecordStorageMedia '
          'RecQualityModes:PossibleRecordQualityModes',
      'GetTransportSettings':
          'InstanceID:A_ARG_TYPE_InstanceID > PlayMode:CurrentPlayMode '
          'RecQualityMode:CurrentRecordQualityMode',
      'GetCurrentTransportActions':
          'InstanceID:A_ARG_TYPE_InstanceID > Actions:CurrentTransportActions',
      'Play': 'InstanceID:A_ARG_TYPE_InstanceID Speed:TransportPlaySpeed',
      'Pause': 'InstanceID:A_ARG_TYPE_InstanceID',
      'Stop': 'InstanceID:A_ARG_TYPE_InstanceID',
      'Seek':
          'InstanceID:A_ARG_TYPE_InstanceID Unit:A_ARG_TYPE_SeekMode '
          'Target:A_ARG_TYPE_SeekTarget',
      'Next': 'InstanceID:A_ARG_TYPE_InstanceID',
      'Previous': 'InstanceID:A_ARG_TYPE_InstanceID',
    },
    'RenderingControl': {
      'ListPresets':
          'InstanceID:A_ARG_TYPE_InstanceID > '
          'CurrentPresetNameList:PresetNameList',
      'SelectPreset':
          'InstanceID:A_ARG_TYPE_InstanceID PresetName:A_ARG_TYPE_PresetName',
      'GetVolume':
          'InstanceID:A_ARG_TYPE_InstanceID Channel:A_ARG_TYPE_Channel > '
          'CurrentVolume:Volume',
      'SetVolume':
          'InstanceID:A_ARG_TYPE_InstanceID Channel:A_ARG_TYPE_Channel '
          'DesiredVolume:Volume',
      'GetMute':
          'InstanceID:A_ARG_TYPE_InstanceID Channel:A_ARG_TYPE_Channel > '
          'CurrentMute:Mute',
      'SetMute':
          'InstanceID:A_ARG_TYPE_InstanceID Channel:A_ARG_TYPE_Channel '
          'DesiredMute:Mute',
    },
    'ConnectionManager': {
      'GetProtocolInfo': '> Source:SourceProtocolInfo Sink:SinkProtocolInfo',
      'GetCurrentConnectionIDs': '> ConnectionIDs:CurrentConnectionIDs',
      'GetCurrentConnectionInfo':
          'ConnectionID:A_ARG_TYPE_ConnectionID > '
          'RcsID:A_ARG_TYPE_RcsID AVTransportID:A_ARG_TYPE_AVTransportID '
          'ProtocolInfo:A_ARG_TYPE_ProtocolInfo '
          'PeerConnectionManager:A_ARG_TYPE_ConnectionManager '
          'PeerConnectionID:A_ARG_TYPE_ConnectionID '
          'Direction:A_ARG_TYPE_Direction Status:A_ARG_TYPE_ConnectionStatus',
    },
  };

  static const _allowed = {
    'TransportState': [
      'STOPPED',
      'PLAYING',
      'PAUSED_PLAYBACK',
      'TRANSITIONING',
      'NO_MEDIA_PRESENT',
    ],
    'TransportStatus': ['OK', 'ERROR_OCCURRED'],
    'A_ARG_TYPE_SeekMode': ['REL_TIME', 'ABS_TIME'],
    'A_ARG_TYPE_Channel': ['Master'],
    'CurrentPlayMode': ['NORMAL'],
    'TransportPlaySpeed': ['1'],
  };

  static const _types = {
    'A_ARG_TYPE_InstanceID': 'ui4',
    'NumberOfTracks': 'ui4',
    'CurrentTrack': 'ui4',
    'RelativeCounterPosition': 'i4',
    'AbsoluteCounterPosition': 'i4',
    'Volume': 'ui2',
    'Mute': 'boolean',
    'A_ARG_TYPE_ConnectionID': 'i4',
    'A_ARG_TYPE_RcsID': 'i4',
    'A_ARG_TYPE_AVTransportID': 'i4',
  };

  /// Sent to followers by themselves, not as part of `LastChange`.
  static const _evented = {
    'SourceProtocolInfo',
    'SinkProtocolInfo',
    'CurrentConnectionIDs',
  };

  static String? serviceDescription(String service) {
    final actions = _actions[service];
    if (actions == null) return null;
    final variables = <String>{};
    final actionList = actions.entries.map((action) {
      var direction = 'in';
      final arguments = StringBuffer();
      for (final word in action.value.split(' ')) {
        if (word == '>') {
          direction = 'out';
          continue;
        }
        if (word.isEmpty) continue;
        final [name, variable] = word.split(':');
        variables.add(variable);
        arguments.write(
          '<argument><name>$name</name><direction>$direction</direction>'
          '<relatedStateVariable>$variable</relatedStateVariable></argument>',
        );
      }
      return '<action><name>${action.key}</name>'
          '<argumentList>$arguments</argumentList></action>';
    }).join();
    final variableList = variables.map((name) {
      final allowed = _allowed[name]
          ?.map((value) => '<allowedValue>$value</allowedValue>')
          .join();
      return '<stateVariable sendEvents="${_evented.contains(name) ? 'yes' : 'no'}">'
          '<name>$name</name>'
          '<dataType>${_types[name] ?? 'string'}</dataType>'
          '${allowed == null ? '' : '<allowedValueList>$allowed</allowedValueList>'}'
          '${name == 'Volume' ? '<allowedValueRange><minimum>0</minimum><maximum>100</maximum><step>1</step></allowedValueRange>' : ''}'
          '</stateVariable>';
    }).join();
    return '<?xml version="1.0" encoding="utf-8"?>'
        '<scpd xmlns="urn:schemas-upnp-org:service-1-0">'
        '<specVersion><major>1</major><minor>0</minor></specVersion>'
        '<actionList>$actionList</actionList>'
        '<serviceStateTable>$variableList'
        '${service == 'ConnectionManager' ? '' : '<stateVariable sendEvents="yes"><name>LastChange</name><dataType>string</dataType></stateVariable>'}'
        '</serviceStateTable></scpd>';
  }
}
