# Vispek Spectrometer BLE SDK

Connect Vispek spectrometers to Android and iOS apps over Bluetooth Low Energy (BLE). Read device information and capture a full spectrum or a spectrum with ultraviolet (UV) illumination disabled.

## SDKs and demos

| Platform | SDK contents | Demo project | Integration guide |
| --- | --- | --- | --- |
| Android | Java integration source and BLE transport AAR | [VispekSDKDemo](android_SDK/VispekSDKDemo/) | [Android integration guide](android_SDK/README.md) |
| iOS | Objective-C integration source | [SDKDemo](ios_SDK/SDKDemo/) | [iOS integration guide](ios_SDK/README.md) |

## Quick start

1. Clone the repository.

   ```sh
   git clone https://github.com/vispek/sdk.git
   cd sdk
   ```

2. Run the demo on a physical device.
   - On **Android**, open `android_SDK/VispekSDKDemo` in Android Studio. Use JDK 17 and Android SDK 34.
   - On **iOS**, open `ios_SDK/SDKDemo/SDKDemo.xcodeproj` in Xcode. Choose a deployment target supported by your Xcode version. Select a signing team and a physical device. [iOS demo setup](ios_SDK/README.md#run-the-demo)
3. Turn on the spectrometer and enable Bluetooth on the mobile device. Tap **Connect device**, grant the requested permissions, and select the spectrometer.
4. Wait for the demo to read the device information. Tap **Full spectrum scan** or **Scan without UV**. The demo displays the samples and wavelengths after a successful scan.

## Device compatibility and spectrum output

The Android demo sets its minimum OS to Android 6.0 (API 23). The iOS demo has a deployment target of iOS 12.0.

Use a device model with a wavelength profile. The firmware must support the selected scan mode. [Product models and wavelength profiles](Device_Protocol_Docs/Device_Protocol_Integration_Guide_EN.md#product-models-with-wavelength-profiles)

A successful scan returns two comma-separated strings. `spectrumData` contains 44 samples. `wavelengths` contains 44 wavelengths in nanometers (nm). Pair the values by position in CH01–CH44 order.

## Direct BLE integration

For computers, gateways, and embedded hosts that support the BLE Central role, use the device protocol. [Device protocol and Python example](Device_Protocol_Docs/Device_Protocol_Integration_Guide_EN.md)

To build spectrometer control software with an AI coding agent, ask the agent to read `Device_Protocol_Docs/Device_Protocol_Integration_Guide_EN.md` directly. [Raw Markdown](https://raw.githubusercontent.com/vispek/sdk/master/Device_Protocol_Docs/Device_Protocol_Integration_Guide_EN.md)

## Report an issue

Include the device model, firmware version, mobile OS version, SDK version or commit SHA, steps to reproduce, and error message. [Open a GitHub issue](https://github.com/vispek/sdk/issues)
