import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/core/bytes/hex.dart';
import 'package:protocol_lab/protocols/haolink/haolink_codec.dart';

/// HaoLink's own vectors: frozen copies of HT_protocol `vectors/*.json`
/// (spec 0.6, written by its tools/make_vectors.py; never edit them here).
List<Map<String, dynamic>> _vectors(String name) =>
    (jsonDecode(File('test/protocols/haolink/vectors/$name.json').readAsStringSync())['vectors'] as List)
        .cast<Map<String, dynamic>>();

Uint8List _bytes(String hexText) => Uint8List.fromList([
  for (var index = 0; index < hexText.length; index += 2) int.parse(hexText.substring(index, index + 2), radix: 16),
]);

String _hex(List<int> bytes) => toHex(bytes, separator: '');

void main() {
  group('CRC-32', () {
    for (final vector in _vectors('crc')) {
      test(vector['name'] as String, () {
        expect(haoLinkCrc32(_bytes(vector['input'] as String)), vector['crc']);
      });
    }
  });

  group('frames: encode and decode byte-exact', () {
    for (final vector in _vectors('frames')) {
      final flags = vector['flags'] as int;
      final message = HaoLinkMessage(
        kind: HaoLinkKind.values[flags & 0x03],
        noReply: flags & 0x04 != 0,
        msgId: vector['msg_id'] as int,
        txn: vector['txn'] as int,
        dst: vector['dst'] as int,
        src: vector['src'] as int,
        status: vector['status'] as int,
        payload: _bytes(vector['payload'] as String),
      );
      test(vector['name'] as String, () {
        expect(_hex(encodeHaoLink(message)), vector['frame']);
        final decoded = decodeHaoLink(_bytes(vector['frame'] as String));
        expect(decoded.frame.error, isNull);
        final back = decoded.message!;
        expect([back.kind, back.noReply, back.msgId, back.txn, back.dst, back.src, back.status, _hex(back.payload)],
            [message.kind, message.noReply, message.msgId, message.txn, message.dst, message.src, message.status, vector['payload']]);
      });
    }
  });

  group('receiver: every stream vector, whole and one byte at a time', () {
    for (final vector in _vectors('streams')) {
      final input = _bytes(vector['input'] as String);
      final expected = (vector['frames'] as List).cast<String>();
      for (final isByteByByte in [false, true]) {
        test('${vector['name']}${isByteByByte ? ' (byte by byte)' : ''}', () {
          final receiver = HaoLinkReceiver(maxPayload: vector['max_payload'] as int);
          final frames = isByteByByte ? [for (final byte in input) ...receiver.feed([byte])] : receiver.feed(input);
          expect(frames.map(_hex).toList(), expected);
          expect(receiver.crcErrors, vector['crc_errors'], reason: 'CRC errors');
          expect(receiver.badHeaders, vector['bad_headers'], reason: 'bad headers');
        });
      }
    }
  });

  test('Inside view: Ping request fields sit at the spec offsets, kind is a 2-bit field', () {
    final frame = decodeHaoLink(_bytes(_vectors('frames').first['frame'] as String)).frame;
    expect(frame.summary, 'Ping request → device 0x01, txn 1');
    expect([for (final field in frame.fields) '${field.name}@${field.offset}+${field.length}'], [
      'magic@0+2', 'version@2+1', 'flags@3+1', 'length@4+2', 'msg_id@6+2', 'txn@8+2',
      'dst@10+1', 'src@11+1', 'status@12+1', 'reserved@13+3', 'payload@16+2', 'CRC-32@18+4',
    ]);
    final kind = frame.fields[2].children.first;
    expect([kind.name, kind.bitShift, kind.bitWidth, kind.value], ['kind', 0, 2, 'request']);
    expect(frame.fields.last.value, endsWith('ok'));
  });

  test('request and response share an exchange key; the response ends it', () {
    final frames = _vectors('frames');
    final request = decodeHaoLink(_bytes(frames[0]['frame'] as String)).frame;
    final response = decodeHaoLink(_bytes(frames[1]['frame'] as String)).frame;
    expect(request.exchange, response.exchange);
    expect([request.endsExchange, response.endsExchange], [false, true]);
  });

  test('a wrong CRC is an error, not an exception, and says what was expected', () {
    final bytes = _bytes(_vectors('frames').first['frame'] as String);
    bytes[16] ^= 0x01;
    final decoded = decodeHaoLink(bytes);
    expect(decoded.message, isNull);
    expect(decoded.frame.error, contains('CRC wrong'));
    expect(decoded.frame.fields.last.value, contains('expected'));
  });

  test('the decoder never throws: every cut of a frame and random bytes', () {
    final frame = _bytes(_vectors('frames').first['frame'] as String);
    for (var length = 0; length < frame.length; length++) {
      expect(decodeHaoLink(Uint8List.sublistView(frame, 0, length)).frame.error, isNotNull);
    }
    final random = Random(7);
    for (var round = 0; round < 500; round++) {
      final bytes = Uint8List.fromList(List.generate(random.nextInt(40), (_) => random.nextInt(256)));
      if (random.nextBool() && bytes.length > 1) bytes.setRange(0, 2, [0xa5, 0x5a]);
      decodeHaoLink(bytes);
    }
  });

  test('encode refuses what the spec never sends', () {
    expect(() => encodeHaoLink(const HaoLinkMessage(kind: HaoLinkKind.request, msgId: 0, txn: 1)), throwsArgumentError);
    expect(() => encodeHaoLink(const HaoLinkMessage(kind: HaoLinkKind.notUsed, msgId: 1, txn: 1)), throwsArgumentError);
    expect(() => encodeHaoLink(const HaoLinkMessage(kind: HaoLinkKind.request, msgId: 1, txn: 1, status: 4)), throwsArgumentError);
    expect(() => encodeHaoLink(const HaoLinkMessage(kind: HaoLinkKind.event, msgId: 0x23, txn: 1, noReply: true)), throwsArgumentError);
  });
}
