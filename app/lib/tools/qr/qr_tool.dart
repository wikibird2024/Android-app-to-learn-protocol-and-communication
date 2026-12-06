import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/log/session_log.dart';
import '../../core/settings/tool_settings.dart';
import '../../core/ui/form_parts.dart';
import '../../core/ui/tool_scaffold.dart';
import '../../protocols/qr/qr_payload.dart';
import 'qr_target.dart';

/// Scan a QR code (Google's code scanner, through MainActivity.kt) or paste
/// its text; Inside shows what the code holds, and a link or Wi-Fi code
/// opens its tool already filled in.
///   mqtt://broker.lan:1883      → MQTT, host and port filled
///   WIFI:T:WPA;S:lab;P:secret;; → bridge Wi-Fi setup
///   MT:Y.K9042C00KA0648G00      → Matter payload, bit by bit
class QrTool extends ConsumerStatefulWidget {
  const QrTool({super.key});

  @override
  ConsumerState<QrTool> createState() => _QrToolState();
}

class _QrToolState extends ConsumerState<QrTool> {
  static const _system = MethodChannel('protocol_lab/system');

  final _log = SessionLog();
  final _pasted = TextEditingController();
  final _codes = <QrPayload>[];
  bool _isScanning = false;

  @override
  void dispose() {
    _pasted.dispose();
    _log.dispose();
    super.dispose();
  }

  Future<void> _scan(BuildContext tabContext) async {
    setState(() => _isScanning = true);
    try {
      final result = await _system.invokeMapMethod<String, Object?>('scanQr');
      if (result == null) return; // backed out
      final bytes = result['bytes'] as Uint8List? ?? Uint8List.fromList(utf8.encode(result['text'] as String? ?? ''));
      if (tabContext.mounted) _show(tabContext, bytes);
    } on Object catch (error) {
      if (mounted) showError(context, 'Scan failed (needs Google Play services; paste the text instead): ${error is PlatformException ? error.message : error}');
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  void _show(BuildContext tabContext, Uint8List bytes) {
    final payload = decodeQr(bytes);
    payload.frames.forEach(_log.received);
    setState(() => _codes.insert(0, payload));
    DefaultTabController.of(tabContext).animateTo(1);
  }

  /// Merges the code's values into the tool's saved settings, then opens
  /// it on top: Back returns here.
  Future<void> _open(QrTarget target) async {
    final settings = ref.read(toolSettingsProvider(target.toolId));
    await settings.saveLast({...settings.last, ...target.values});
    if (mounted) await context.push('/tool/${target.toolId}');
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      toolId: 'qr',
      title: 'QR codes',
      log: _log,
      status: _isScanning ? 'scanning...' : '${_codes.length} read',
      configure: Builder(
        builder: (tabContext) => FormColumn(
          children: [
            FilledButton.icon(
              key: const ValueKey('qr-scan'),
              onPressed: _isScanning ? null : () => _scan(tabContext),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan a QR code'),
            ),
            const Text('Google\'s scanner opens; the app needs no camera permission.'),
            const Divider(height: 32),
            LabeledField(controller: _pasted, label: 'Or paste the text', hint: 'mqtt://broker:1883, WIFI:..., MT:...', maxLines: 3),
            OutlinedButton(
              key: const ValueKey('qr-decode'),
              onPressed: () {
                if (_pasted.text.isNotEmpty) _show(tabContext, Uint8List.fromList(utf8.encode(_pasted.text)));
              },
              child: const Text('Decode'),
            ),
          ],
        ),
      ),
      talk: _codes.isEmpty
          ? const Center(child: Text('Scan a code or paste its text in Setup.'))
          : ListView(
              children: [
                for (final code in _codes)
                  Card(
                    margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(code.kind.title, style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 4),
                          Text(code.frames.first.summary),
                          if (code.error != null) Text(code.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                          if (qrTarget(code) case final target?) ...[
                            const SizedBox(height: 8),
                            FilledButton.tonal(key: ValueKey('qr-open-${target.toolId}'), onPressed: () => _open(target), child: Text(target.what)),
                          ] else
                            Text('See the Inside tab for every field.', style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
