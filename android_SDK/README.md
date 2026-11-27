# Vispek Android SDK

## Run the demo

Open `VispekSDKDemo` in Android Studio with JDK 17 and Android SDK 34. Run the demo on a physical Android device. Enable Bluetooth, grant the permissions requested for scanning, and select a device.

After connection, the demo reads the battery level, temperature, serial number, hardware version, software version, and product model in order. Tap **Read** to refresh a value. Each scan mode has its own button and shows a wait indicator during capture. Confirm shutdown on the same screen.

## Add the SDK to your app

1. Copy the transport AAR to `app/libs/`. Add the dependency below to your app module's Gradle file. The AAR requires Android 6.0 (API 23) or later. [Transport AAR](VispekSDKDemo/app/libs/sdklibrary-release.aar)
2. Copy `VispekDeviceClient.java`, `VispekPackets.java`, and `WavelengthProfiles.java` to `app/src/main/java/com/vispec/sdkdemo/`. Keep their package declarations so you can use the imports in the example. [Java sources](VispekSDKDemo/app/src/main/java/com/vispec/sdkdemo/)
3. Copy `wavelength_profiles.json` to `app/src/main/assets/`. The client loads this file to pair the samples with wavelengths. [Wavelength profiles](VispekSDKDemo/app/src/main/assets/wavelength_profiles.json)
4. Add the Bluetooth permission declarations to your app manifest. Use the demo manifest as a reference for an app that targets API 31 or later. Use `neverForLocation` only if your app never derives physical location from Bluetooth scan results. [Demo manifest](VispekSDKDemo/app/src/main/AndroidManifest.xml) · [Android Bluetooth permissions](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions)

```gradle
dependencies {
    implementation(files("libs/sdklibrary-release.aar"))
}
```

On Android 12 and later, request `BLUETOOTH_SCAN` and `BLUETOOTH_CONNECT` at runtime if your app targets API 31 or later. On Android 6 to 11, request `ACCESS_FINE_LOCATION` at runtime before scanning. Start the scan after the user grants access and enables Bluetooth. See `startScan` and `onRequestPermissionsResult` in the demo for the permission request and callback. [Demo activity](VispekSDKDemo/app/src/main/java/com/vispec/sdkdemo/MainActivity.java)

## Scan, connect, and capture

Create one `VispekIntegration` instance in your Activity after you have permission. Change `com.example.app` to your app package. Call its methods on the main thread.

1. Call `scan` and add the reported devices to your device picker. Deduplicate results by `SearchResult.getAddress()`.
2. When the user selects a device, pass its `SearchResult` to `connectAndCapture`. Use `false` for a full spectrum scan or `true` for a scan with UV illumination disabled.
3. Call `disconnect` when the user disconnects or leaves the screen. Disconnect the current session before connecting to another device.

```java
package com.example.app;

import android.app.Activity;
import android.util.Log;

import com.vispec.sdkdemo.VispekDeviceClient;
import com.vispec.sdklibrary.bluetooth.BluetoothClient;
import com.vispec.sdklibrary.bluetooth.connect.listener.BleConnectStatusListener;
import com.vispec.sdklibrary.bluetooth.connect.options.BleConnectOptions;
import com.vispec.sdklibrary.bluetooth.search.SearchRequest;
import com.vispec.sdklibrary.bluetooth.search.SearchResult;
import com.vispec.sdklibrary.bluetooth.search.response.SearchResponse;

import static com.vispec.sdklibrary.bluetooth.Code.REQUEST_SUCCESS;
import static com.vispec.sdklibrary.bluetooth.Constants.STATUS_DISCONNECTED;

public final class VispekIntegration {
    private static final String TAG = "VispekIntegration";

    public interface DeviceFound {
        void onDeviceFound(SearchResult result);
    }

    private final Activity activity;
    private final BluetoothClient bluetooth;
    private String address;
    private int sessionAttempt;
    private VispekDeviceClient device;
    private BleConnectStatusListener connectionListener;

    public VispekIntegration(Activity activity) {
        this.activity = activity;
        bluetooth = new BluetoothClient(activity.getApplicationContext());
    }

    public void scan(DeviceFound listener) {
        if (address != null) {
            return;
        }
        int attempt = ++sessionAttempt;
        bluetooth.stopSearch();
        SearchRequest request = new SearchRequest.Builder()
                .searchBluetoothLeDevice(5000, 1)
                .build();
        bluetooth.search(request, new SearchResponse() {
            @Override
            public void onSearchStarted() {}

            @Override
            public void onDeviceFounded(SearchResult result) {
                activity.runOnUiThread(() -> {
                    if (attempt == sessionAttempt) {
                        listener.onDeviceFound(result);
                    }
                });
            }

            @Override
            public void onSearchStopped() {}

            @Override
            public void onSearchCanceled() {}
        });
    }

    public void connectAndCapture(SearchResult selected, boolean withoutUV) {
        String selectedAddress = selected.getAddress();
        if (address != null || selectedAddress == null) {
            return;
        }
        address = selectedAddress;
        int attempt = ++sessionAttempt;
        bluetooth.stopSearch();
        connectionListener = new BleConnectStatusListener() {
            @Override
            public void onConnectStatusChanged(String changedAddress, int status) {
                activity.runOnUiThread(() -> {
                    if (attempt == sessionAttempt && status == STATUS_DISCONNECTED
                            && selectedAddress.equals(changedAddress)) {
                        releaseConnection(false);
                    }
                });
            }
        };
        bluetooth.registerConnectStatusListener(selectedAddress, connectionListener);
        BleConnectOptions options = new BleConnectOptions.Builder()
                .setConnectTimeout(20000)
                .setServiceDiscoverTimeout(10000)
                .build();
        bluetooth.connect(selectedAddress, options, (status, profile) ->
                activity.runOnUiThread(() -> {
                    if (attempt != sessionAttempt) {
                        return;
                    }
                    if (status != REQUEST_SUCCESS) {
                        Log.e(TAG, "Bluetooth connection failed with status " + status);
                        releaseConnection(true);
                        return;
                    }
                    VispekDeviceClient client =
                            new VispekDeviceClient(activity, bluetooth, selectedAddress);
                    device = client;
                    client.open((ready, error) -> {
                        if (device != client) {
                            return;
                        }
                        if (error != null || !Boolean.TRUE.equals(ready)) {
                            Log.e(TAG, "Device notification setup failed " + error);
                            releaseConnection(true);
                            return;
                        }
                        readBatteryAndCapture(client, withoutUV);
                    });
                }));
    }

    private void readBatteryAndCapture(VispekDeviceClient client, boolean withoutUV) {
        client.readBattery((battery, error) -> {
            if (device != client) {
                return;
            }
            if (error != null) {
                Log.e(TAG, "Battery request failed " + error);
                releaseConnection(true);
                return;
            }
            Log.i(TAG, "Battery level " + battery);
            VispekDeviceClient.Callback<VispekDeviceClient.Spectrum> completion =
                    (result, captureError) -> {
                        if (device != client) {
                            return;
                        }
                        if (captureError != null) {
                            Log.e(TAG, "Capture failed " + captureError);
                            return;
                        }
                        Log.i(TAG, "Samples " + result.spectrumData);
                        Log.i(TAG, "Wavelengths in nm " + result.wavelengths);
                    };
            if (withoutUV) {
                client.captureSpectrumWithoutUV(completion);
            } else {
                client.captureSpectrum(completion);
            }
        });
    }

    public void disconnect() {
        bluetooth.stopSearch();
        releaseConnection(true);
    }

    private void releaseConnection(boolean disconnectTransport) {
        sessionAttempt++;
        String previousAddress = address;
        VispekDeviceClient previousDevice = device;
        address = null;
        device = null;
        if (previousDevice != null) {
            previousDevice.close();
        }
        if (previousAddress != null) {
            bluetooth.unregisterConnectStatusListener(previousAddress, connectionListener);
            connectionListener = null;
            if (disconnectTransport) {
                bluetooth.disconnect(previousAddress);
            }
        }
    }
}
```

Use the same `BluetoothClient` for scanning, connecting, and constructing `VispekDeviceClient`. Call `open` after `connect` succeeds. The ready callback confirms that notifications are enabled. The example logs one capture per connection. To take more captures on the same connection, call the capture method on the ready client and wait for its callback before each new request.

Available operations include `readBattery`, `readSerialNumber`, `readHardwareVersion`, `readSoftwareVersion`, `readProductModel`, `readTemperature`, and `shutdown`.

## Capture a spectrum

Use `captureSpectrum` for a full spectrum scan. Use `captureSpectrumWithoutUV` to request a scan with ultraviolet illumination disabled. Both modes require compatible device firmware.

The SDK selects wavelengths using the product model reported by the device. Both modes return 44 samples and 44 wavelengths in CH01–CH44 order. `spectrumData` and `wavelengths` are comma-separated strings paired by position. Wavelengths are in nm. A scan without UV keeps all samples reported by the device. See the [device integration guide](../Device_Protocol_Docs/Device_Protocol_Integration_Guide_EN.md).

If the device rejects a capture, the SDK reports `DEVICE_REJECTED` and keeps the Bluetooth connection open. You can retry the capture.
