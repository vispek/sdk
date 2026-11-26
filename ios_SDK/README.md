# Vispek iOS SDK

Open `SDKDemo/SDKDemo.xcodeproj` in Xcode. Select a signing team and a physical iOS device. Grant Bluetooth access, select a device, and wait for readiness.

After connection, the demo reads the battery level, temperature, serial number, hardware version, software version, and product model in order. Tap **Read** to refresh a value. Each scan mode has its own button and shows a wait indicator during capture. Confirm shutdown on the same screen.

Add `VispekDeviceClient.h`, `VispekDeviceClient.m`, and `VispekPackets.h` to your app target. Add `wavelength_profiles.json` to Copy Bundle Resources. Link CoreBluetooth and add the Bluetooth usage descriptions shown in the demo's `Info.plist`.

Keep the client on the main thread. Set `onDiscovery` and `onConnection`, then call `startScan`. Call `connect:` for the selected device. The client reports that Bluetooth is ready after it subscribes to device responses. Call `readBattery:` to check the first device reply. On a connection failure, the error identifies the step that failed. To cancel the current connection attempt, call `disconnect` in `onConnectionStep`.

Available operations include `readBattery:`, `readSerialNumber:`, `readHardwareVersion:`, `readSoftwareVersion:`, `readProductModel:`, `readTemperature:`, and `shutdown:`.

## Capture a spectrum

```objective-c
[device captureSpectrum:^(NSString *spectrumData, NSString *wavelengths, NSError *error) {
    if (error == nil) {
        // Read both result strings.
    }
}];
```

Use `captureSpectrum:` for a full spectrum scan and `captureSpectrumWithoutUV:` to request a scan with ultraviolet illumination disabled. Both require compatible device firmware.

## Spectrum output

- `spectrumData` contains device-reported sample values formatted as decimal integers. The SDK decodes and formats the values. Sample units, signal interpretation, and calibration depend on the device and firmware specifications.
- `wavelengths` contains the corresponding wavelengths in nm. Both strings use commas. Pair entries by position.
- Both modes return 44 samples and 44 wavelengths in CH01–CH44 order. A scan without UV keeps all samples reported by the device.

## Supported product models

Both modes select the wavelength profile using the product model reported by the device. The 27 supported models are listed below. NT2060G shares the NT2060 wavelength values. NT2090G shares the NT2090 wavelength values.

| Wavelength profile | Product models |
| --- | --- |
| NT2060 | `AR-NB-B1`, `CT-BL-W1`, `FS-R4-B1`, `FT-BL-R1`, `FT-R4-R1`, `FT-R4-T1`, `GY-BL-T1`, `GY-R4-T1`, `LT-BL-G1`, `LT-BL-W3`, `NT-BL-A1`, `SB-Gas-4G`, `SB-Water-4G`, `XT-R4-T1` |
| NT2060G | `DT-BL-R1`, `GY-BL-R1`, `NT-BL-G1`, `NT-BL-Y1`, `TR-NB-01`, `XT-R4-R1`, `XT-R4-T2`, `ZC-BL-W1` |
| NT2090 | `LT-BL-W3N`, `LT-BL-W4`, `NT-BL-B1N` |
| NT2090G | `DT-BL-R1N`, `NT-BL-G1N` |

## Request handling

Wait for each callback before starting the next operation. The SDK allows 20 seconds to establish the Bluetooth link. It then allows another 20 seconds to discover services and subscribe to responses. Device information requests, including the battery check, have a 10-second timeout. The acquisition command has a 30-second timeout. The SDK reads the product model before sending an acquisition command.

On a response timeout or an invalid or incomplete capture response, the SDK closes the connection. Reconnect and wait for readiness before starting a new capture. If the device explicitly rejects a capture, the SDK reports the error and keeps the connection open. Inspect `NSError.domain` and `NSError.code` to handle errors. In the `VispekDevice` domain, code 7 means the model is unconfigured and code 8 means the wavelength profile is unavailable.

## Backend integration

The iOS app collects data over Bluetooth and uploads it through your application API. Keep the original result strings together with the capture ID, timestamp, capture mode, and device model, serial number, and firmware version. Keep wavelengths paired with their samples in channel order. Use a confirmed device-specific calibration workflow before interpreting sample values as a physical measurement.
