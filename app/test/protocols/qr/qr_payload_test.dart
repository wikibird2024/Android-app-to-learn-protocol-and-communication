import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/core/inspect/frame.dart';
import 'package:protocol_lab/protocols/qr/qr_payload.dart';

Field _field(Frame frame, String name) => [
  for (final field in frame.fields) ...[field, ...field.children],
].firstWhere((field) => field.name == name);

/// The bytes a field covers, as text.
String _covered(QrPayload payload, String name) {
  final field = _field(payload.frames.first, name);
  return utf8.decode(payload.frames.first.bytes.sublist(field.offset, field.end));
}

void main() {
  group('base38', () {
    test('5, 4 and 2 characters hold 3, 2 and 1 bytes; encode is the inverse', () {
      for (final bytes in [
        [0x00],
        [0xff],
        [0x12, 0x34],
        [0xff, 0xff, 0xff],
        [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
      ]) {
        final text = base38Encode(bytes);
        expect(base38Decode(text), bytes, reason: text);
      }
      expect(base38Encode([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]).length, 19); // 5+5+5+4
    });

    test('rejects a character outside the alphabet, a 1-character tail, a chunk too big', () {
      expect(() => base38Decode('AB:CD'), throwsFormatException);
      expect(() => base38Decode('ABCDEF'), throwsFormatException);
      expect(() => base38Decode('....'), throwsFormatException); // 38^4-1 > 0xffff
    });
  });

  group('Matter', () {
    // connectedhomeip's example apps print these: test vendor 0xFFF1,
    // discriminator 3840, passcode 20202021.
    for (final (code, productId, discovery) in [
      ('MT:Y.K9042C00KA0648G00', '0x8000', 'BLE'),
      ('MT:-24J0AFN00KA0648G00', '0x8001', 'on network'),
    ]) {
      test('$code decodes to the sample values', () {
        final payload = decodeQrText(code);
        expect(payload.kind, QrKind.matter);
        expect(payload.error, isNull);
        expect(payload.values, {
          'version': '0',
          'vendorId': '0xfff1',
          'productId': productId,
          'flow': '0',
          'discovery': discovery,
          'discriminator': '3840',
          'passcode': '20202021',
        });
        expect(payload.frames, hasLength(2), reason: 'QR text, then the 88-bit payload');
        final bits = payload.frames[1];
        expect(bits.bytes, hasLength(11));
        expect(_field(bits, 'vendor id').note, contains('test vendor'));
        expect(_field(bits, 'BLE').value, discovery == 'BLE' ? 'yes' : 'no');
        expect(_field(bits, 'BLE').bitShift, 6, reason: 'bit 38 = byte 4, bit 6');
        expect(bits.redecode!(bits.bytes).summary, bits.summary, reason: 'the what-if editor rebuilds it');
      });
    }

    test('a broken code still gives a frame with an error', () {
      final payload = decodeQrText('MT:Y.K9');
      expect(payload.kind, QrKind.matter);
      expect(payload.error, isNotNull);
      expect(decodeQrText('MT:AB:CD').error, contains('alphabet'));
    });

    test('padding bits set is an error', () {
      final bytes = base38Decode('Y.K9042C00KA0648G00');
      bytes[10] |= 0xf0;
      expect(matterPayload(bytes).frame.error, 'padding bits must be 0');
    });
  });

  group('Wi-Fi', () {
    test('reads T, S, P, H and undoes the escapes', () {
      final payload = decodeQrText(r'WIFI:T:WPA;S:Lab\;net;P:pa\\ss\:1;H:true;;');
      expect(payload.kind, QrKind.wifi);
      expect(payload.error, isNull);
      expect(payload.values, {'security': 'WPA', 'ssid': 'Lab;net', 'password': r'pa\ss:1', 'hidden': 'true'});
      expect(_covered(payload, 'network (S)'), r'S:Lab\;net', reason: 'the field covers the escaped bytes');
    });

    test('any order, an escaped comma, a UTF-8 name', () {
      final payload = decodeQrText(r'WIFI:S:Café\,2;P:x;T:WPA;;');
      expect(payload.values['ssid'], 'Café,2');
      expect(_covered(payload, 'password (P)'), 'P:x', reason: 'byte offsets after a 2-byte é');
    });

    test('no network name or no closing ";;" is an error, never a throw', () {
      expect(decodeQrText('WIFI:T:WPA;P:x;;').error, contains('no S:'));
      expect(decodeQrText('WIFI:S:lab').error, contains('closing'));
      expect(decodeQrText('WIFI:junk;;').error, contains('key:'));
    });
  });

  test('ESP32 provisioning JSON', () {
    const text = '{"ver":"v1","name":"PROV_01B1E8","pop":"abcd1234","transport":"ble"}';
    final payload = decodeQrText(text);
    expect(payload.kind, QrKind.espProvisioning);
    expect(payload.values, {'ver': 'v1', 'name': 'PROV_01B1E8', 'pop': 'abcd1234', 'transport': 'ble'});
    expect(_covered(payload, 'proof of possession'), '"pop":"abcd1234"');
    expect(decodeQrText('{"a":1}').kind, QrKind.text, reason: 'other JSON is plain text');
    expect(decodeQrText('{broken').kind, QrKind.text);
  });

  group('links', () {
    test('mqtt with user, host, port and path', () {
      final payload = decodeQrText('mqtt://bob:secret@broker.lan:1884/lab');
      expect(payload.kind, QrKind.link);
      expect(payload.values, {'scheme': 'mqtt', 'userInfo': 'bob:secret', 'host': 'broker.lan', 'port': '1884', 'path': '/lab'});
      expect(_covered(payload, 'host'), 'broker.lan');
      expect(_covered(payload, 'port'), ':1884');
    });

    test('no port: the scheme names its default', () {
      final payload = decodeQrText('coap://192.168.1.9/sensors');
      expect(payload.values['port'], '');
      expect(_field(payload.frames.first, 'scheme').note, 'default port 5683');
    });

    test('plain text and odd bytes stay text', () {
      expect(decodeQrText('hello').kind, QrKind.text);
      expect(decodeQr(Uint8List.fromList([0xff, 0xfe, 0x00])).kind, QrKind.text);
    });
  });
}
