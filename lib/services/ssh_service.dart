import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pinenacl/ed25519.dart' as nacl;
import 'package:shared_preferences/shared_preferences.dart';

/// The SSH key of this phone. The private half lives only in the secure
/// storage of Android (never in the chat, never in a backup of the app data).
class SshKeys {
  static const _pemKey = 'ssh_private_key_pem';
  static const _comment = 'haven-monitor';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static Future<List<SSHKeyPair>?> loadPairs() async {
    final pem = await _storage.read(key: _pemKey);
    if (pem == null || pem.isEmpty) return null;
    try {
      return SSHKeyPair.fromPem(pem);
    } catch (_) {
      return null;
    }
  }

  /// The public half as one line for `authorized_keys` (safe to share).
  static Future<String?> publicLine() async {
    final pairs = await loadPairs();
    if (pairs == null || pairs.isEmpty) return null;
    final blob = pairs.first.toPublicKey().encode();
    return 'ssh-ed25519 ${base64.encode(blob)} $_comment';
  }

  static Future<void> generate() async {
    final signing = nacl.SigningKey.generate();
    final pair = OpenSSHEd25519KeyPair(
      Uint8List.fromList(signing.verifyKey.asTypedList),
      Uint8List.fromList(signing.asTypedList),
      _comment,
    );
    await _storage.write(key: _pemKey, value: pair.toPem());
  }

  static Future<void> delete() => _storage.delete(key: _pemKey);
}

class QuickCommand {
  final String label;
  final String command;

  const QuickCommand(this.label, this.command);

  Map<String, String> toJson() => {'label': label, 'cmd': command};
}

/// Per-server settings, remembered host keys and the quick commands.
class SshPrefs {
  static const _quickKey = 'ssh_quick_cmds';

  static const defaultQuick = [
    QuickCommand('docker ps', 'docker ps'),
    QuickCommand('df -h', 'df -h'),
    QuickCommand('uptime', 'uptime'),
  ];

  static Future<String> user(String systemId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('ssh_user_$systemId') ?? '';
  }

  static Future<int> port(String systemId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('ssh_port_$systemId') ?? 22;
  }

  static Future<void> saveServer(String systemId, String user, int port) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ssh_user_$systemId', user);
    await prefs.setInt('ssh_port_$systemId', port);
  }

  /// True when this server is a Proxmox host (used by the Snapshots tab).
  static Future<bool> isProxmox(String systemId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('ssh_pve_$systemId') ?? false;
  }

  static Future<void> setProxmox(String systemId, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('ssh_pve_$systemId', value);
  }

  static Future<String?> hostKey(String host, int port) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('ssh_hostkey_$host:$port');
  }

  static Future<void> saveHostKey(String host, int port, String fp) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ssh_hostkey_$host:$port', fp);
  }

  static Future<void> forgetHostKey(String host, int port) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('ssh_hostkey_$host:$port');
  }

  static Future<List<QuickCommand>> quick() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_quickKey);
    if (raw == null) return List.of(defaultQuick);
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map(
            (e) => QuickCommand(
              (e as Map)['label'] as String,
              e['cmd'] as String,
            ),
          )
          .toList();
    } catch (_) {
      return List.of(defaultQuick);
    }
  }

  static Future<void> saveQuick(List<QuickCommand> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _quickKey,
      jsonEncode(list.map((c) => c.toJson()).toList()),
    );
  }
}


/// Result of one command run over SSH.
class SshResult {
  final int? exitCode;
  final String output;

  const SshResult(this.exitCode, this.output);

  bool get ok => exitCode == 0;
}

/// Runs one command on a server (same key and remembered host keys as the terminal).
class SshExec {
  static Future<SshResult> run({
    required String host,
    required int port,
    required String user,
    required String command,
  }) async {
    final pairs = await SshKeys.loadPairs();
    if (pairs == null) throw Exception('no key');
    final socket = await SSHSocket.connect(
      host,
      port,
      timeout: const Duration(seconds: 10),
    );
    final client = SSHClient(
      socket,
      username: user,
      identities: pairs,
      onVerifyHostKey: (String type, Uint8List fingerprint) async {
        final fp = fingerprint
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join(':');
        final saved = await SshPrefs.hostKey(host, port);
        if (saved == null) {
          await SshPrefs.saveHostKey(host, port, fp);
          return true;
        }
        return saved == fp;
      },
    );
    try {
      await client.authenticated;
      final session = await client.execute(command);
      final out = StringBuffer();
      final futures = [
        session.stdout
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .forEach(out.write),
        session.stderr
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .forEach(out.write),
      ];
      await Future.wait(futures).timeout(const Duration(seconds: 90));
      await session.done;
      return SshResult(session.exitCode, out.toString().trim());
    } finally {
      client.close();
    }
  }
}
