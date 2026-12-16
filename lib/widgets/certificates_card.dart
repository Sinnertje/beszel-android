import 'package:beszel_pro/services/cert_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// HTTPS certificates of the links, soonest to expire first.
class CertificatesCard extends StatefulWidget {
  const CertificatesCard({super.key});

  @override
  State<CertificatesCard> createState() => _CertificatesCardState();
}

class _CertificatesCardState extends State<CertificatesCard> {
  List<CertInfo>? _results;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await CertService.checkAll();
    if (mounted) setState(() => _results = r);
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: results == null
            ? const LinearProgressIndicator()
            : results.isEmpty
            ? Text(tr('cert_none'))
            : Column(
                children: [
                  for (final r in results)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${r.name}  ·  ${r.host}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _days(r),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _days(CertInfo r) {
    final d = r.daysLeft;
    if (d == null) {
      return Text(tr('cert_unknown'), style: const TextStyle(color: Colors.grey));
    }
    final color = d < 0 || d <= 7
        ? Colors.red
        : (d <= CertService.warnDays ? Colors.orange : Colors.green);
    return Text(
      d < 0 ? tr('cert_expired') : tr('cert_days', args: ['$d']),
      style: TextStyle(color: color, fontWeight: FontWeight.w600),
    );
  }
}
