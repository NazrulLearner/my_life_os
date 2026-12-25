import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'backup_file.dart';

/// Thrown when a backup is password-protected and no password was
/// given yet, so the screen knows to ask for one (instead of showing
/// an error). A wrong password is a plain [BackupException].
class BackupPasswordRequiredException extends BackupException {
  const BackupPasswordRequiredException()
    : super('This backup is locked with a password.');
}

/// Optional password protection for backup files.
///
/// With a password, the normal backup JSON is encrypted with
/// AES-256-GCM. The key is derived from the password with
/// PBKDF2-HMAC-SHA256 (200,000 rounds, random 16-byte salt, random
/// 12-byte nonce), so guessing the password from the file alone is
/// deliberately slow. The file on disk is a small JSON envelope:
///
/// ```json
/// {
///   "format": "my_life_os_backup_encrypted",
///   "version": 1,
///   "kdf": {"name": "PBKDF2-HMAC-SHA256", "iterations": 200000,
///           "salt": "<base64>"},
///   "cipher": {"name": "AES-256-GCM", "nonce": "<base64>"},
///   "ciphertext": "<base64, cipher text + GCM tag>"
/// }
/// ```
///
/// Without a password nothing changes: the plain backup JSON is
/// written exactly as before, and plain backups restore as before.
///
/// The password is never stored or logged anywhere. If it is
/// forgotten, the backup cannot be opened — there is no reset.
class BackupEncryption {
  BackupEncryption._();

  static const String envelopeFormat = 'my_life_os_backup_encrypted';
  static const int envelopeVersion = 1;
  static const int iterations = 200000;

  /// Bounds accepted when reading a file, so a hostile file cannot
  /// make the phone grind for minutes (or weaken the KDF).
  static const int _minIterations = 10000;
  static const int _maxIterations = 2000000;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _macLength = 16;

  static final _algorithm = AesGcm.with256bits();

  /// True when [text] looks like an encrypted backup envelope.
  /// Display/detection only; [decrypt] does the real checking.
  static bool isEncrypted(String text) {
    if (text.length > BackupFile.maxBackupTextLength) return false;
    try {
      final root = jsonDecode(text);
      return root is Map && root['format'] == envelopeFormat;
    } on FormatException {
      return false;
    }
  }

  /// Encrypts plain backup JSON [plainText] under [password] and
  /// returns the envelope JSON text to write to the file.
  static Future<String> encrypt(String plainText, String password) async {
    final random = Random.secure();
    final salt = _randomBytes(random, _saltLength);
    final nonce = _randomBytes(random, _nonceLength);
    final key = await _deriveKey(password, salt, iterations);
    final box = await _algorithm.encrypt(
      utf8.encode(plainText),
      secretKey: key,
      nonce: nonce,
      aad: _aad(envelopeVersion),
    );
    return const JsonEncoder.withIndent('  ').convert({
      'format': envelopeFormat,
      'version': envelopeVersion,
      'kdf': {
        'name': 'PBKDF2-HMAC-SHA256',
        'iterations': iterations,
        'salt': base64Encode(salt),
      },
      'cipher': {'name': 'AES-256-GCM', 'nonce': base64Encode(nonce)},
      // Cipher text with the GCM authentication tag appended; the
      // tag is what makes a wrong password or any tampering fail.
      'ciphertext': base64Encode([...box.cipherText, ...box.mac.bytes]),
    });
  }

  /// Decrypts an envelope back to the plain backup JSON text.
  ///
  /// Throws [BackupException] with a plain-words message for a
  /// damaged/foreign envelope, and for a wrong password or tampered
  /// file (the two cannot be told apart, and the message says so).
  static Future<String> decrypt(String text, String password) async {
    final envelope = _parseEnvelope(text);
    final key = await _deriveKey(password, envelope.salt, envelope.iterations);
    final List<int> plainBytes;
    try {
      plainBytes = await _algorithm.decrypt(
        SecretBox(
          envelope.cipherText,
          nonce: envelope.nonce,
          mac: Mac(envelope.mac),
        ),
        secretKey: key,
        aad: _aad(envelope.version),
      );
    } on SecretBoxAuthenticationError {
      throw const BackupException(
        'Wrong password, or this backup file is damaged. '
        'Nothing was restored.',
      );
    }
    try {
      return utf8.decode(plainBytes);
    } on FormatException {
      throw const BackupException(
        'This backup file is damaged. Nothing was restored.',
      );
    }
  }

  static List<int> _aad(int version) => utf8.encode('$envelopeFormat:$version');

  static List<int> _randomBytes(Random random, int length) =>
      List.generate(length, (_) => random.nextInt(256));

  static Future<SecretKey> _deriveKey(
    String password,
    List<int> salt,
    int rounds,
  ) {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: rounds,
      bits: 256,
    );
    return pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
  }

  static _Envelope _parseEnvelope(String text) {
    const damaged = BackupException(
      'This backup file is damaged (its password protection cannot '
      'be read). Nothing was restored.',
    );
    if (text.length > BackupFile.maxBackupTextLength) {
      throw const BackupException(
        'This backup file is too large to be a My Life OS backup. '
        'Nothing was restored.',
      );
    }
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw damaged;
    }
    if (root is! Map || root['format'] != envelopeFormat) throw damaged;
    final version = root['version'];
    if (version is! int || version < 1) throw damaged;
    if (version > envelopeVersion) {
      throw const BackupException(
        'This backup was made by a newer version of the app. '
        'Update the app first, then restore. Nothing was restored.',
      );
    }
    final kdf = root['kdf'];
    final cipher = root['cipher'];
    if (kdf is! Map || cipher is! Map) throw damaged;
    if (kdf['name'] != 'PBKDF2-HMAC-SHA256' ||
        cipher['name'] != 'AES-256-GCM') {
      throw damaged;
    }
    final rounds = kdf['iterations'];
    if (rounds is! int || rounds < _minIterations || rounds > _maxIterations) {
      throw damaged;
    }
    final salt = _decodeBase64(kdf['salt'], damaged);
    final nonce = _decodeBase64(cipher['nonce'], damaged);
    final sealed = _decodeBase64(root['ciphertext'], damaged);
    if (salt.length != _saltLength ||
        nonce.length != _nonceLength ||
        sealed.length <= _macLength) {
      throw damaged;
    }
    return _Envelope(
      version: version,
      iterations: rounds,
      salt: salt,
      nonce: nonce,
      cipherText: sealed.sublist(0, sealed.length - _macLength),
      mac: sealed.sublist(sealed.length - _macLength),
    );
  }

  static Uint8List _decodeBase64(Object? value, BackupException damaged) {
    if (value is! String || value.isEmpty) throw damaged;
    try {
      return base64Decode(value);
    } on FormatException {
      throw damaged;
    }
  }
}

class _Envelope {
  const _Envelope({
    required this.version,
    required this.iterations,
    required this.salt,
    required this.nonce,
    required this.cipherText,
    required this.mac,
  });

  final int version;
  final int iterations;
  final List<int> salt;
  final List<int> nonce;
  final List<int> cipherText;
  final List<int> mac;
}
