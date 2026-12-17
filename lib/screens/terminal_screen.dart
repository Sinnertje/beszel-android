import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beszel_pro/services/ssh_service.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

/// A terminal (SSH) on one server.
class TerminalScreen extends StatefulWidget {
  final String title;
  final String host;
  final int port;
  final String user;

  const TerminalScreen({
    super.key,
    required this.title,
    required this.host,
    required this.port,
    required this.user,
  });

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final Terminal _terminal = Terminal(maxLines: 5000);
  SSHClient? _client;
  SSHSession? _session;
  StreamSubscription<String>? _outSub;
  StreamSubscription<String>? _errSub;
  String? _error;
  bool _hostKeyChanged = false;
  bool _ctrl = false;
  List<QuickCommand> _quick = [];

  @override
  void initState() {
    super.initState();
    _terminal.onOutput = _send;
    _terminal.onResize = (w, h, pw, ph) => _session?.resizeTerminal(w, h, pw, ph);
    _loadQuick();
    _connect();
  }

  @override
  void dispose() {
    _outSub?.cancel();
    _errSub?.cancel();
    _client?.close();
    _selScroll.dispose();
    _sel.dispose();
    super.dispose();
  }

  Future<void> _loadQuick() async {
    final q = await SshPrefs.quick();
    if (mounted) setState(() => _quick = q);
  }

  Future<bool> _verifyHostKey(String type, Uint8List fingerprint) async {
    final fp = fingerprint
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(':');
    final saved = await SshPrefs.hostKey(widget.host, widget.port);
    if (saved == null) {
      await SshPrefs.saveHostKey(widget.host, widget.port, fp);
      return true;
    }
    if (saved == fp) return true;
    _hostKeyChanged = true;
    return false;
  }

  Future<void> _connect() async {
    setState(() {
      _error = null;
      _hostKeyChanged = false;
    });
    _terminal.write('${widget.user}@${widget.host}:${widget.port}\r\n');
    try {
      final pairs = await SshKeys.loadPairs();
      if (pairs == null) throw Exception(tr('term_need_key'));
      final socket = await SSHSocket.connect(
        widget.host,
        widget.port,
        timeout: const Duration(seconds: 10),
      );
      final client = SSHClient(
        socket,
        username: widget.user,
        identities: pairs,
        onVerifyHostKey: _verifyHostKey,
      );
      _client = client;
      await client.authenticated;
      final session = await client.shell(
        pty: SSHPtyConfig(
          width: _terminal.viewWidth,
          height: _terminal.viewHeight,
        ),
      );
      _session = session;
      _outSub = session.stdout
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(_terminal.write);
      _errSub = session.stderr
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(_terminal.write);
      session.done.then((_) {
        if (!mounted) return;
        _terminal.write('\r\n[${tr('term_disconnected')}]\r\n');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _hostKeyChanged ? tr('term_hostkey_changed') : '$e';
      });
    }
  }

  Future<void> _retry() async {
    _outSub?.cancel();
    _errSub?.cancel();
    _client?.close();
    _session = null;
    _client = null;
    await _connect();
  }

  Future<void> _forgetAndRetry() async {
    await SshPrefs.forgetHostKey(widget.host, widget.port);
    await _retry();
  }

  /// Text typed on the keyboard; the Ctrl button turns the next letter
  /// into a control character (Ctrl+C and so on).
  void _send(String data) {
    var out = data;
    if (_ctrl && data.length == 1) {
      final code = data.toUpperCase().codeUnitAt(0);
      if (code >= 64 && code <= 95) {
        out = String.fromCharCode(code - 64);
      }
      setState(() => _ctrl = false);
    }
    _raw(out);
  }

  void _raw(String data) {
    final s = _session;
    if (s == null) return;
    s.write(Uint8List.fromList(utf8.encode(data)));
  }

  /// Types a command without pressing Enter, so it can be checked first.
  void _prepare(String command) {
    _raw(command);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('term_prepared'))),
    );
  }

  /// Plain text of the terminal (with the scrollback), without trailing blanks.
  List<String> _textLines() {
    final lines = _terminal.buffer
        .getText()
        .split('\n')
        .map((l) => l.trimRight())
        .toList();
    while (lines.isNotEmpty && lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines;
  }

  Future<void> _copyText(String text) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(tr('term_copied'))),
    );
  }

  /// Copies everything, or only the last [last] lines.
  Future<void> _copy({int? last}) async {
    var lines = _textLines();
    if (last != null && lines.length > last) {
      lines = lines.sublist(lines.length - last);
    }
    await _copyText(lines.join('\n'));
  }

  bool _selecting = false;
  String _snapshot = '';
  final _selScroll = ScrollController();
  final _sel = ValueNotifier<TextSelection>(const TextSelection.collapsed(offset: 0));

  /// Freezes the screen as normal text, so a piece of it can be selected.
  void _startSelect() {
    setState(() {
      _snapshot = _textLines().join('\n');
      _selecting = true;
      _sel.value = const TextSelection.collapsed(offset: 0);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_selScroll.hasClients) {
        _selScroll.jumpTo(_selScroll.position.maxScrollExtent);
      }
    });
  }

  /// Copies the part that is selected (our own button, because the Android
  /// menu can end up below the screen when the selection is at the bottom).
  Future<void> _copySelection() async {
    final sel = _sel.value;
    if (!sel.isValid || sel.isCollapsed || sel.end > _snapshot.length) return;
    await _copyText(_snapshot.substring(sel.start, sel.end));
  }

  Widget _selectScaffold() {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => setState(() => _selecting = false),
        ),
        actions: [
          ValueListenableBuilder<TextSelection>(
            valueListenable: _sel,
            builder: (_, sel, __) => FilledButton.icon(
              onPressed: (sel.isValid && !sel.isCollapsed) ? _copySelection : null,
              icon: const Icon(Icons.copy, size: 18),
              label: Text(tr('term_copy_selection')),
            ),
          ),
          TextButton(
            onPressed: () => _copyText(_snapshot),
            child: Text(tr('term_copy_all')),
          ),
          TextButton(
            onPressed: () => setState(() => _selecting = false),
            child: Text(tr('term_done')),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                tr('term_select_hint'),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: _selScroll,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 200),
                child: SelectableText(
                  _snapshot,
                  onSelectionChanged: (sel, _) => _sel.value = sel,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) _terminal.paste(text);
  }

  Widget _key(String label, String seq) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 36),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: () => _raw(seq),
        child: Text(label),
      ),
    );
  }

  Widget _ctrlKey() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: _ctrl
          ? FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => setState(() => _ctrl = false),
              child: const Text('Ctrl'),
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () => setState(() => _ctrl = true),
              child: const Text('Ctrl'),
            ),
    );
  }

  Future<void> _editQuick({int? index}) async {
    final existing = index == null ? null : _quick[index];
    final label = TextEditingController(text: existing?.label ?? '');
    final cmd = TextEditingController(text: existing?.command ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('term_add_cmd')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: label,
              decoration: InputDecoration(labelText: tr('term_label')),
            ),
            TextField(
              controller: cmd,
              autocorrect: false,
              decoration: InputDecoration(labelText: tr('term_command')),
            ),
          ],
        ),
        actions: [
          if (index != null)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'delete'),
              child: Text(tr('term_delete')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('term_cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: Text(tr('term_save')),
          ),
        ],
      ),
    );
    final list = List<QuickCommand>.of(_quick);
    if (result == 'delete' && index != null) {
      list.removeAt(index);
    } else if (result == 'save' && cmd.text.trim().isNotEmpty) {
      final item = QuickCommand(
        label.text.trim().isEmpty ? cmd.text.trim() : label.text.trim(),
        cmd.text.trim(),
      );
      if (index == null) {
        list.add(item);
      } else {
        list[index] = item;
      }
    } else {
      return;
    }
    await SshPrefs.saveQuick(list);
    if (mounted) setState(() => _quick = list);
  }

  @override
  Widget build(BuildContext context) {
    if (_selecting) return _selectScaffold();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.text_fields),
            tooltip: tr('term_select'),
            onPressed: _startSelect,
          ),
          PopupMenuButton<int>(
            icon: const Icon(Icons.copy),
            tooltip: tr('term_copy_menu'),
            onSelected: (v) => _copy(last: v == 0 ? null : v),
            itemBuilder: (_) => [
              PopupMenuItem(value: 0, child: Text(tr('term_copy_all'))),
              PopupMenuItem(value: 50, child: Text(tr('term_copy_last', args: ['50']))),
              PopupMenuItem(value: 200, child: Text(tr('term_copy_last', args: ['200']))),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.content_paste),
            tooltip: tr('term_paste'),
            onPressed: _paste,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _error != null ? _errorView() : TerminalView(_terminal, autofocus: true),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  _key('Esc', '\x1b'),
                  _key('Tab', '\t'),
                  _ctrlKey(),
                  _key('↑', '\x1b[A'),
                  _key('↓', '\x1b[B'),
                  _key('←', '\x1b[D'),
                  _key('→', '\x1b[C'),
                  _key('|', '|'),
                  _key('/', '/'),
                  _key('-', '-'),
                  _key('~', '~'),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Row(
                children: [
                  for (var i = 0; i < _quick.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: GestureDetector(
                        onLongPress: () => _editQuick(index: i),
                        child: ActionChip(
                          label: Text(_quick[i].label),
                          onPressed: () => _raw('${_quick[i].command}\r'),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ActionChip(
                      avatar: const Icon(Icons.system_update_alt, size: 18),
                      label: Text(tr('term_updates')),
                      onPressed: () => _prepare(widget.user == 'root' ? 'apt update && apt upgrade' : 'sudo apt update && sudo apt upgrade'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ActionChip(
                      avatar: const Icon(Icons.restart_alt, size: 18),
                      label: Text(tr('term_reboot')),
                      onPressed: () => _prepare(widget.user == 'root' ? 'reboot' : 'sudo reboot'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ActionChip(
                      avatar: const Icon(Icons.add, size: 18),
                      label: Text(tr('term_add_cmd')),
                      onPressed: () => _editQuick(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 40, color: Colors.orangeAccent),
            const SizedBox(height: 12),
            Text(_error ?? '', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (_hostKeyChanged)
              FilledButton(
                onPressed: _forgetAndRetry,
                child: Text(tr('term_forget')),
              )
            else
              FilledButton(onPressed: _retry, child: Text(tr('term_retry'))),
          ],
        ),
      ),
    );
  }
}
