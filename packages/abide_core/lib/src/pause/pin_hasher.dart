import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Stores the partner PIN as an iterated, salted SHA-256 hash.
///
/// A short PIN is friction, not security: anyone with the device and enough
/// time could brute-force it. The point is that the person doesn't *know* it.
class PinHasher {
  const PinHasher({this.iterations = 20000});
  final int iterations;

  static String newSalt([Random? random]) {
    final r = random ?? Random.secure();
    return base64Url.encode(List<int>.generate(16, (_) => r.nextInt(256)));
  }

  String hash(String pin, String salt) {
    var digest = sha256.convert(utf8.encode('$salt:$pin')).bytes;
    for (var i = 1; i < iterations; i++) {
      digest = sha256.convert([...digest, ...utf8.encode(salt)]).bytes;
    }
    return base64Url.encode(digest);
  }

  bool verify(String pin, {required String hash, required String salt}) {
    final candidate = this.hash(pin, salt);
    // Constant-time compare.
    if (candidate.length != hash.length) return false;
    var diff = 0;
    for (var i = 0; i < hash.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ hash.codeUnitAt(i);
    }
    return diff == 0;
  }

  static bool isValidPin(String pin) => RegExp(r'^\d{4,8}$').hasMatch(pin);
}
