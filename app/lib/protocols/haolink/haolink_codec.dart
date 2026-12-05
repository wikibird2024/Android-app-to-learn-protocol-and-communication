import 'dart:typed_data';

import '../../core/bytes/hex.dart' show toHex;
import '../../core/inspect/frame.dart';
import '../field_reader.dart';

/// HaoLink: Hao Tran's own packet protocol between a microcontroller and a
/// PC or phone (spec 0.6, `~/HaoTran/personal/HT_protocol`, Part 1). One
/// frozen frame on every link (UART, USB, BLE, TCP, RS-485):
///
///   [A5 5A][ver][flags][length u16][msg_id u16][txn u16][dst][src][status][00 00 00][payload][CRC-32]
///    └──────────────────────────── header: 16 bytes ───────────────────────────┘
///
/// Every number little-endian. The CRC-32 (zlib's) covers byte 2 to the end
/// of the payload. Tested byte-exact against HaoLink's own vectors
/// (`test/protocols/haolink/vectors/`).
const haoLinkHeaderSize = 16;

/// Header + CRC: a frame is this plus the payload.
const haoLinkOverhead = 20;
const haoLinkVersion = 1;
const haoLinkHostAddress = 0x00;
const haoLinkDeviceAddress = 0x01;
const haoLinkBroadcastAddress = 0xff;
const haoLinkMaxPayload = 0xffff;

enum HaoLinkKind {
  request,
  response,
  event,

  /// Kind 3 is never sent; a receiver treats it as "not a frame".
  notUsed,
}

/// Result codes in a response header (Part 1 §6).
const haoLinkStatusNames = {
  0: 'ok',
  1: 'unknown_msg',
  2: 'bad_length',
  3: 'bad_param',
  4: 'busy',
  5: 'not_ready',
  6: 'not_allowed',
  7: 'failed',
  8: 'unsupported',
  9: 'accepted',
};

/// Core messages every HaoLink device shares (Part 2; ids from the spec's
/// `schema/core.toml`). Ids 0x0100-0x0FFF are shared modules, 0x1000 and up
/// belong to each project.
const haoLinkCoreMessages = {
  0x0001: 'Ping',
  0x0002: 'GetInfo',
  0x0003: 'Heartbeat',
  0x0004: 'GetStats',
  0x0005: 'Reset',
  0x0006: 'StopAll',
  0x0010: 'ParamGet',
  0x0011: 'ParamSet',
  0x0020: 'Log',
  0x0021: 'Fault',
  0x0022: 'JobDone',
  0x0023: 'Boot',
  0x0030: 'UpgradeBegin',
  0x0031: 'UpgradeWrite',
  0x0032: 'UpgradeCommit',
  0x0033: 'UpgradeAbort',
};

String haoLinkMessageName(int msgId) =>
    haoLinkCoreMessages[msgId] ??
    switch (msgId) {
      0 => 'msg 0x0000 (never sent)',
      < 0x0100 => 'core ${hex16(msgId)}',
      < 0x1000 => 'module ${hex16(msgId)}',
      _ => 'project ${hex16(msgId)}',
    };

String haoLinkAddressName(int address) => switch (address) {
  0x00 => 'host',
  0xff => 'broadcast',
  >= 0xe0 => 'host ${hex8(address)}',
  _ => 'device ${hex8(address)}',
};

// ---- CRC -----------------------------------------------------------------

final _crcTable = List<int>.generate(256, (index) {
  var value = index;
  for (var bit = 0; bit < 8; bit++) {
    value = (value & 1) != 0 ? (value >> 1) ^ 0xedb88320 : value >> 1;
  }
  return value;
});

/// CRC-32/ISO-HDLC (zlib, Ethernet, PNG): reflected 0xEDB88320, start and
/// final XOR 0xFFFFFFFF. Check value: "123456789" → 0xCBF43926.
int haoLinkCrc32(List<int> bytes, [int start = 0, int? end]) {
  var crc = 0xffffffff;
  for (var index = start; index < (end ?? bytes.length); index++) {
    crc = (crc >> 8) ^ _crcTable[(crc ^ bytes[index]) & 0xff];
  }
  return crc ^ 0xffffffff;
}

// ---- Encode --------------------------------------------------------------

class HaoLinkMessage {
  const HaoLinkMessage({
    required this.kind,
    required this.msgId,
    required this.txn,
    this.dst = haoLinkDeviceAddress,
    this.src = haoLinkHostAddress,
    this.status = 0,
    this.noReply = false,
    this.payload = const [],
  });

  final HaoLinkKind kind;
  final int msgId;

  /// Request: chosen by the host. Response: copied from the request. Event:
  /// the device's event counter.
  final int txn;
  final int dst;
  final int src;

  /// 0 in requests and events; the result in a response.
  final int status;

  /// Requests only: the device runs it and sends no response.
  final bool noReply;
  final List<int> payload;

  int get flags => kind.index | (noReply ? 0x04 : 0);

  /// Throws [ArgumentError] with the rule broken, before anything is sent.
  void check() {
    if (kind == HaoLinkKind.notUsed) throw ArgumentError('kind 3 is never sent');
    if (msgId < 1 || msgId > 0xffff) throw ArgumentError('msg_id 1..0xFFFF (0 is never sent)');
    if (txn < 0 || txn > 0xffff) throw ArgumentError('txn 0..0xFFFF');
    if (dst < 0 || dst > 0xff || src < 0 || src > 0xff) throw ArgumentError('addresses 0..0xFF');
    if (status < 0 || status > 0xff) throw ArgumentError('status 0..255');
    if (status != 0 && kind != HaoLinkKind.response) throw ArgumentError('status is 0 in requests and events');
    if (noReply && kind != HaoLinkKind.request) throw ArgumentError('no_reply is for requests only');
    if (payload.length > haoLinkMaxPayload) throw ArgumentError('payload at most 65535 bytes');
  }
}

Uint8List encodeHaoLink(HaoLinkMessage message) {
  message.check();
  final length = message.payload.length;
  final frame = Uint8List(haoLinkOverhead + length);
  final view = ByteData.sublistView(frame)
    ..setUint8(0, 0xa5)
    ..setUint8(1, 0x5a)
    ..setUint8(2, haoLinkVersion)
    ..setUint8(3, message.flags)
    ..setUint16(4, length, Endian.little)
    ..setUint16(6, message.msgId, Endian.little)
    ..setUint16(8, message.txn, Endian.little)
    ..setUint8(10, message.dst)
    ..setUint8(11, message.src)
    ..setUint8(12, message.status);
  frame.setRange(haoLinkHeaderSize, haoLinkHeaderSize + length, message.payload);
  view.setUint32(haoLinkHeaderSize + length, haoLinkCrc32(frame, 2, haoLinkHeaderSize + length), Endian.little);
  return frame;
}

// ---- Receive -------------------------------------------------------------

/// Finds whole frames in a byte stream (Part 1 §8): looks for A5 5A, checks
/// the header (version 1, kind ≠ 3, length ≤ [maxPayload]) and the CRC. On
/// any failed check it rescans from the byte after the failed A5, so a real
/// frame inside junk or log text is never lost.
///
/// The byte timeout (§8.2 rule 5) is the link's job: call [reset] when the
/// line has been quiet too long inside a frame.
class HaoLinkReceiver {
  HaoLinkReceiver({this.maxPayload = haoLinkMaxPayload});

  final int maxPayload;
  final _pending = <int>[];

  /// Frames dropped for a wrong CRC (GetStats `rx_crc_errors`).
  int crcErrors = 0;

  /// A5 5A whose header failed the checks (counted in `rx_bad_frames`).
  int badHeaders = 0;

  /// Drops a started frame.
  void reset() => _pending.clear();

  /// Adds received bytes; returns the whole frames they complete.
  List<Uint8List> feed(List<int> bytes) {
    _pending.addAll(bytes);
    final frames = <Uint8List>[];
    var start = 0;
    while (true) {
      final magic = _findMagic(start);
      if (magic < 0) {
        // Keep a last A5: its 5A may come in the next read.
        start = _pending.isNotEmpty && _pending.last == 0xa5 ? _pending.length - 1 : _pending.length;
        break;
      }
      start = magic;
      if (_pending.length - start < haoLinkHeaderSize) break;
      final kind = _pending[start + 3] & 0x03;
      final length = _pending[start + 4] | (_pending[start + 5] << 8);
      if (_pending[start + 2] != haoLinkVersion || kind == 3 || length > maxPayload) {
        badHeaders++;
        start++;
        continue;
      }
      final total = haoLinkOverhead + length;
      if (_pending.length - start < total) break;
      final crcAt = start + haoLinkHeaderSize + length;
      final got = _pending[crcAt] | (_pending[crcAt + 1] << 8) | (_pending[crcAt + 2] << 16) | (_pending[crcAt + 3] << 24);
      if (got != haoLinkCrc32(_pending, start + 2, crcAt)) {
        crcErrors++;
        start++;
        continue;
      }
      frames.add(Uint8List.fromList(_pending.sublist(start, start + total)));
      start += total;
    }
    _pending.removeRange(0, start);
    return frames;
  }

  int _findMagic(int from) {
    for (var index = from; index + 1 < _pending.length; index++) {
      if (_pending[index] == 0xa5 && _pending[index + 1] == 0x5a) return index;
    }
    return -1;
  }
}

// ---- Decode --------------------------------------------------------------

class HaoLinkDecoded {
  const HaoLinkDecoded(this.frame, {this.message});
  final Frame frame;

  /// Null when the bytes are not a whole, correct frame.
  final HaoLinkMessage? message;
}

const _kindNames = ['request', 'response', 'event', 'not used'];

/// Explains one frame field by field for the Inside view. Never throws: bad
/// bytes give a frame with an `error` and the fields read so far.
HaoLinkDecoded decodeHaoLink(Uint8List bytes) {
  final reader = FieldReader(bytes, endian: Endian.little);
  final problems = <String>[];
  try {
    final magic = reader.take(2, 'magic', describe: (value) => value[0] == 0xa5 && value[1] == 0x5a ? 'A5 5A' : '${toHex(value)} (not A5 5A)', note: 'start of a frame');
    if (magic[0] != 0xa5 || magic[1] != 0x5a) problems.add('magic is not A5 5A');
    final version = reader.uint8('version', note: 'must be 1');
    if (version != haoLinkVersion) problems.add('version $version (only 1 exists)');
    final flags = reader.flags('flags', [
      BitField('kind', 0, width: 2, describe: (value) => _kindNames[value]),
      const BitField('no_reply', 2, note: 'requests only: run it, send no response'),
      const BitField('signed', 3, note: 'kept for signing in spec 1.1; must be 0'),
      const BitField('reserved', 4, width: 4, note: 'must be 0'),
    ]);
    final kind = HaoLinkKind.values[flags & 0x03];
    if (kind == HaoLinkKind.notUsed) problems.add('kind 3 is never sent');
    if (flags & 0xf8 != 0) problems.add('reserved flag bits set (Part 1 §8.3)');
    final length = reader.uint16('length', describe: (value) => '$value bytes', note: 'payload only');
    final msgId = reader.uint16('msg_id', describe: (value) => '${hex16(value)} ${haoLinkMessageName(value)}');
    final txn = reader.uint16('txn', note: kind == HaoLinkKind.event ? 'event counter' : 'pairs a request with its response');
    final dst = reader.uint8('dst', describe: (value) => '${hex8(value)} ${haoLinkAddressName(value)}');
    final src = reader.uint8('src', describe: (value) => '${hex8(value)} ${haoLinkAddressName(value)}');
    final status = reader.uint8('status', describe: (value) => '$value ${haoLinkStatusNames[value] ?? (value >= 64 ? 'project' : 'reserved')}');
    final reserved = reader.take(3, 'reserved', note: 'must be 00 00 00');
    if (reserved.any((byte) => byte != 0)) problems.add('reserved header bytes set (Part 1 §8.3)');
    final payload = reader.take(length, 'payload', describe: (value) => value.isEmpty ? '(empty)' : '${value.length} bytes: ${textOrHex(value)}');
    final crcEnd = haoLinkHeaderSize + length;
    final expected = haoLinkCrc32(bytes, 2, crcEnd);
    final got = reader.uint32('CRC-32', describe: (value) => value == expected ? '${_hex32(value)} ok' : '${_hex32(value)} wrong, expected ${_hex32(expected)}', note: 'zlib CRC-32 over bytes 2..${crcEnd - 1}');
    if (got != expected) problems.add('CRC wrong');
    if (!reader.isDone) problems.add('${reader.remaining} bytes after the CRC');

    final message = HaoLinkMessage(kind: kind, msgId: msgId, txn: txn, dst: dst, src: src, status: status, noReply: flags & 0x04 != 0, payload: payload);
    final host = kind == HaoLinkKind.response ? dst : src;
    final isOneWay = message.noReply || dst == haoLinkBroadcastAddress;
    return HaoLinkDecoded(
      Frame(
        protocol: 'HaoLink',
        summary: problems.isEmpty ? _summary(message) : 'bad frame: ${problems.first}',
        bytes: bytes,
        fields: reader.fields,
        error: problems.isEmpty ? null : problems.join('; '),
        exchange: kind == HaoLinkKind.event ? null : 'host ${hex8(host)} txn $txn',
        endsExchange: kind == HaoLinkKind.response || (kind == HaoLinkKind.request && isOneWay),
        redecode: (changed) => decodeHaoLink(changed).frame,
      ),
      message: problems.isEmpty ? message : null,
    );
  } on FormatException catch (error) {
    return HaoLinkDecoded(Frame(
      protocol: 'HaoLink',
      summary: 'bad frame: too short',
      bytes: bytes,
      fields: reader.fields,
      error: [...problems, error.message].join('; '),
      redecode: (changed) => decodeHaoLink(changed).frame,
    ));
  }
}

String _summary(HaoLinkMessage message) {
  final name = haoLinkMessageName(message.msgId);
  return switch (message.kind) {
    HaoLinkKind.request => '$name request${message.noReply ? ' (no reply)' : ''} → ${haoLinkAddressName(message.dst)}, txn ${message.txn}',
    HaoLinkKind.response => '$name response ${haoLinkStatusNames[message.status] ?? 'status ${message.status}'}, txn ${message.txn}',
    HaoLinkKind.event => '$name event #${message.txn}',
    HaoLinkKind.notUsed => '$name (kind 3)',
  };
}

String _hex32(int value) => '0x${value.toRadixString(16).padLeft(8, '0')}';
