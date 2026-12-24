import 'dart:typed_data';

import 'package:abvp_connect/util/mp4_faststart.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _box(String type, List<int> body) {
  final b = BytesBuilder();
  final size = ByteData(4)..setUint32(0, 8 + body.length);
  b.add(size.buffer.asUint8List());
  b.add(type.codeUnits);
  b.add(body);
  return b.toBytes();
}

Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();

void main() {
  test('moves moov before mdat and fixes chunk offsets', () {
    final ftyp = _box('ftyp', 'isom0000'.codeUnits);
    final payload = List<int>.generate(100, (i) => i);
    final mdat = _box('mdat', payload);
    // The chunk starts right after mdat's 8-byte header.
    final chunk = ftyp.length + 8 + 10;
    final stco = _box('stco', [0, 0, 0, 0, ..._u32(1), ..._u32(chunk)]);
    final moov = _box(
      'moov',
      _box('trak', _box('mdia', _box('minf', _box('stbl', stco)))),
    );
    final file = Uint8List.fromList([...ftyp, ...mdat, ...moov]);

    final out = Mp4FastStart.rearrange(file)!;
    expect(out.length, file.length);
    expect(
      String.fromCharCodes(out.sublist(ftyp.length + 4, ftyp.length + 8)),
      'moov',
    );
    // The offset now points at the same byte of the payload.
    final view = ByteData.sublistView(out);
    final stcoAt = _find(out, 'stco');
    final newOffset = view.getUint32(stcoAt + 16);
    expect(newOffset, chunk + moov.length);
    expect(out[newOffset], 10);
    // Already fast-start: nothing to do.
    expect(Mp4FastStart.rearrange(out), isNull);
  });

  test('leaves odd files alone', () {
    expect(Mp4FastStart.rearrange(Uint8List.fromList([1, 2, 3])), isNull);
  });
}

int _find(Uint8List d, String type) {
  for (var i = 0; i + 4 <= d.length; i++) {
    if (String.fromCharCodes(d.sublist(i, i + 4)) == type) return i - 4;
  }
  return -1;
}
