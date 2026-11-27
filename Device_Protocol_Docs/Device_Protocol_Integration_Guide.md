# Vispek Device Integration and Spectrum Output

## Choose a connection method

- **Android or iOS app.** Download the SDK for your platform from Developer Resources on the product page. Open its `README.md` and demo project. When the connection is ready, call `captureSpectrum` for a full scan or `captureSpectrumWithoutUV` for a scan without UV. [SDK downloads](https://www.vispek.cn/en/product-detail)
- **Computer, gateway, or embedded host.** Use the direct connection procedure below if the host supports the Bluetooth Low Energy (BLE) Central role and the device provides the listed service. The Python example at the end lists devices, reads the product model, and captures a spectrum.
- **Serial or cellular interface.** Use the section “Information for other interfaces” to identify the required documents. The 27 models in the table have wavelength profiles. Confirm the available interface for the specific model and firmware.

## Connect over BLE

| Item | UUID | Use |
| --- | --- | --- |
| Service | `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | Discover this service after connecting. |
| RX characteristic | `6e400002-b5a3-f393-e0a9-e50e24dcca9e` | Write requests from the host to the device. |
| TX characteristic | `6e400003-b5a3-f393-e0a9-e50e24dcca9e` | Subscribe to device responses. |

Show candidate devices whose names start with `VSPK` or `VSNU` by default. Prefer the local name from the advertisement. Use the name from the operating system if the local name is missing. Skip devices marked as nonconnectable when the platform reports that flag. Deduplicate results by the identifier from the current scan. Sort candidates by signal strength (RSSI). Provide a Show all devices option so users can select devices with missing or different names.

The service UUID belongs to the Nordic UART Service. Use it as a scan filter after you confirm that the target firmware includes the UUID in its advertisements. Read the product model after connection to confirm capture support. [Nordic UART Service](https://nrfconnectdocs.nordicsemi.com/ncs/latest/nrf/libraries/bluetooth/services/nus.html)

1. Scan for nearby BLE devices. Let the user select a device and connect using its identifier from the scan.
2. Find RX and TX in the service. Enable notifications or indications on TX and wait for the subscription to complete. If the host writes the TX Client Characteristic Configuration Descriptor (CCCD, `0x2902`) directly, use the value supported by TX. Write `01 00` for notifications or `02 00` for indications. [CCCD values](https://android.googlesource.com/platform/frameworks/base/+/0e2d281/core/java/android/bluetooth/BluetoothGattDescriptor.java)
3. Write one complete request to RX. Use a write with response when RX supports it. If RX supports only writes without response, use that method. Read the operation result from TX in both cases.
4. Read the full product model with `0x22`. Match it to the model table below and select the wavelength profile before enabling capture. Send one request at a time. Allow 10 seconds for a device information request and 30 seconds in total from the start of each capture request. The model read and the capture have separate deadlines.

## Send a request and identify its response

The table uses hexadecimal values. Send binary bytes. Byte offsets start at 0. A standard request contains 20 bytes. Start with the bytes in the table, fill the remaining positions through byte 18 with `00`, and write the listed CRC in byte 19.

| Operation | Request prefix | Byte 19 | Relevant fields in the TX response |
| --- | --- | --- | --- |
| Read battery level | `3D 01` | `CA` | `5A 01 PP`. `PP` is the percentage from `00` to `64`. |
| Read serial number | `3D 15` | `CC` | `5A FF 15 LL <text>` |
| Read hardware version | `3D 16` | `B2` | `5A FF 16 LL <text>` |
| Read firmware version | `3D 17` | `98` | `5A FF 17 LL <text>` |
| Read product model | `3D 22` | `EF` | `5A FF 22 LL <text>` |
| Read temperature | `3D 23` | `C5` | `5A FF 23 TT TT`. Read bytes 3–4 as an unsigned big-endian integer and divide by 100 for °C. |
| Full spectrum scan | `3D 11 17 03 FF 01` | `DD` | `5A 11` sample notifications and `5A FF 11` status notifications. |
| Scan without UV | `3D 11 17 03 FF 04` | `A5` | Uses the same notifications and output order as a full scan. |
| Shut down | `3D 13` | `30` | `5A FF 13 00` acknowledges shutdown. |

In each text response, byte 3 (`LL`) gives the number of UTF-8 bytes, from 1 to 15. Read that many bytes starting at byte 4. Trim padding from each end and preserve the original case of the model.

Battery level and temperature use numeric fields. For example, a response starting with `5A 01 64` gives 100% battery. A response starting with `5A FF 23 09 C4` gives 25.00 °C.

**CRC-8** covers bytes 0–18. Use an initial value of `0x00` and polynomial `0x07`. Process the most significant bit first. Use no input or output reflection and a final XOR of `0x00`. The hardware protocol also places the CRC at byte 19 of a standard 20-byte response. The direct connection example checks the length and CRC of each matching notification. The mobile SDKs decode the fields present in a response. If the example reports a length or CRC error with the same firmware, record the original notification and firmware version for review.

## Convert sample notifications to two strings

Read the product model and select its wavelength profile before capture. Start each capture with an empty sample buffer. This format applies to firmware that sends one complete standard frame per TX notification. Match each notification to the current request.

| Notification prefix | Meaning | Host action |
| --- | --- | --- |
| `5A FF 11 00` | Started | Continue waiting for sample notifications. |
| `5A 11 II` | One sample record | Store the record at index `II` using the byte positions below. Records can be processed in any arrival order. |
| `5A FF 11 01` | Device rejected the capture | End this request and discard its samples. You can retry on the same connection. |
| `5A FF 11 02` | Device reports completion | Return the strings only after receiving every required index. |

Byte 2 of the sample notification contains index `i`. NT2060 and NT2090 send sample notifications with indices 1 through 22 per scan. Each notification contains two samples for consecutive channels. Output positions start at 1.

| Bytes in the sample notification | Encoding | Use |
| --- | --- | --- |
| 3–4 | Unsigned 16-bit big-endian integer | Band field reported by the device. The SDK pairs output with the wavelength profile for the product model. |
| 8–10 | Unsigned 24-bit big-endian integer | Store at position `2*i-1` in `spectrumData`. |
| 5–7 | Unsigned 24-bit big-endian integer | Store at position `2*i` in `spectrumData`. |

- Both scan modes output 44 samples and 44 wavelengths in CH01–CH44 order. Both strings use commas. Pair entries by position. Wavelengths are in nm.
- A scan without UV requests that compatible firmware disable ultraviolet illumination for the scan. The SDK keeps all samples reported by the device, including zeros.
- Reject a capture if an index is out of range, appears twice, is missing at completion, or the device reports an unknown status. After a timeout, disconnect, or invalid frame, discard the partial result. Reconnect and subscribe to TX before retrying.

## Product models with wavelength profiles

Match the full model string returned by `0x22`. On a device that supports the same BLE commands, you can read information such as the model, serial number, firmware version, and battery level independently of a wavelength profile. An unknown model stops both scan modes before the SDK sends the capture request. Android returns `UNKNOWN_MODEL`. iOS returns error code `7` in the `VispekDevice` domain. If the model is mapped but the profile is unavailable, Android returns `MISSING_WAVELENGTHS` and iOS returns code `8`. Provide Vispek with the full model string and firmware version to confirm the profile.

| Chip | Product models |
| --- | --- |
| NT2060 | `AR-NB-B1`, `CT-BL-W1`, `FS-R4-B1`, `FT-BL-R1`, `FT-R4-R1`, `FT-R4-T1`, `GY-BL-T1`, `GY-R4-T1`, `LT-BL-G1`, `LT-BL-W3`, `NT-BL-A1`, `SB-Gas-4G`, `SB-Water-4G`, `XT-R4-T1` |
| NT2060G | `DT-BL-R1`, `GY-BL-R1`, `NT-BL-G1`, `NT-BL-Y1`, `TR-NB-01`, `XT-R4-R1`, `XT-R4-T2`, `ZC-BL-W1` |
| NT2090 | `LT-BL-W3N`, `LT-BL-W4`, `NT-BL-B1N` |
| NT2090G | `DT-BL-R1N`, `NT-BL-G1N` |

NT2060G uses the same wavelengths as NT2060. NT2090G uses the same wavelengths as NT2090.

| Profile | CH01–CH44 wavelengths (nm) |
| --- | --- |
| NT2060 / NT2060G | `254,256,276,278,369,372,400,402,454,456,520,523,559,562,610,612,630,633,667,670,700,702,804,806,850,852,890,893,933,935,973,975,998,1002,1217,1221,1301,1306,1469,1475,1546,1552,1634,1640` |
| NT2090 / NT2090G | `254,256,276,278,369,372,400,402,454,456,520,523,559,562,610,612,700,702,850,852,1000,1002,1160,1165,1180,1186,1240,1246,1300,1310,1340,1348,1400,1410,1450,1458,1469,1474,1500,1510,1546,1553,1634,1640` |

## Worked capture example

This example uses synthetic data for `NT-BL-G1`. The two sample values at index `i` are `1000+i` and `2000+i`. The table shows the first and last sample notifications. All intermediate indices are also required to produce the complete result.

| Operation | Complete 20-byte frame |
| --- | --- |
| Host requests the model | `3D 22 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 EF` |
| Device reports `NT-BL-G1` | `5A FF 22 08 4E 54 2D 42 4C 2D 47 31 00 00 00 00 00 00 00 77` |
| Host requests a full scan | `3D 11 17 03 FF 01 00 00 00 00 00 00 00 00 00 00 00 00 00 DD` |
| Device acknowledges the start | `5A FF 11 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 06` |
| Device sends the first index | `5A 11 01 00 FF 00 07 D1 00 03 E9 00 00 00 00 00 00 00 00 64` |
| Device sends the last index | `5A 11 16 06 72 00 07 E6 00 03 FE 00 00 00 00 00 00 00 00 5C` |
| Device signals completion | `5A FF 11 02 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 02` |

To test a scan without UV, use `3D 11 17 03 FF 04 00 00 00 00 00 00 00 00 00 00 00 00 00 A5` for the capture request. Decode the device responses using the same rules.

In the first sample notification, `00 03 E9` decodes to 1001 for CH01 (254 nm). `00 07 D1` decodes to 2001 for CH02 (256 nm). The full result follows.

```json
{
  "spectrumData": "1001,2001,1002,2002,1003,2003,1004,2004,1005,2005,1006,2006,1007,2007,1008,2008,1009,2009,1010,2010,1011,2011,1012,2012,1013,2013,1014,2014,1015,2015,1016,2016,1017,2017,1018,2018,1019,2019,1020,2020,1021,2021,1022,2022",
  "wavelengths": "254,256,276,278,369,372,400,402,454,456,520,523,559,562,610,612,630,633,667,670,700,702,804,806,850,852,890,893,933,935,973,975,998,1002,1217,1221,1301,1306,1469,1475,1546,1552,1634,1640"
}
```

## Information for other interfaces

Devices can use the same chip with different interfaces. Give Vispek the full model from the label, hardware version, firmware version, and physical or network interface. Request the interface specification for that model and a matching example of a request, response, or device report.

| Device interface | Information required for integration |
| --- | --- |
| USB serial, UART, or RS-485 | Interface, pinout, electrical requirements, baud rate, data bits, stop bits, and parity. Obtain the frame boundaries, device address if applicable, capture command, response fields, and checksum rules. |
| 4G or NB-IoT | Gateway or platform, whether the device reports automatically or responds to a request, endpoint, authentication method, device identifier, message fields, and a sample with its wavelength mapping. |

For example, `SB-Water-4G` uses the NT2060 wavelength profile. Integrating it over 4G also requires the network interface specification for this device.

## Run the example on a computer

Use a computer with BLE and grant Bluetooth access to the program. Install Python 3.11 or later. Save the entire Python block below as `vispek_capture.py`. It includes the product models and wavelength profiles. [Bleak 3.1.0 requirements](https://pypi.org/project/bleak/3.1.0/)

```shell
python -m pip install bleak==3.1.0
python vispek_capture.py
```

The first command installs the dependency. The second lists devices whose names start with `VSPK` or `VSNU`, in order of signal strength. Run `python vispek_capture.py --all-devices` to show all visible devices if the target is missing.

Replace `DEVICE_ID` below with the target identifier from that list. The first command below reads only the model. The other two each take one capture. A successful capture prints the device values in the JSON format shown above. The example closes the connection at the end of each run.

```shell
python vispek_capture.py "DEVICE_ID"
python vispek_capture.py "DEVICE_ID" full
python vispek_capture.py "DEVICE_ID" no-uv
```

```python
import argparse
import asyncio
import json

from bleak import BleakClient, BleakScanner
from bleak.exc import BleakError

SERVICE = "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
RX = "6e400002-b5a3-f393-e0a9-e50e24dcca9e"
TX = "6e400003-b5a3-f393-e0a9-e50e24dcca9e"
DEVICE_NAME_PREFIXES = ("VSPK", "VSNU")
MODES = {"full": 0x01, "no-uv": 0x04}

BANDS_NM = {
    "2060": (
        254, 256, 276, 278, 369, 372, 400, 402, 454, 456, 520,
        523, 559, 562, 610, 612, 630, 633, 667, 670, 700, 702,
        804, 806, 850, 852, 890, 893, 933, 935, 973, 975, 998,
        1002, 1217, 1221, 1301, 1306, 1469, 1475, 1546, 1552, 1634, 1640,
    ),
    "2090": (
        254, 256, 276, 278, 369, 372, 400, 402, 454, 456, 520,
        523, 559, 562, 610, 612, 700, 702, 850, 852, 1000, 1002,
        1160, 1165, 1180, 1186, 1240, 1246, 1300, 1310, 1340, 1348, 1400,
        1410, 1450, 1458, 1469, 1474, 1500, 1510, 1546, 1553, 1634, 1640,
    ),
}
FAMILY_MODELS = {
    "2060": {
        "AR-NB-B1", "CT-BL-W1", "FS-R4-B1", "FT-BL-R1",
        "FT-R4-R1", "FT-R4-T1", "GY-BL-T1", "GY-R4-T1",
        "LT-BL-G1", "LT-BL-W3", "NT-BL-A1", "SB-Gas-4G",
        "SB-Water-4G", "XT-R4-T1", "DT-BL-R1", "GY-BL-R1",
        "NT-BL-G1", "NT-BL-Y1", "TR-NB-01", "XT-R4-R1",
        "XT-R4-T2", "ZC-BL-W1",
    },
    "2090": {
        "LT-BL-W3N", "LT-BL-W4", "NT-BL-B1N", "DT-BL-R1N",
        "NT-BL-G1N",
    },
}


class CaptureRejected(Exception):
    pass


def crc8(data):
    crc = 0
    for value in data:
        crc ^= value
        for _ in range(8):
            crc = ((crc << 1) ^ (0x07 if crc & 0x80 else 0)) & 0xFF
    return crc


def request(code, parameters=b""):
    body = bytes((0x3D, code)) + parameters
    if len(body) > 19:
        raise ValueError("The request body exceeds 19 bytes.")
    body = body.ljust(19, b"\x00")
    return body + bytes((crc8(body),))


def bands_for(model):
    for family, models in FAMILY_MODELS.items():
        if model in models:
            return BANDS_NM[family]
    raise ValueError(f"No wavelength profile for product model {model!r}.")


async def next_reply(inbox, *prefixes):
    while True:
        frame = await inbox.get()
        if frame is None:
            raise ConnectionError("Device disconnected.")
        if frame.startswith(prefixes):
            if len(frame) != 20:
                raise ValueError(f"Received {len(frame)} bytes. This example requires a 20-byte notification.")
            if crc8(frame[:19]) != frame[19]:
                raise ValueError("Notification CRC-8 check failed.")
            return frame


async def read_model(send, inbox):
    async with asyncio.timeout(10):
        await send(0x22)
        frame = await next_reply(inbox, b"\x5a\xff\x22")
    size = frame[3]
    if not 1 <= size <= 15:
        raise ValueError("Invalid product model response.")
    padding = "".join(chr(c) for c in range(33))
    model = frame[4:4 + size].decode("utf-8").strip(padding)
    if not model:
        raise ValueError("Invalid product model response.")
    return model


async def capture(send, inbox, bands, mode):
    record_count = len(bands) // 2
    samples = {}
    async with asyncio.timeout(30):
        await send(0x11, bytes((0x17, 0x03, 0xFF, MODES[mode])))
        while True:
            frame = await next_reply(inbox, b"\x5a\x11", b"\x5a\xff\x11")
            if frame[1] == 0x11:
                index = frame[2]
                if not 1 <= index <= record_count or index in samples:
                    raise ValueError(f"Duplicate or out-of-range sample index {index}.")
                first = int.from_bytes(frame[8:11], "big")
                second = int.from_bytes(frame[5:8], "big")
                samples[index] = (first, second)
                continue
            status = frame[3]
            if status == 0:
                continue
            if status == 1:
                raise CaptureRejected("The device rejected this capture.")
            if status != 2 or len(samples) != record_count:
                raise ValueError("Invalid capture status or incomplete samples.")
            break
    values = []
    for index in range(1, record_count + 1):
        values.extend(samples[index])
    return {
        "spectrumData": ",".join(map(str, values)),
        "wavelengths": ",".join(map(str, bands)),
    }


async def run(device_id, mode, all_devices=False):
    nearby = await BleakScanner.discover(timeout=8, return_adv=True)
    if not device_id:
        listed = False
        for device, advert in sorted(nearby.values(), key=lambda item: item[1].rssi, reverse=True):
            name = advert.local_name or device.name or ""
            if all_devices or name.upper().startswith(DEVICE_NAME_PREFIXES):
                print(device.address, name)
                listed = True
        if not listed:
            print("No nearby BLE devices found." if all_devices else
                  "No Vispek candidates found. Use --all-devices to see all devices.")
        return
    device = next((d for d, _ in nearby.values()
                   if d.address.casefold() == device_id.casefold()), None)
    if device is None:
        raise ValueError("Device identifier not found. List nearby devices again.")

    inbox = asyncio.Queue()
    async with BleakClient(device, timeout=20,
                           disconnected_callback=lambda _: inbox.put_nowait(None)) as client:
        service = client.services.get_service(SERVICE)
        if service is None:
            raise ValueError("Vispek BLE service not found.")
        rx = service.get_characteristic(RX)
        tx = service.get_characteristic(TX)
        if rx is None or not {"write", "write-without-response"}.intersection(rx.properties):
            raise ValueError("Writable RX characteristic not found.")
        if tx is None or not {"notify", "indicate"}.intersection(tx.properties):
            raise ValueError("TX characteristic does not support notifications or indications.")
        async with asyncio.timeout(20):
            await client.start_notify(tx, lambda _, data: inbox.put_nowait(bytes(data)))

        async def send(code, parameters=b""):
            while not inbox.empty():
                if inbox.get_nowait() is None:
                    raise ConnectionError("Device disconnected.")
            await client.write_gatt_char(rx, request(code, parameters),
                                         response="write" in rx.properties)

        model = await read_model(send, inbox)
        if mode is None:
            print(model)
        else:
            result = await capture(send, inbox, bands_for(model), mode)
            print(json.dumps(result))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="List devices, read a product model, or capture one spectrum.")
    parser.add_argument("device", nargs="?", help="Device identifier from the scan list.")
    parser.add_argument("mode", nargs="?", choices=MODES, help="Omit the mode to read only the product model.")
    parser.add_argument("--all-devices", action="store_true", help="List all visible devices when no device is specified.")
    args = parser.parse_args()
    try:
        asyncio.run(run(args.device, args.mode, args.all_devices))
    except TimeoutError:
        raise SystemExit("The device timed out. Reconnect and try again.") from None
    except (BleakError, ConnectionError, ValueError, CaptureRejected) as error:
        raise SystemExit(str(error)) from None
```
