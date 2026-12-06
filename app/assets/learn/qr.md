# QR codes

*A picture of bytes; the text inside says what to do*

```text
camera ─► QR symbol ─► bytes ─► "mqtt://broker.lan:1883"
                                   │  a text convention
                                   ▼
                       open MQTT with host + port filled in
```

A QR code only carries bytes (up to about 3 KB). Everything else is a
convention on the text: the scanner reads the bytes, the app decides what
they mean.

## Conventions this tool reads

| Starts with | Means | Example |
|---|---|---|
| `WIFI:` | join a network | `WIFI:T:WPA;S:Lab;P:secret;;` |
| `MT:` | Matter pairing code | `MT:Y.K9042C00KA0648G00` |
| `{"ver":…` | ESP32 provisioning | `{"name":"PROV_1","pop":"abcd1234","transport":"ble"}` |
| `scheme://` | a link | `mqtt://`, `ws://`, `http://`, `coap://`, `tcp://` |

## Wi-Fi

Parts end at `;`, the code ends with `;;`. A `\` keeps the next character,
so a network called `Lab;2` is written `S:Lab\;2`. The password is in clear
text: anyone who photographs the code can join, and an exported log holds it.

## Matter

`MT:` + Base38 text. Base38 packs 3 bytes into 5 characters from
`0-9 A-Z - .`: all of them fit QR's compact alphanumeric mode. The 11 bytes
(88 bits, lowest bit first) are:

| Bits | Field |
|---|---|
| 0–2 | version (0) |
| 3–18 | vendor id (0xFFF1–0xFFF4: test vendors) |
| 19–34 | product id |
| 35–36 | commissioning flow |
| 37–44 | discovery: SoftAP, BLE, on network |
| 45–56 | discriminator: tells devices apart while pairing |
| 57–83 | passcode: the secret that proves you hold the device |
| 84–87 | padding (0) |

Open the second frame in Inside and try "What if…": change a byte, watch
the passcode change.

## ESP32 provisioning

Espressif's `wifi_prov` example prints this QR. `name` is what the device
advertises, `pop` (proof of possession) is its short secret, `transport` is
`ble` or `softap`. Provisioning itself needs Espressif's app; this tool only
shows the parts.

## Gotchas

- The scanner is Google's (Play services): no camera permission, but no
  scan on a phone without Google services. Paste the text instead.
- Some generators put quotes around the SSID: phones then join a network
  with quotes in its name.
