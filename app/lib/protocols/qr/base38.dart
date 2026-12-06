import 'dart:typed_data';

/// Matter's Base38 (connectedhomeip `src/setup_payload/Base38.h`): the QR
/// alphanumeric mode has 45 characters, Matter uses 38 of them
/// (`0-9 A-Z - .`) so a code never holds a space, `$`, `%`, `*`, `+`, `/`
/// or `:` after its `MT:` prefix.
///
/// 3 bytes → 5 characters, 2 bytes → 4, 1 byte → 2; inside a chunk the
/// first character is the lowest digit (little-endian), as are the bytes.
const base38Alphabet = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-.';

/// Characters per chunk → bytes per chunk.
const _bytesForCharacters = {5: 3, 4: 2, 2: 1};

/// Decodes [text]; throws [FormatException] on a character outside the
/// alphabet, a chunk too large for its bytes, or a leftover of 1 or 3
/// characters.
Uint8List base38Decode(String text) {
  final bytes = <int>[];
  for (var start = 0; start < text.length; start += 5) {
    final chunk = text.substring(start, start + 5 > text.length ? text.length : start + 5);
    final byteCount = _bytesForCharacters[chunk.length];
    if (byteCount == null) throw FormatException('base38: a last chunk of ${chunk.length} characters is not allowed (5, 4 or 2)');
    var value = 0;
    var weight = 1;
    for (final character in chunk.split('')) {
      final digit = base38Alphabet.indexOf(character);
      if (digit < 0) throw FormatException('base38: "$character" is not in the alphabet');
      value += digit * weight;
      weight *= 38;
    }
    if (value >> (8 * byteCount) != 0) throw FormatException('base38: chunk "$chunk" is too big for $byteCount bytes');
    for (var index = 0; index < byteCount; index++) {
      bytes.add((value >> (8 * index)) & 0xff);
    }
  }
  return Uint8List.fromList(bytes);
}

/// Encodes [bytes]; the inverse of [base38Decode].
String base38Encode(List<int> bytes) {
  final text = StringBuffer();
  for (var start = 0; start < bytes.length; start += 3) {
    final end = start + 3 > bytes.length ? bytes.length : start + 3;
    var value = 0;
    for (var index = end - 1; index >= start; index--) {
      value = (value << 8) | bytes[index];
    }
    final characterCount = {3: 5, 2: 4, 1: 2}[end - start]!;
    for (var index = 0; index < characterCount; index++) {
      text.write(base38Alphabet[value % 38]);
      value ~/= 38;
    }
  }
  return text.toString();
}
