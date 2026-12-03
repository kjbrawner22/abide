import 'dart:convert';

import 'package:abide_core/abide_core.dart';
import 'package:cryptography/cryptography.dart';

/// Password-encrypted export of everything Abide stores, so a journal can move
/// to a new phone without any account or cloud.
///
/// Envelope (JSON): {format, v, kdf: {iterations, salt}, nonce, cipherText, mac}
/// AES-256-GCM, key from PBKDF2-HMAC-SHA256.
class Backup {
  const Backup({this.iterations = 120000});
  final int iterations;

  static const format = 'abide-backup';

  Future<List<int>> encrypt(AbideState state, String password) async {
    final algorithm = AesGcm.with256bits();
    final salt = SecretKeyData.random(length: 16).bytes;
    final key = await _deriveKey(password, salt, iterations);
    final box = await algorithm.encrypt(
      utf8.encode(jsonEncode(state.toJson())),
      secretKey: key,
    );
    return utf8.encode(jsonEncode({
      'format': format,
      'v': 1,
      'kdf': {'iterations': iterations, 'salt': base64.encode(salt)},
      'nonce': base64.encode(box.nonce),
      'cipherText': base64.encode(box.cipherText),
      'mac': base64.encode(box.mac.bytes),
    }));
  }

  /// Throws [BackupException] on a wrong password or a file that isn't ours.
  Future<AbideState> decrypt(List<int> bytes, String password) async {
    final Map<String, Object?> env;
    try {
      env = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    } catch (_) {
      throw const BackupException('This is not an Abide backup file.');
    }
    if (env['format'] != format) {
      throw const BackupException('This is not an Abide backup file.');
    }
    final kdf = (env['kdf'] as Map).cast<String, Object?>();
    final key = await _deriveKey(
        password, base64.decode(kdf['salt'] as String), kdf['iterations'] as int);
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(
          base64.decode(env['cipherText'] as String),
          nonce: base64.decode(env['nonce'] as String),
          mac: Mac(base64.decode(env['mac'] as String)),
        ),
        secretKey: key,
      );
      return AbideState.fromJson(jsonDecode(utf8.decode(clear)) as Map<String, Object?>);
    } on SecretBoxAuthenticationError {
      throw const BackupException('That password did not open this backup.');
    }
  }

  static Future<SecretKey> _deriveKey(String password, List<int> salt, int iterations) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
          .deriveKeyFromPassword(password: password, nonce: salt);
}

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}
