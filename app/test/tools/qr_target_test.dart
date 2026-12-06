import 'package:flutter_test/flutter_test.dart';
import 'package:protocol_lab/protocols/qr/qr_payload.dart';
import 'package:protocol_lab/tools/qr/qr_target.dart';

QrTarget? _target(String text) => qrTarget(decodeQrText(text));

void main() {
  test('mqtt and mqtts: host, port (or the default), TLS, user and password', () {
    final plain = _target('mqtt://broker.lan')!;
    expect(plain.toolId, 'mqtt');
    expect(plain.values, {'host': 'broker.lan', 'port': '1883', 'tls': 'false'});
    expect(plain.what, 'Open MQTT with broker.lan:1883');
    expect(_target('mqtts://bob:p%40ss:x@h:9000')!.values, {'host': 'h', 'port': '9000', 'tls': 'true', 'username': 'bob', 'password': 'p@ss:x'});
  });

  test('http, ws, coap, tcp and udp open their tools', () {
    expect(_target('https://example.com/api')!.values, {'url': 'https://example.com/api', 'method': 'GET'});
    expect(_target('wss://echo.example/ws')!.toolId, 'websocket');
    expect(_target('coap://192.168.1.9/sensors')!.values, {'host': '192.168.1.9', 'port': '5683', 'path': '/sensors'});
    expect(_target('tcp://192.168.4.1:3333')!.values, {'host': '192.168.4.1', 'port': '3333'});
    expect(_target('udp://10.0.0.2:5683')!.toolId, 'udp');
  });

  test('a Wi-Fi code fills the bridge Wi-Fi setup', () {
    final target = _target(r'WIFI:T:WPA;S:Lab\;net;P:secret;;')!;
    expect(target.toolId, 'wifi');
    expect(target.values, {'ssid': 'Lab;net', 'password': 'secret'});
  });

  test('Matter, ESP32 provisioning, text and unknown schemes only show', () {
    for (final text in ['MT:Y.K9042C00KA0648G00', '{"ver":"v1","name":"PROV_1","transport":"ble"}', 'hello', 'ftp://h/x', 'WIFI:T:WPA;P:x;;']) {
      expect(_target(text), isNull, reason: text);
    }
  });
}
