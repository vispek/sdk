# Vispek Android SDK

Open `VispekSDKDemo` in Android Studio with JDK 17 and Android SDK 34. Run the demo on a physical Android device. Enable Bluetooth, grant the permissions requested for scanning, and select a device.

After connection, the demo reads the battery level, temperature, serial number, hardware version, software version, and product model in order. Tap **Read** to refresh a value. Each scan mode has its own button and shows a wait indicator during capture. Confirm shutdown on the same screen.

To integrate, copy the transport AAR from `VispekSDKDemo/app/libs` and use the demo Gradle and manifest files as the dependency and permission reference. Copy `VispekDeviceClient.java`, `VispekPackets.java`, `WavelengthProfiles.java`, and `assets/wavelength_profiles.json`.

If your app targets API 31 or later, declare and request `BLUETOOTH_SCAN` and `BLUETOOTH_CONNECT` before you start Bluetooth operations on Android 12 and later. On Android 6 to 11, request `ACCESS_FINE_LOCATION` before you scan. The demo targets API 34 and uses the included transport AAR.

After connecting, create the client with the device address, call `open`, and wait for the ready callback. Call the client on the main thread and call `close` on disconnection.

Available operations include `readBattery`, `readSerialNumber`, `readHardwareVersion`, `readSoftwareVersion`, `readProductModel`, `readTemperature`, and `shutdown`.

## Capture a spectrum

```java
device.captureSpectrum((result, error) -> {
    if (error == null) {
        String spectrumData = result.spectrumData;
        String wavelengths = result.wavelengths;
    }
});
```

Use `captureSpectrum` for a full spectrum scan. Use `captureSpectrumWithoutUV` to request a scan with ultraviolet illumination disabled. Both modes require compatible device firmware.

The SDK selects wavelengths using the product model reported by the device. Both modes return 44 samples and 44 wavelengths in CH01–CH44 order. `spectrumData` and `wavelengths` are comma-separated strings paired by position. Wavelengths are in nm. A scan without UV keeps all samples reported by the device. See the [device integration guide](../Device_Protocol_Docs/Device_Protocol_Integration_Guide_EN.md).

If the device rejects a capture, the SDK reports `DEVICE_REJECTED` and keeps the Bluetooth connection open. You can retry the capture.
