# OBC-CONF — conformance peer layout (single source)

The one definition of the conformance peer's GATT database, advertisement and control point
(conformance.md "Peer", PLAN Appendix C). Language-neutral: the Dart virtual peer
(`packages/one_ble_connect_testing/lib/src/obc_conf.dart`) and the Bumble peer (T-301) implement it,
and each has a test that parses this file and fails on drift. Change this file first, then both peers.

Table format is parsed by tests: keep one row per item, names and values in backticks.

## UUIDs

All vendor UUIDs share the base `4f424300-0000-4000-8000-00000000xxxx`.

| Name | UUID | Kind | Properties | Permissions | Initial value |
|---|---|---|---|---|---|
| `service` | `4f424300-0000-4000-8000-000000000001` | primary service | — | — | — |
| `includedService` | `4f424300-0000-4000-8000-000000000002` | secondary service, included by `service` | — | — | — |
| `extraService` | `4f424300-0000-4000-8000-000000000003` | primary service, only after `cmdAddService` | — | — | — |
| `staticRead` | `4f424300-0000-4000-8000-000000000101` | characteristic of `service` | `read` | `read` | `4f424301` |
| `echo` | `4f424300-0000-4000-8000-000000000102` | characteristic of `service` | `read, write` | `read, write` | empty |
| `longValue` | `4f424300-0000-4000-8000-000000000103` | characteristic of `service` | `read, write` | `read, write` | 512 bytes, byte i = i mod 256 |
| `sink` | `4f424300-0000-4000-8000-000000000104` | characteristic of `service` | `writeWithoutResponse` | `write` | empty |
| `sinkCounter` | `4f424300-0000-4000-8000-000000000105` | characteristic of `service` | `read` | `read` | packets received (uint32 LE) + bytes received (uint32 LE), starts `0000000000000000` |
| `notifyCounter` | `4f424300-0000-4000-8000-000000000106` | characteristic of `service` | `read, notify` | `read` | uint32 LE counter, starts `00000000`; +1 and notified every `cmdNotifyPeriod` while subscribed |
| `indicate` | `4f424300-0000-4000-8000-000000000107` | characteristic of `service` (indicate-only, Peer item 8) | `read, write, indicate` | `read, write` | empty; a written value is indicated back |
| `notifyIndicate` | `4f424300-0000-4000-8000-000000000108` | characteristic of `service` (Peer item 8) | `read, write, notify, indicate` | `read, write` | empty; a written value is sent back to subscribers |
| `encrypted` | `4f424300-0000-4000-8000-000000000109` | characteristic of `service` | `read, write` | `encryptedRead, encryptedWrite` | `736563726574` ("secret") |
| `sameUuid` | `4f424300-0000-4000-8000-00000000010a` | two characteristics of `service` with this UUID (Peer item 1) | `read` | `read` | first `01`, second `02` |
| `controlPoint` | `4f424300-0000-4000-8000-0000000001ff` | characteristic of `service`, last in the service | `write` | `write` | — (see Control point) |
| `writableDescriptor` | `4f424300-0000-4000-8000-000000000201` | descriptor of `echo` (Peer item 2) | — | `read, write` | `00` |
| `includedValue` | `4f424300-0000-4000-8000-000000000301` | characteristic of `includedService` | `read` | `read` | `696e636c75646564` ("included") |
| `extraValue` | `4f424300-0000-4000-8000-000000000302` | characteristic of `extraService` | `read` | `read` | `6578747261` ("extra") |

Other descriptors: `echo` also carries a read-only Characteristic User Description (0x2901) with
value `4563686f` ("Echo"), before `writableDescriptor`. Every characteristic with notify or indicate
has a CCCD (0x2902). Characteristic order in `service`: as listed above (`sameUuid` twice, then
`controlPoint`). L2CAP echo server (Appendix C): no GATT attribute; its PSM is defined with the
L2CAP fakes (T-215b / ADR-0010).

## Advertisement (Peer items 4 and 5)

| Field | Value |
|---|---|
| `name` | `OBC-CONF` |
| `address` | `02:0B:C0:00:00:01` — the public address the peer advertises on (test value; the Bumble peer configures its controller with it) |
| `advertisingData.serviceUuids` | `service` |
| `advertisingData.manufacturerData` | company `0xffff`, bytes `0102` |
| `advertisingData.includeTxPower` | `true` |
| `txPowerLevel` | `0` (dBm, the value of the tx power AD) |
| `scanResponse.localName` | `OBC-CONF` |
| `scanResponse.serviceData` | UUID `0xfff0`, bytes `aabb` |
| `solicitedServiceUuids` | `0xfff1` (in the scan response) |
| `connectable` | `true` |

Flags 0x06 precede the advertising data. Both parts fit 31 bytes (legacy).

Variants set by `cmdRestartAdvertising`:

| Variant | Advertisement |
|---|---|
| `0` | the payload above (legacy, connectable, scannable) |
| `1` | as `0`, manufacturer data bytes `0304` |
| `2` | extended, connectable, non-scannable: no scan response; the advertising data carries every field of both parts of `0` (service UUID, manufacturer data `0102`, tx power, complete local name, service data, solicited UUID), ≤ 251 bytes; primary PHY LE 1M, secondary PHY LE 1M |

## Control point

A write with response to `controlPoint`. Multi-byte arguments are little-endian. A wrong length →
ATT `0x0d` (invalid attribute value length); an empty write → `0x0d`; an unknown opcode or variant →
ATT `0x80`. Effects that change the link or the database start after the write response.

| Command | Byte | Arguments | Length | Effect |
|---|---|---|---|---|
| `cmdDisconnect` | `0x01` | reason (uint8, HCI) | `2` | disconnect now with that HCI reason |
| `cmdRejectNext` | `0x02` | error (uint8, ATT) | `2` | the next ATT request fails with that error |
| `cmdDelayNext` | `0x03` | delay (uint16, ms) | `3` | the next ATT response is delayed |
| `cmdAddService` | `0x04` | — | `1` | add `extraService` (services changed) |
| `cmdRemoveService` | `0x05` | — | `1` | remove `extraService` (services changed) |
| `cmdRestartAdvertising` | `0x06` | variant (uint8, 0–2) | `2` | restart advertising with that variant |
| `cmdNotifyDuringRead` | `0x07` | — | `1` | the next read of a subscribed characteristic is preceded by a notification of its value |
| `cmdRejectConnections` | `0x08` | count (uint8) | `2` | the next `count` connections are accepted and terminated within 100 ms (HCI `0x13`), before the ATT MTU exchange |
| `cmdNotifyPeriod` | `0x09` | period (uint16, ms; 0 = off) | `3` | `notifyCounter` notification period |

| Default | Value |
|---|---|
| `notifyPeriod` | `0` (off: `notifyCounter` sends nothing until `cmdNotifyPeriod` sets a period) |
