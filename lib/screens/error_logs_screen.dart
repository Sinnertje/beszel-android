import 'package:beszel_pro/models/records.dart';
import 'package:beszel_pro/models/system.dart';
import 'package:beszel_pro/screens/container_detail_screen.dart';
import 'package:beszel_pro/services/beszel_api.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The error lines of the logs of all containers of one server, in one place.
class ErrorLogsScreen extends StatefulWidget {
  final System system;

  const ErrorLogsScreen({super.key, required this.system});

  @override
  State<ErrorLogsScreen> createState() => _ErrorLogsScreenState();
}

class _Result {
  final ContainerInfo container;
  final List<String> lines;
  final bool failed;
  const _Result(this.container, this.lines, this.failed);
}

class _ErrorLogsScreenState extends State<ErrorLogsScreen> {
  static final _errorRe = RegExp(
    r'error|fail|fatal|exception|panic|critical',
    caseSensitive: false,
  );
  static final _warnRe = RegExp(r'warn', caseSensitive: false);
  static const _keepLines = 40;
  static const _parallel = 4;

  final _api = BeszelApi();
  List<_Result> _results = [];
  int _done = 0;
  int _total = 0;
  bool _loading = true;
  bool _withWarnings = false;
  bool _showClean = false;
  String? _error;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final run = ++_run;
    setState(() {
      _loading = true;
      _error = null;
      _results = [];
      _done = 0;
      _total = 0;
    });
    try {
      final containers = await _api.fetchContainers(widget.system.id);
      if (!mounted || run != _run) return;
      setState(() => _total = containers.length);
      var next = 0;
      Future<void> worker() async {
        while (true) {
          if (!mounted || run != _run) return;
          final i = next++;
          if (i >= containers.length) return;
          final c = containers[i];
          List<String> lines;
          var failed = false;
          try {
            final text = await _api.containerLogs(widget.system.id, c.id);
            lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
          } catch (_) {
            lines = const [];
            failed = true;
          }
          if (!mounted || run != _run) return;
          setState(() {
            _results.add(_Result(c, lines, failed));
            _done++;
          });
        }
      }

      await Future.wait([for (var i = 0; i < _parallel; i++) worker()]);
    } catch (e) {
      if (mounted && run == _run) setState(() => _error = '$e');
    } finally {
      if (mounted && run == _run) setState(() => _loading = false);
    }
  }

  List<String> _matching(_Result r) => r.lines
      .where((l) => _errorRe.hasMatch(l) || (_withWarnings && _warnRe.hasMatch(l)))
      .toList();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rows = _results.map((r) => (r, _matching(r))).toList()
      ..sort((a, b) {
        final c = b.$2.length.compareTo(a.$2.length);
        return c != 0
            ? c
            : a.$1.container.name.toLowerCase().compareTo(
                b.$1.container.name.toLowerCase(),
              );
      });
    final withHits = rows.where((e) => e.$2.isNotEmpty).toList();
    final clean = rows.where((e) => e.$2.isEmpty).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('errlogs_title')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
        ],
        bottom: _loading
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _total == 0 ? null : _done / _total,
                  minHeight: 3,
                ),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.system.name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            _loading
                ? tr('errlogs_loading', args: ['$_done', '$_total'])
                : tr('errlogs_summary', args: ['${withHits.length}', '${rows.length}']),
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: Text(tr('errlogs_warnings')),
                selected: _withWarnings,
                showCheckmark: false,
                onSelected: (v) => setState(() => _withWarnings = v),
              ),
              FilterChip(
                label: Text(tr('errlogs_show_clean')),
                selected: _showClean,
                showCheckmark: false,
                onSelected: (v) => setState(() => _showClean = v),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
          for (final e in withHits) _card(e.$1, e.$2, scheme),
          if (!_loading && withHits.isEmpty && _error == null)
            Padding(
              padding: const EdgeInsets.only(top: 32),
              child: Center(
                child: Text(
                  tr('errlogs_none'),
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          if (_showClean)
            for (final e in clean) _card(e.$1, e.$2, scheme),
        ],
      ),
    );
  }

  Widget _card(_Result r, List<String> hits, ColorScheme scheme) {
    final shown = hits.length > _keepLines
        ? hits.sublist(hits.length - _keepLines)
        : hits;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(
          hits.isNotEmpty ? Icons.error_outline : Icons.check_circle_outline,
          color: hits.isNotEmpty ? Colors.redAccent : Colors.greenAccent,
        ),
        title: Text(r.container.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          r.failed
              ? tr('errlogs_failed')
              : tr('errlogs_count', args: ['${hits.length}']),
        ),
        children: [
          if (shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: SizedBox(
                width: double.infinity,
                child: SelectableText(
                  shown.join('\n'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ContainerDetailScreen(
                    system: widget.system,
                    container: r.container,
                  ),
                ),
              ),
              child: Text(tr('errlogs_open_container')),
            ),
          ),
        ],
      ),
    );
  }
}
