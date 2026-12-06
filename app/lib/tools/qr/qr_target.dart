import '../../protocols/qr/qr_payload.dart';

/// Where a scanned code can take you: a tool and the settings to fill in
/// (the keys of that tool's `SettingsControllers`).
class QrTarget {
  const QrTarget({required this.toolId, required this.what, required this.values});

  final String toolId;

  /// For the button: "Open MQTT with broker.lan:1883".
  final String what;
  final Map<String, String> values;
}

/// Null when the code has no tool to open (Matter, ESP32 provisioning and
/// plain text are only shown).
QrTarget? qrTarget(QrPayload payload) {
  final values = payload.values;
  switch (payload.kind) {
    case QrKind.wifi:
      final ssid = values['ssid'] ?? '';
      if (ssid.isEmpty) return null;
      return QrTarget(toolId: 'wifi', what: 'Join the bridge to "$ssid"', values: {'ssid': ssid, 'password': values['password'] ?? ''});
    case QrKind.link:
      return _linkTarget(payload.text, values);
    case QrKind.matter || QrKind.espProvisioning || QrKind.text:
      return null;
  }
}

QrTarget? _linkTarget(String text, Map<String, String> values) {
  final scheme = values['scheme']!;
  final host = values['host'] ?? '';
  if (host.isEmpty) return null;
  final port = (values['port'] ?? '').isNotEmpty ? values['port']! : '${defaultPorts[scheme] ?? ''}';
  final hostPort = port.isEmpty ? host : '$host:$port';
  switch (scheme) {
    case 'mqtt' || 'mqtts':
      final user = (values['userInfo'] ?? '').split(':');
      return QrTarget(toolId: 'mqtt', what: 'Open MQTT with $hostPort', values: {
        'host': host,
        'port': port,
        'tls': scheme == 'mqtts' ? 'true' : 'false',
        if (user.first.isNotEmpty) 'username': Uri.decodeComponent(user.first),
        if (user.length > 1) 'password': Uri.decodeComponent(user.sublist(1).join(':')),
      });
    case 'http' || 'https':
      return QrTarget(toolId: 'http', what: 'Open HTTP with $hostPort', values: {'url': text, 'method': 'GET'});
    case 'ws' || 'wss':
      return QrTarget(toolId: 'websocket', what: 'Open WebSocket with $hostPort', values: {'url': text});
    case 'coap':
      final path = values['path'] ?? '';
      return QrTarget(toolId: 'coap', what: 'Open CoAP with $hostPort', values: {'host': host, 'port': port, if (path.isNotEmpty) 'path': path});
    case 'tcp' || 'udp':
      return QrTarget(toolId: scheme, what: 'Open ${scheme.toUpperCase()} with $hostPort', values: {'host': host, if (port.isNotEmpty) 'port': port});
    default:
      return null;
  }
}
