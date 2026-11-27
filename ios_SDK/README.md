# Vispek iOS SDK

## Run the demo

1. Open `SDKDemo/SDKDemo.xcodeproj` in Xcode on a Mac.
2. In the `SDKDemo` target's **Build Settings**, check **iOS Deployment Target**. The project sets iOS 12.0. For Xcode 26 or 27, set the target to iOS 15.0 or later. Check the **Device Support** column for the iOS version on your test device. [Apple Xcode system requirements](https://developer.apple.com/xcode/system-requirements)
3. In **Signing & Capabilities**, select your signing team. If signing reports a bundle identifier conflict, enter a unique bundle identifier for your team. Run the demo on a physical iOS device.
4. Tap **Connect device**, grant Bluetooth access, and select the spectrometer. The demo lists devices whose advertised local names start with `VSPK` or `VSNU`.

After connection, the demo reads the battery level, temperature, serial number, hardware version, software version, and product model in order. Tap **Read** to refresh a value. Each scan mode has its own button and shows a wait indicator during capture. Confirm shutdown on the same screen.

## Add the SDK to your app

1. Add `VispekDeviceClient.h`, `VispekDeviceClient.m`, and `VispekPackets.h` to your app target. Compile `VispekDeviceClient.m` with automatic reference counting (ARC). [Objective-C sources](SDKDemo/SDKDemo/)
2. Add `wavelength_profiles.json` to the target's **Copy Bundle Resources** build phase. The example loads this file from `[NSBundle mainBundle]`. [Wavelength profiles](SDKDemo/SDKDemo/wavelength_profiles.json)
3. Link `CoreBluetooth.framework`. Set `NSBluetoothAlwaysUsageDescription` in your app's Info settings. If your app supports iOS 12, also set `NSBluetoothPeripheralUsageDescription`. [Demo Info.plist](SDKDemo/SDKDemo/Info.plist)
4. For a Swift app target, import `VispekDeviceClient.h` in the target's Objective-C bridging header. [Import Objective-C into Swift](https://developer.apple.com/documentation/swift/importing-objective-c-into-swift)

## Scan, connect, and capture

Keep a strong reference to the example instance while scanning or connected. Call its methods on the main thread. Use `initWithProfileBundle:` with the bundle that contains `wavelength_profiles.json`.

1. Call `scanWithDiscovery:` and show the discovered devices in your device picker. Keep the `CBPeripheral` from each result.
2. Pass the selected `CBPeripheral` to `connectTo:withoutUV:`. Use `NO` for a full spectrum scan or `YES` for a scan with UV illumination disabled.
3. Wait for `onConnection` to report readiness. The example reads the battery level and starts a capture when the battery request succeeds.
4. Call `disconnect` to stop scanning, cancel a connection attempt, or disconnect before leaving the screen.

```objective-c
#import "VispekDeviceClient.h"

typedef void (^VispekDiscovery)(CBPeripheral *peripheral,
                                NSDictionary *advertisementData,
                                NSNumber *RSSI);

@interface VispekIntegration : NSObject
- (void)scanWithDiscovery:(VispekDiscovery)discovery;
- (void)connectTo:(CBPeripheral *)peripheral withoutUV:(BOOL)withoutUV;
- (void)disconnect;
@end

@interface VispekIntegration ()
@property (nonatomic, strong) VispekDeviceClient *device;
@property (nonatomic) BOOL withoutUV;
- (void)readBatteryAndCapture;
@end

@implementation VispekIntegration

- (instancetype)init {
    self = [super init];
    if (self) {
        _device = [[VispekDeviceClient alloc] initWithProfileBundle:[NSBundle mainBundle]];
        __weak VispekIntegration *weakSelf = self;
        _device.onConnection = ^(BOOL ready, NSError *error) {
            if (error) {
                NSLog(@"Bluetooth error: %@", error.localizedDescription);
                return;
            }
            if (ready) {
                [weakSelf readBatteryAndCapture];
            }
        };
    }
    return self;
}

- (void)scanWithDiscovery:(VispekDiscovery)discovery {
    self.device.onDiscovery = discovery;
    [self.device startScan];
}

- (void)connectTo:(CBPeripheral *)peripheral withoutUV:(BOOL)withoutUV {
    self.withoutUV = withoutUV;
    self.device.onDiscovery = nil;
    [self.device connect:peripheral];
}

- (void)readBatteryAndCapture {
    VispekDeviceClient *device = self.device;
    BOOL withoutUV = self.withoutUV;
    [device readBattery:^(id battery, NSError *error) {
        if (error) {
            NSLog(@"Battery request failed: %@", error.localizedDescription);
            return;
        }
        NSLog(@"Battery level %@", battery);
        VispekSpectrumCompletion completion =
            ^(NSString *spectrumData, NSString *wavelengths, NSError *captureError) {
                if (captureError) {
                    NSLog(@"Capture failed: %@", captureError.localizedDescription);
                    return;
                }
                NSLog(@"Samples %@", spectrumData);
                NSLog(@"Wavelengths in nm %@", wavelengths);
            };
        if (withoutUV) {
            [device captureSpectrumWithoutUV:completion];
        } else {
            [device captureSpectrum:completion];
        }
    }];
}

- (void)disconnect {
    self.device.onDiscovery = nil;
    [self.device disconnect];
}

@end
```

The client reports readiness after it subscribes to device responses. Use `onConnectionStep` to display connection progress. On a connection failure, the error identifies the step that failed. [Demo view controller](SDKDemo/SDKDemo/ViewController.m)

Available operations include `readBattery:`, `readSerialNumber:`, `readHardwareVersion:`, `readSoftwareVersion:`, `readProductModel:`, `readTemperature:`, and `shutdown:`.

## Capture a spectrum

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
