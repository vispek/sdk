package com.vispec.sdkdemo;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.bluetooth.BluetoothAdapter;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import com.vispec.sdklibrary.bluetooth.BluetoothClient;
import com.vispec.sdklibrary.bluetooth.connect.listener.BleConnectStatusListener;
import com.vispec.sdklibrary.bluetooth.connect.options.BleConnectOptions;
import com.vispec.sdklibrary.bluetooth.search.SearchRequest;
import com.vispec.sdklibrary.bluetooth.search.SearchResult;
import com.vispec.sdklibrary.bluetooth.search.response.SearchResponse;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

import static com.vispec.sdklibrary.bluetooth.Code.REQUEST_SUCCESS;
import static com.vispec.sdklibrary.bluetooth.Constants.STATUS_DISCONNECTED;

public final class MainActivity extends Activity {
    private static final int REQUEST_SCAN_PERMISSIONS = 1;

    private BluetoothClient bluetooth;
    private VispekDeviceClient device;
    private String address;
    private int connectionAttempt;
    private AlertDialog scanDialog;
    private Button connectionButton;
    private final List<Button> deviceActions = new ArrayList<>();
    private final List<TextView> informationValues = new ArrayList<>();
    private TextView connectionStatus;
    private TextView scanStatus;
    private TextView informationStatus;
    private TextView controlStatus;
    private ProgressBar scanProgress;
    private Button shutdownButton;
    private LinearLayout shutdownConfirmation;
    private boolean commandInProgress;
    private TextView spectrumData;
    private TextView wavelengths;

    private final BleConnectStatusListener connectionListener = new BleConnectStatusListener() {
        @Override
        public void onConnectStatusChanged(String connectedAddress, int status) {
            runOnUiThread(() -> {
                if (status == STATUS_DISCONNECTED && connectedAddress.equals(address)) {
                    resetConnection(R.string.device_disconnected, false);
                }
            });
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        ScrollView scroll = new ScrollView(this);
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        int padding = dp(20);
        content.setPadding(padding, padding, padding, padding);
        scroll.addView(content, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView title = addText(content, R.string.spectrum_capture, false);
        title.setTextSize(28);
        connectionStatus = addText(content, R.string.device_disconnected, false);
        connectionButton = addButton(content, R.string.connect_device, () -> {
            if (address == null) {
                startScan();
            } else {
                resetConnection(R.string.device_disconnected, true);
            }
        });

        addHeading(content, R.string.spectrum);
        LinearLayout feedback = new LinearLayout(this);
        feedback.setGravity(Gravity.CENTER_VERTICAL);
        content.addView(feedback);
        scanProgress = new ProgressBar(this, null, android.R.attr.progressBarStyleSmall);
        scanProgress.setIndeterminate(true);
        scanProgress.setVisibility(View.GONE);
        LinearLayout.LayoutParams progressLayout = new LinearLayout.LayoutParams(dp(22), dp(22));
        progressLayout.setMarginEnd(dp(8));
        feedback.addView(scanProgress, progressLayout);
        scanStatus = new TextView(this);
        scanStatus.setText(R.string.connect_to_scan);
        scanStatus.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        feedback.addView(scanStatus, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        deviceActions.add(addButton(content, R.string.full_capture, () -> capture(false)));
        deviceActions.add(addButton(content, R.string.no_uv_capture, () -> capture(true)));
        addText(content, R.string.spectrum_data, false);
        spectrumData = addText(content, R.string.empty_value, true);
        addText(content, R.string.wavelengths, false);
        wavelengths = addText(content, R.string.empty_value, true);

        addHeading(content, R.string.device_information);
        informationStatus = addText(content, R.string.information_on_connect, false);
        for (int index = 0; index < INFO_TITLES.length; index++) {
            addInformationRow(content, index);
        }

        addHeading(content, R.string.device_control);
        controlStatus = addText(content, R.string.shutdown_help, false);
        shutdownButton = addButton(content, R.string.shutdown, () -> {
            shutdownConfirmation.setVisibility(View.VISIBLE);
            shutdownButton.setVisibility(View.GONE);
            controlStatus.setText(R.string.shutdown_prompt);
        });
        deviceActions.add(shutdownButton);
        shutdownConfirmation = new LinearLayout(this);
        shutdownConfirmation.setOrientation(LinearLayout.VERTICAL);
        shutdownConfirmation.setVisibility(View.GONE);
        content.addView(shutdownConfirmation);
        addButton(shutdownConfirmation, R.string.confirm_shutdown, this::shutdown);
        addButton(shutdownConfirmation, android.R.string.cancel, () -> {
            hideShutdownConfirmation();
            controlStatus.setText(R.string.shutdown_help);
        });

        setDeviceActionsEnabled(false);
        setContentView(scroll);
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private Button addButton(LinearLayout parent, int title, Runnable action) {
        Button button = new Button(this);
        button.setText(title);
        button.setAllCaps(false);
        button.setMinHeight(dp(48));
        button.setOnClickListener(view -> action.run());
        parent.addView(button, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return button;
    }

    private TextView addText(LinearLayout content, int label, boolean selectable) {
        TextView view = new TextView(this);
        view.setText(label);
        view.setTextIsSelectable(selectable);
        view.setPadding(0, dp(6), 0, dp(6));
        content.addView(view, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return view;
    }

    private void addHeading(LinearLayout content, int title) {
        TextView heading = addText(content, title, false);
        heading.setTextSize(22);
        heading.setPadding(0, dp(20), 0, dp(6));
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            heading.setAccessibilityHeading(true);
        }
    }

    private static final int[] INFO_TITLES = {
            R.string.battery, R.string.temperature, R.string.serial_number,
            R.string.hardware_version, R.string.software_version, R.string.product_model
    };

    private void addInformationRow(LinearLayout content, int index) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        content.addView(row);
        LinearLayout labels = new LinearLayout(this);
        labels.setOrientation(LinearLayout.VERTICAL);
        row.addView(labels, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
        addText(labels, INFO_TITLES[index], false);
        informationValues.add(addText(labels, R.string.empty_value, true));

        Button read = addButton(row, R.string.read, () -> {
            VispekDeviceClient active = beginCommand();
            if (active != null) {
                readInformation(active, index, false);
            }
        });
        read.getLayoutParams().width = ViewGroup.LayoutParams.WRAP_CONTENT;
        read.setContentDescription(getString(R.string.read_information, getString(INFO_TITLES[index])));
        deviceActions.add(read);
    }

    private void setDeviceActionsEnabled(boolean enabled) {
        for (Button action : deviceActions) {
            action.setEnabled(enabled);
        }
    }

    private void startScan() {
        if (scanDialog != null) {
            return;
        }
        if (!hasScanPermissions()) {
            String[] permissions = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
                    ? new String[]{Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT}
                    : new String[]{Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION};
            requestPermissions(permissions, REQUEST_SCAN_PERMISSIONS);
            return;
        }
        BluetoothAdapter adapter = BluetoothAdapter.getDefaultAdapter();
        if (adapter == null || !adapter.isEnabled()) {
            showMessage(R.string.bluetooth_unavailable);
            return;
        }
        if (bluetooth == null) {
            bluetooth = new BluetoothClient(getApplicationContext());
        }

        List<SearchResult> devices = new ArrayList<>();
        ArrayAdapter<String> names = new ArrayAdapter<>(this, android.R.layout.simple_list_item_1);
        AlertDialog picker = new AlertDialog.Builder(this)
                .setTitle(R.string.scanning)
                .setAdapter(names, (dialog, index) -> {
                    dialog.dismiss();
                    connect(devices.get(index));
                })
                .setNegativeButton(android.R.string.cancel, null)
                .create();
        scanDialog = picker;
        picker.setOnDismissListener(dialog -> {
            if (scanDialog == picker) {
                scanDialog = null;
                bluetooth.stopSearch();
            }
        });
        picker.show();

        SearchRequest request = new SearchRequest.Builder().searchBluetoothLeDevice(5000, 1).build();
        bluetooth.search(request, new SearchResponse() {
            @Override
            public void onSearchStarted() {
            }

            @Override
            public void onDeviceFounded(SearchResult result) {
                runOnUiThread(() -> {
                    if (scanDialog != picker || result.getAddress() == null) {
                        return;
                    }
                    for (SearchResult item : devices) {
                        if (result.getAddress().equals(item.getAddress())) {
                            return;
                        }
                    }
                    devices.add(result);
                    String name = result.getName();
                    names.add(name == null || name.isEmpty()
                            ? result.getAddress() : name + "  " + result.getAddress());
                    picker.setTitle(R.string.select_device);
                });
            }

            @Override
            public void onSearchStopped() {
                runOnUiThread(() -> {
                    if (scanDialog == picker && devices.isEmpty()) {
                        picker.setTitle(R.string.no_device_found);
                    }
                });
            }

            @Override
            public void onSearchCanceled() {
            }
        });
    }

    private boolean hasScanPermissions() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            return checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
                    && checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED;
        }
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        if (requestCode != REQUEST_SCAN_PERMISSIONS || isFinishing() || isDestroyed()) {
            return;
        }
        if (hasScanPermissions()) {
            startScan();
        } else {
            showMessage(Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
                    ? R.string.nearby_devices_required : R.string.location_required);
        }
    }

    private void connect(SearchResult result) {
        address = result.getAddress();
        int attempt = ++connectionAttempt;
        connectionStatus.setText(R.string.connecting);
        connectionButton.setText(R.string.disconnect_device);
        scanStatus.setText(R.string.connect_to_scan);
        informationStatus.setText(R.string.information_on_connect);
        controlStatus.setText(R.string.shutdown_help);
        spectrumData.setText(R.string.empty_value);
        wavelengths.setText(R.string.empty_value);
        for (TextView value : informationValues) {
            value.setText(R.string.empty_value);
        }
        bluetooth.registerConnectStatusListener(address, connectionListener);
        BleConnectOptions options = new BleConnectOptions.Builder()
                .setConnectRetry(3)
                .setConnectTimeout(20000)
                .setServiceDiscoverRetry(3)
                .setServiceDiscoverTimeout(10000)
                .build();
        bluetooth.connect(address, options, (code, profile) -> runOnUiThread(() -> {
            if (connectionAttempt != attempt || isDestroyed()) {
                return;
            }
            if (code != REQUEST_SUCCESS) {
                resetConnection(R.string.connection_failed, true);
                return;
            }
            device = new VispekDeviceClient(this, bluetooth, address);
            device.open((ready, error) -> {
                if (connectionAttempt != attempt) {
                    return;
                }
                if (error == null) {
                    connectionStatus.setText(R.string.device_connected);
                    scanStatus.setText(R.string.select_scan_mode);
                    readInformation(beginCommand(), 0, true);
                } else {
                    resetConnection(R.string.connection_failed, true);
                    showError(error);
                }
            });
        }));
    }

    private void resetConnection(int status, boolean disconnect) {
        connectionAttempt++;
        String previousAddress = address;
        address = null;
        VispekDeviceClient previousDevice = device;
        device = null;
        if (previousDevice != null) {
            previousDevice.close();
        }
        if (previousAddress != null) {
            bluetooth.unregisterConnectStatusListener(previousAddress, connectionListener);
            if (disconnect) {
                bluetooth.disconnect(previousAddress);
            }
        }
        connectionButton.setText(R.string.connect_device);
        commandInProgress = false;
        setDeviceActionsEnabled(false);
        hideShutdownConfirmation();
        connectionStatus.setText(status);
        if (scanProgress.getVisibility() == View.VISIBLE) {
            scanProgress.setVisibility(View.GONE);
            scanStatus.setText(R.string.scan_disconnected);
        }
        if (informationStatus.getText().toString().equals(getString(R.string.information_reading))) {
            informationStatus.setText(R.string.device_disconnected);
        }
    }

    private VispekDeviceClient beginCommand() {
        if (device == null || commandInProgress) {
            return null;
        }
        commandInProgress = true;
        hideShutdownConfirmation();
        setDeviceActionsEnabled(false);
        return device;
    }

    private void endCommand(VispekDeviceClient active) {
        if (device == active) {
            commandInProgress = false;
            setDeviceActionsEnabled(true);
        }
    }

    private void readInformation(VispekDeviceClient active, int index, boolean automatic) {
        if (device != active || active == null) {
            return;
        }
        informationStatus.setText(R.string.information_reading);
        VispekDeviceClient.Callback<String> callback = (value, error) -> {
            if (device != active || isDestroyed()) {
                return;
            }
            if (error != null) {
                informationValues.get(index).setText(R.string.read_failed);
                informationStatus.setText(errorMessage(error));
                endCommand(active);
                return;
            }
            informationValues.get(index).setText(value);
            if (automatic && index + 1 < INFO_TITLES.length) {
                readInformation(active, index + 1, true);
                return;
            }
            informationStatus.setText(automatic ? R.string.information_loaded : R.string.value_updated);
            endCommand(active);
        };

        switch (index) {
            case 0:
                active.readBattery((value, error) -> callback.onResult(
                        value == null ? null : value + "%", error));
                break;
            case 1:
                active.readTemperature((value, error) -> callback.onResult(
                        value == null ? null : String.format(Locale.ROOT, "%.2f °C", value), error));
                break;
            case 2: active.readSerialNumber(callback); break;
            case 3: active.readHardwareVersion(callback); break;
            case 4: active.readSoftwareVersion(callback); break;
            case 5: active.readProductModel(callback); break;
        }
    }

    private void capture(boolean withoutUV) {
        VispekDeviceClient active = beginCommand();
        if (active == null) {
            return;
        }
        scanProgress.setVisibility(View.VISIBLE);
        scanStatus.setText(withoutUV ? R.string.scanning_without_uv : R.string.scanning_full_spectrum);
        VispekDeviceClient.Callback<VispekDeviceClient.Spectrum> callback = (result, error) -> {
            if (device != active || isDestroyed()) {
                return;
            }
            scanProgress.setVisibility(View.GONE);
            if (error == null) {
                spectrumData.setText(result.spectrumData);
                wavelengths.setText(result.wavelengths);
                scanStatus.setText(withoutUV ? R.string.no_uv_complete : R.string.full_capture_complete);
            } else {
                scanStatus.setText(errorMessage(error));
            }
            endCommand(active);
        };
        if (withoutUV) {
            active.captureSpectrumWithoutUV(callback);
        } else {
            active.captureSpectrum(callback);
        }
    }

    private void hideShutdownConfirmation() {
        if (shutdownConfirmation.getVisibility() == View.VISIBLE) {
            controlStatus.setText(R.string.shutdown_help);
        }
        shutdownButton.setVisibility(View.VISIBLE);
        shutdownConfirmation.setVisibility(View.GONE);
    }

    private void shutdown() {
        VispekDeviceClient active = beginCommand();
        if (active == null) {
            return;
        }
        controlStatus.setText(R.string.shutdown_sending);
        active.shutdown((value, error) -> {
            if (device == active && !isDestroyed()) {
                controlStatus.setText(error == null ? R.string.shutdown_confirmed : errorMessage(error));
                endCommand(active);
            }
        });
    }

    private void showError(VispekDeviceClient.Error error) {
        showMessage(errorMessage(error));
    }

    private int errorMessage(VispekDeviceClient.Error error) {
        switch (error) {
            case DISCONNECTED: return R.string.device_disconnected;
            case BUSY: return R.string.device_busy;
            case UNKNOWN_MODEL: return R.string.unknown_product_model;
            case MISSING_WAVELENGTHS: return R.string.missing_wavelengths;
            case TIMEOUT: return R.string.device_timeout;
            case DEVICE_REJECTED: return R.string.capture_rejected;
            default: return R.string.device_command_failed;
        }
    }

    private void showMessage(int resource) {
        if (!isFinishing() && !isDestroyed()) {
            Toast.makeText(this, resource, Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onDestroy() {
        if (scanDialog != null) {
            scanDialog.dismiss();
        }
        resetConnection(R.string.device_disconnected, true);
        super.onDestroy();
    }
}
