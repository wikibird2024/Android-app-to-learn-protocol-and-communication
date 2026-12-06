import 'dart:convert';
import 'dart:typed_data';

import '../../core/bytes/hex.dart';
import '../../core/inspect/frame.dart';
import 'base38.dart';

export 'base38.dart';

/// What a QR code's text is. A QR symbol only carries bytes; these are the
/// text conventions people put in them.
enum QrKind {
  wifi('Wi-Fi network'),
  matter('Matter pairing code'),
  espProvisioning('ESP32 provisioning'),
  link('link'),
  text('text');

  const QrKind(this.title);
  final String title;
}

/// A decoded QR code: its kind, its values by name and the frames the
/// Inside tab shows.
class QrPayload {
  const QrPayload({required this.kind, required this.text, required this.frames, this.values = const {}});

  final QrKind kind;
  final String text;

  /// wifi: security, ssid, password, hidden. matter: version, vendorId,
  /// productId, flow, discovery, discriminator, passcode.
  /// espProvisioning: the JSON keys (ver, name, pop, transport, ...).
  /// link: scheme, userInfo, host, port, path.
  final Map<String, String> values;

  /// The QR text first; a Matter code adds its decoded 88-bit payload.
  final List<Frame> frames;

  /// The first frame's error, if any part broke its format.
  String? get error => frames.map((frame) => frame.error).whereType<String>().firstOrNull;
}

const qrProtocol = 'QR';

/// Decodes the bytes a scanner read. Never throws: bad input gives a frame
/// with an `error`.
QrPayload decodeQr(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  if (text.startsWith('WIFI:')) return _wifi(text, bytes);
  if (text.startsWith('MT:')) return _matter(text, bytes);
  if (text.trimLeft().startsWith('{')) {
    final provisioning = _espProvisioning(text, bytes);
    if (provisioning != null) return provisioning;
  }
  return _link(text, bytes) ??
      QrPayload(kind: QrKind.text, text: text, frames: [Frame.raw(qrProtocol, bytes, summary: 'text: $text')]);
}

QrPayload decodeQrText(String text) => decodeQr(Uint8List.fromList(utf8.encode(text)));

/// Byte offset of character [index] (an SSID may hold UTF-8).
int _byteAt(String text, int index) => utf8.encode(text.substring(0, index)).length;

Field _span(String text, String name, int start, int end, String value, {String note = ''}) {
  final from = _byteAt(text, start);
  return Field(name, from, _byteAt(text, end) - from, value, note: note);
}

// ---------------------------------------------------------------- Wi-Fi

const _wifiNames = {'T': 'security (T)', 'S': 'network (S)', 'P': 'password (P)', 'H': 'hidden (H)'};
const _wifiKeys = {'T': 'security', 'S': 'ssid', 'P': 'password', 'H': 'hidden'};
const _wifiSecurity = {'WPA': 'WPA family, with a password', 'WEP': 'WEP: old and broken', 'nopass': 'open: no password'};

/// `WIFI:T:WPA;S:Lab net;P:pa\;ss;;` — parts end at an unescaped `;`, a
/// backslash keeps the next character (`\;`, `\:`, `\,`, `\\`, `\"`).
QrPayload _wifi(String text, Uint8List bytes) {
  final fields = [Field('scheme', 0, 5, 'WIFI:', note: 'a Wi-Fi network to join')];
  final values = <String, String>{};
  String? error;
  var index = 5;
  while (index < text.length) {
    if (text[index] == ';') {
      index++;
      continue;
    }
    final start = index;
    var isEscaped = false;
    while (index < text.length && (isEscaped || text[index] != ';')) {
      isEscaped = !isEscaped && text[index] == r'\';
      index++;
    }
    final part = text.substring(start, index);
    final colon = part.indexOf(':');
    if (colon <= 0) {
      error ??= 'part "$part" has no "key:"';
      fields.add(_span(text, 'unknown part', start, index, part));
      continue;
    }
    final key = part.substring(0, colon);
    final value = part.substring(colon + 1).replaceAllMapped(RegExp(r'\\(.)'), (match) => match[1]!);
    values[_wifiKeys[key] ?? key] = value;
    fields.add(_span(
      text,
      _wifiNames[key] ?? 'other ($key)',
      start,
      index,
      key == 'P' ? '"$value"' : value,
      note: switch (key) {
        'T' => _wifiSecurity[value] ?? 'security type',
        'S' => 'the network name (SSID)',
        'P' => 'in clear text: anyone who sees the code can join',
        'H' => value == 'true' ? 'the network does not announce itself' : '',
        _ => 'not read by most phones',
      },
    ));
  }
  if (!text.endsWith(';')) error ??= 'no closing ";;"';
  if ((values['ssid'] ?? '').isEmpty) error ??= 'no S: (network name)';
  final security = values['security'] ?? 'nopass';
  return QrPayload(
    kind: QrKind.wifi,
    text: text,
    values: values,
    frames: [Frame(protocol: qrProtocol, summary: 'Wi-Fi "${values['ssid'] ?? ''}" ($security)', bytes: bytes, fields: fields, error: error)],
  );
}

// ---------------------------------------------------------------- Matter

/// `MT:` + base38 of an 88-bit payload (Matter Core spec 5.1.3,
/// connectedhomeip `SetupPayload.h`).
QrPayload _matter(String text, Uint8List bytes) {
  final body = text.substring(3);
  final chunks = <Field>[
    for (var start = 0; start < body.length; start += 5)
      () {
        final chunk = body.substring(start, start + 5 > body.length ? body.length : start + 5);
        try {
          final decoded = base38Decode(chunk);
          return Field('chunk ${start ~/ 5 + 1}', 3 + start, chunk.length, toHex(decoded), note: '${chunk.length} characters → ${decoded.length} bytes');
        } on FormatException catch (error) {
          return Field('chunk ${start ~/ 5 + 1}', 3 + start, chunk.length, chunk, note: error.message);
        }
      }(),
  ];
  final fields = [
    Field('prefix', 0, 3, 'MT:', note: 'a Matter pairing code'),
    Field('base38 text', 3, body.length, '${body.length} characters', note: '38 safe characters: 3 bytes in every 5', children: chunks),
  ];
  try {
    final payload = matterPayload(base38Decode(body));
    return QrPayload(
      kind: QrKind.matter,
      text: text,
      values: payload.values,
      frames: [Frame(protocol: qrProtocol, summary: 'Matter code, ${payload.frame.summary}', bytes: bytes, fields: fields), payload.frame],
    );
  } on FormatException catch (error) {
    return QrPayload(
      kind: QrKind.matter,
      text: text,
      frames: [Frame(protocol: qrProtocol, summary: 'Matter code (broken)', bytes: bytes, fields: fields, error: error.message)],
    );
  }
}

const _flows = {0: 'standard: ready after power-on', 1: 'press something on the device first', 2: 'custom: follow the maker\'s steps', 3: 'reserved'};
const _invalidPasscodes = {0, 11111111, 22222222, 33333333, 44444444, 55555555, 66666666, 77777777, 88888888, 99999999, 12345678, 87654321};

/// The 88-bit payload, least significant bit first: version 3, vendor id
/// 16, product id 16, commissioning flow 2, discovery 8, discriminator 12,
/// passcode 27, padding 4. Bytes after the 11th are optional TLV data.
({Frame frame, Map<String, String> values}) matterPayload(Uint8List payload) {
  int bits(int first, int width) {
    var value = 0;
    for (var index = 0; index < width; index++) {
      final bit = first + index;
      if (bit >> 3 < payload.length && (payload[bit >> 3] >> (bit & 7)) & 1 == 1) value |= 1 << index;
    }
    return value;
  }

  Field place(String name, int first, int width, String value, {String note = '', List<Field> children = const []}) {
    final firstByte = first >> 3;
    final lastByte = (first + width - 1) >> 3;
    final where = width == 1 ? 'bit $first' : 'bits $first–${first + width - 1}';
    return Field(name, firstByte, lastByte - firstByte + 1, value, note: note.isEmpty ? where : '$where · $note', children: children);
  }

  Field flag(String name, int bit, String note) =>
      Field(name, bit >> 3, 1, bits(bit, 1) == 1 ? 'yes' : 'no', note: note, bitShift: bit & 7, bitWidth: 1);

  if (payload.length < 11) {
    return (
      frame: Frame(protocol: 'Matter payload', summary: '${payload.length} bytes', bytes: payload, error: 'needs 11 bytes (88 bits), has ${payload.length}', redecode: (bytes) => matterPayload(bytes).frame),
      values: const <String, String>{},
    );
  }
  final version = bits(0, 3);
  final vendorId = bits(3, 16);
  final productId = bits(19, 16);
  final flow = bits(35, 2);
  final discovery = bits(37, 8);
  final discriminator = bits(45, 12);
  final passcode = bits(57, 27);
  final padding = bits(84, 4);
  final ways = [if (discovery & 1 != 0) 'SoftAP', if (discovery & 2 != 0) 'BLE', if (discovery & 4 != 0) 'on network'];
  final fields = [
    place('version', 0, 3, '$version', note: version == 0 ? 'Matter 1.x' : 'unknown version'),
    place('vendor id', 3, 16, hex16(vendorId), note: vendorId >= 0xfff1 && vendorId <= 0xfff4 ? 'a test vendor id' : 'from the CSA vendor list'),
    place('product id', 19, 16, hex16(productId)),
    place('commissioning flow', 35, 2, '$flow', note: _flows[flow]!),
    place('discovery', 37, 8, ways.isEmpty ? 'none' : ways.join(', '), note: 'how the phone finds it to pair', children: [
      flag('SoftAP', 37, 'the device opens its own Wi-Fi'),
      flag('BLE', 38, 'Bluetooth LE advertising'),
      flag('on network', 39, 'already on IP: found by DNS-SD'),
    ]),
    place('discriminator', 45, 12, '$discriminator', note: 'tells devices apart while pairing; the 11-digit code keeps only its top 4 bits'),
    place('passcode', 57, 27, passcode.toString().padLeft(8, '0'), note: _invalidPasscodes.contains(passcode) ? 'not allowed by the spec (too easy to guess)' : 'the secret: proves you hold the device'),
    place('padding', 84, 4, '$padding', note: 'always 0'),
    if (payload.length > 11) Field('optional TLV data', 11, payload.length - 11, '${payload.length - 11} bytes', note: 'extras such as a serial number; not decoded here'),
  ];
  return (
    frame: Frame(
      protocol: 'Matter payload',
      summary: 'vendor ${hex16(vendorId)} product ${hex16(productId)}, discriminator $discriminator${ways.isEmpty ? '' : ', ${ways.join('/')}'}',
      bytes: payload,
      fields: fields,
      error: padding != 0 ? 'padding bits must be 0' : null,
      redecode: (bytes) => matterPayload(bytes).frame,
    ),
    values: {
      'version': '$version',
      'vendorId': hex16(vendorId),
      'productId': hex16(productId),
      'flow': '$flow',
      'discovery': ways.join(', '),
      'discriminator': '$discriminator',
      'passcode': passcode.toString().padLeft(8, '0'),
    },
  );
}

// ---------------------------------------------------------------- ESP32 provisioning

const _provisioningNames = {
  'ver': ('format version', ''),
  'name': ('device name', 'what the device advertises (PROV_...)'),
  'pop': ('proof of possession', 'a short secret: only who holds the device can provision it'),
  'transport': ('transport', ''),
  'username': ('user name', 'security scheme 2'),
  'network': ('network', ''),
};

/// Espressif's provisioning QR: `{"ver":"v1","name":"PROV_01B1E8","pop":"abcd1234","transport":"ble"}`.
QrPayload? _espProvisioning(String text, Uint8List bytes) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (json is! Map<String, dynamic> || json['ver'] == null || json['name'] == null) return null;
  final values = {for (final entry in json.entries) entry.key: '${entry.value}'};
  final fields = <Field>[];
  for (final entry in json.entries) {
    final keyAt = text.indexOf('"${entry.key}"');
    if (keyAt < 0) continue;
    final encoded = jsonEncode(entry.value);
    final valueAt = text.indexOf(encoded, keyAt + entry.key.length + 2);
    final end = valueAt < 0 ? keyAt + entry.key.length + 2 : valueAt + encoded.length;
    final (name, note) = _provisioningNames[entry.key] ?? (entry.key, '');
    fields.add(_span(
      text,
      name,
      keyAt,
      end,
      values[entry.key]!,
      note: entry.key == 'transport' ? (entry.value == 'ble' ? 'Bluetooth LE' : entry.value == 'softap' ? 'the device\'s own Wi-Fi access point' : '') : note,
    ));
  }
  return QrPayload(
    kind: QrKind.espProvisioning,
    text: text,
    values: values,
    frames: [Frame(protocol: qrProtocol, summary: 'ESP32 provisioning: ${values['name']} over ${values['transport'] ?? '?'}', bytes: bytes, fields: fields)],
  );
}

// ---------------------------------------------------------------- links

const defaultPorts = {'mqtt': 1883, 'mqtts': 8883, 'http': 80, 'https': 443, 'ws': 80, 'wss': 443, 'coap': 5683, 'coaps': 5684};

/// `scheme://user:pass@host:port/path?query`.
QrPayload? _link(String text, Uint8List bytes) {
  final scheme = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*)://').firstMatch(text);
  final uri = Uri.tryParse(text);
  if (scheme == null || uri == null) return null;
  final authorityStart = scheme.end;
  var authorityEnd = text.indexOf(RegExp(r'[/?#]'), authorityStart);
  if (authorityEnd < 0) authorityEnd = text.length;
  final authority = text.substring(authorityStart, authorityEnd);
  final at = authority.lastIndexOf('@');
  final hostStart = authorityStart + at + 1;
  final portColon = authority.startsWith('[') || authority.contains(']') ? authority.indexOf(':', authority.indexOf(']')) : authority.lastIndexOf(':');
  final hasPort = portColon > at;
  final hostEnd = hasPort ? authorityStart + portColon : authorityEnd;
  final name = uri.scheme.toLowerCase();
  final fields = [
    _span(text, 'scheme', 0, scheme.end, '$name://', note: defaultPorts.containsKey(name) ? 'default port ${defaultPorts[name]}' : ''),
    if (at >= 0) _span(text, 'user info', authorityStart, hostStart, uri.userInfo, note: 'user:password in clear text'),
    _span(text, 'host', hostStart, hostEnd, uri.host),
    if (hasPort) _span(text, 'port', hostEnd, authorityEnd, '${uri.port}'),
    if (authorityEnd < text.length) _span(text, 'path', authorityEnd, text.length, text.substring(authorityEnd)),
  ];
  return QrPayload(
    kind: QrKind.link,
    text: text,
    values: {
      'scheme': name,
      'userInfo': uri.userInfo,
      'host': uri.host,
      'port': hasPort ? '${uri.port}' : '',
      'path': uri.path,
    },
    frames: [Frame(protocol: qrProtocol, summary: 'link $text', bytes: bytes, fields: fields, error: uri.host.isEmpty ? 'no host' : null)],
  );
}
