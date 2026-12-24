import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

/// Moves an MP4's index (the `moov` box) in front of the video data (`mdat`), like
/// `ffmpeg -movflags +faststart`. Android's encoder writes the index at the end, so a phone or
/// browser has to download the whole file before it can start playing; with the index first it
/// plays after the first few hundred KB.
class Mp4FastStart {
  /// Rewrites [path] in place when needed. Returns true when the file was changed.
  /// Never throws: on anything unexpected the file is left as it is.
  static Future<bool> apply(String path) async {
    try {
      final file = File(path);
      final bytes = await file.readAsBytes();
      final out = await Isolate.run(() => rearrange(bytes));
      if (out == null) return false;
      final tmp = File('$path.faststart');
      await tmp.writeAsBytes(out, flush: true);
      await tmp.rename(path);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The file with `moov` moved before `mdat`, or null when it is already so (or not an MP4 this
  /// can handle safely).
  static Uint8List? rearrange(Uint8List data) {
    final boxes = _topLevel(data);
    if (boxes == null) return null;
    final moovAt = boxes.indexWhere((b) => b.type == 'moov');
    final mdatAt = boxes.indexWhere((b) => b.type == 'mdat');
    if (moovAt < 0 || mdatAt < 0 || moovAt < mdatAt) return null;

    final moov = boxes[moovAt];
    final moovBytes = Uint8List.fromList(
      data.sublist(moov.start, moov.start + moov.size),
    );
    // Everything from the first mdat on moves forward by the size of moov.
    if (!_shiftOffsets(moovBytes, 0, moovBytes.length, moov.size)) return null;

    final out = BytesBuilder(copy: false);
    for (var i = 0; i < boxes.length; i++) {
      if (i == mdatAt) out.add(moovBytes);
      if (i == moovAt) continue;
      final b = boxes[i];
      out.add(Uint8List.sublistView(data, b.start, b.start + b.size));
    }
    return out.takeBytes();
  }

  static List<_Box>? _topLevel(Uint8List d) {
    final view = ByteData.sublistView(d);
    final boxes = <_Box>[];
    var pos = 0;
    while (pos + 8 <= d.length) {
      var size = view.getUint32(pos);
      final type = String.fromCharCodes(d.sublist(pos + 4, pos + 8));
      if (size == 1) {
        if (pos + 16 > d.length) return null;
        size = view.getUint64(pos + 8);
      } else if (size == 0) {
        size = d.length - pos;
      }
      if (size < 8 || pos + size > d.length) return null;
      boxes.add(_Box(type, pos, size));
      pos += size;
    }
    return pos == d.length ? boxes : null;
  }

  static const _containers = {'moov', 'trak', 'mdia', 'minf', 'stbl', 'edts'};

  /// Adds [delta] to every chunk offset (stco / co64) inside moov. False if one would overflow.
  static bool _shiftOffsets(Uint8List d, int from, int to, int delta) {
    final view = ByteData.sublistView(d);
    var pos = from;
    // Skip moov's own header the first time round.
    if (from == 0) pos = 8;
    while (pos + 8 <= to) {
      var size = view.getUint32(pos);
      var header = 8;
      final type = String.fromCharCodes(d.sublist(pos + 4, pos + 8));
      if (size == 1) {
        size = view.getUint64(pos + 8);
        header = 16;
      } else if (size == 0) {
        size = to - pos;
      }
      if (size < header || pos + size > to) return false;
      if (_containers.contains(type)) {
        if (!_shiftOffsets(d, pos + header, pos + size, delta)) return false;
      } else if (type == 'stco' || type == 'co64') {
        final body = pos + header + 4; // version + flags
        if (body + 4 > pos + size) return false;
        final count = view.getUint32(body);
        final wide = type == 'co64';
        final step = wide ? 8 : 4;
        if (body + 4 + count * step > pos + size) return false;
        for (var i = 0; i < count; i++) {
          final at = body + 4 + i * step;
          if (wide) {
            view.setUint64(at, view.getUint64(at) + delta);
          } else {
            final v = view.getUint32(at) + delta;
            if (v > 0xFFFFFFFF) return false;
            view.setUint32(at, v);
          }
        }
      }
      pos += size;
    }
    return true;
  }
}

class _Box {
  _Box(this.type, this.start, this.size);
  final String type;
  final int start;
  final int size;
}
