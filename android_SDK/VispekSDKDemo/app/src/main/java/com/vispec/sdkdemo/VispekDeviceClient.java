package com.vispec.sdkdemo;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;

import com.vispec.sdklibrary.bluetooth.BluetoothClient;
import com.vispec.sdklibrary.bluetooth.connect.response.BleNotifyResponse;

import java.util.List;
import java.util.UUID;

import static com.vispec.sdklibrary.bluetooth.Code.REQUEST_SUCCESS;

/** Uses the current Bluetooth connection. Call this API from the main thread. */
public final class VispekDeviceClient {
    private static final UUID SERVICE_UUID = UUID.fromString("6e400001-b5a3-f393-e0a9-e50e24dcca9e");
    private static final UUID WRITE_UUID = UUID.fromString("6e400002-b5a3-f393-e0a9-e50e24dcca9e");
    private static final UUID NOTIFY_UUID = UUID.fromString("6e400003-b5a3-f393-e0a9-e50e24dcca9e");

    public enum Error {
        DISCONNECTED, BUSY, NOTIFICATION_FAILED, WRITE_FAILED, TIMEOUT,
        INVALID_RESPONSE, DEVICE_REJECTED, UNKNOWN_MODEL, MISSING_WAVELENGTHS
    }

    public interface Callback<T> {
        void onResult(T value, Error error);
    }

    /** Comma-separated samples and wavelengths paired by position in channel order. */
    public static final class Spectrum {
        public final String spectrumData;
        /** Comma-separated wavelengths in nanometers (nm). */
        public final String wavelengths;

        private Spectrum(String[] result) {
            spectrumData = result[0];
            wavelengths = result[1];
        }
    }

    private interface Decoder<T> {
        T decode(byte[] data);
    }

    private final class Pending<T> {
        final int command;
        final Decoder<T> decoder;
        final Callback<T> callback;
        final Runnable timeout;
        boolean writeAcknowledged;
        T result;
        Error responseError;

        Pending(int command, Decoder<T> decoder, Callback<T> callback) {
            this.command = command;
            this.decoder = decoder;
            this.callback = callback;
            timeout = () -> {
                if (pending == this) {
                    abort(Error.TIMEOUT);
                }
            };
        }

        void receive(byte[] data) {
            if (!VispekPackets.matches(data, command) || result != null || responseError != null) {
                return;
            }
            try {
                result = decoder.decode(data);
            } catch (IllegalArgumentException exception) {
                abort(Error.INVALID_RESPONSE);
                return;
            } catch (IllegalStateException exception) {
                if (command != VispekPackets.SPECTRUM) {
                    finish(null, Error.DEVICE_REJECTED);
                    return;
                }
                responseError = Error.DEVICE_REJECTED;
            }
            completeIfReady();
        }

        void completeIfReady() {
            if (writeAcknowledged && (result != null || responseError != null)) {
                finish(result, responseError);
            }
        }

        void abort(Error error) {
            ready = false;
            finish(null, error);
            bluetooth.disconnect(address);
        }

        void finish(T value, Error error) {
            pending = null;
            handler.removeCallbacks(timeout);
            callback.onResult(value, error);
        }
    }

    private final BluetoothClient bluetooth;
    private final String address;
    private final WavelengthProfiles profiles;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private boolean ready;
    private boolean closed;
    private Pending<?> pending;

    public VispekDeviceClient(Context context, BluetoothClient bluetooth, String address) {
        this.bluetooth = bluetooth;
        this.address = address;
        profiles = new WavelengthProfiles(context);
    }

    /** Use the address-only constructor for new integrations. */
    @Deprecated
    public VispekDeviceClient(Context context, BluetoothClient bluetooth, String address, String deviceName) {
        this(context, bluetooth, address);
    }

    /** Enable device responses after the Bluetooth SDK reports a connection. */
    public void open(Callback<Boolean> callback) {
        bluetooth.notify(address, SERVICE_UUID, NOTIFY_UUID, new BleNotifyResponse() {
            @Override
            public void onNotify(UUID service, UUID characteristic, byte[] value) {
                if (value == null) {
                    return;
                }
                byte[] data = value.clone();
                handler.post(() -> {
                    if (pending != null) {
                        pending.receive(data);
                    }
                });
            }

            @Override
            public void onResponse(int status) {
                handler.post(() -> {
                    if (!closed) {
                        ready = status == REQUEST_SUCCESS;
                        callback.onResult(ready ? Boolean.TRUE : null,
                                ready ? null : Error.NOTIFICATION_FAILED);
                    }
                });
            }
        });
    }

    /** Release the command session when the device disconnects. */
    public void close() {
        ready = false;
        closed = true;
        if (pending != null) {
            pending.finish(null, Error.DISCONNECTED);
        }
    }

    public void readBattery(Callback<Integer> callback) {
        send(VispekPackets.BATTERY, VispekPackets::battery, callback);
    }

    public void readSerialNumber(Callback<String> callback) {
        send(VispekPackets.SERIAL, VispekPackets::textValue, callback);
    }

    public void readHardwareVersion(Callback<String> callback) {
        send(VispekPackets.HARDWARE, VispekPackets::textValue, callback);
    }

    public void readSoftwareVersion(Callback<String> callback) {
        send(VispekPackets.SOFTWARE, VispekPackets::textValue, callback);
    }

    public void readProductModel(Callback<String> callback) {
        send(VispekPackets.PRODUCT, VispekPackets::textValue, callback);
    }

    public void readTemperature(Callback<Double> callback) {
        send(VispekPackets.TEMPERATURE, VispekPackets::temperature, callback);
    }

    public void shutdown(Callback<Boolean> callback) {
        send(VispekPackets.SHUTDOWN, VispekPackets::shutdown, callback);
    }

    /** Captures a full spectrum using the connected device's product model. */
    public void captureSpectrum(Callback<Spectrum> callback) {
        capture(false, callback);
    }

    /** Requests a scan with ultraviolet illumination disabled. */
    public void captureSpectrumWithoutUV(Callback<Spectrum> callback) {
        capture(true, callback);
    }

    private void capture(boolean withoutUV, Callback<Spectrum> callback) {
        readProductModel((model, error) -> {
            if (error != null) {
                callback.onResult(null, error);
                return;
            }
            String chip = profiles.chipFor(model);
            if (chip.isEmpty()) {
                callback.onResult(null, Error.UNKNOWN_MODEL);
                return;
            }
            List<String> wavelengths = profiles.wavelengths(chip);
            if (wavelengths == null) {
                callback.onResult(null, Error.MISSING_WAVELENGTHS);
                return;
            }
            VispekPackets.Capture capture = new VispekPackets.Capture(wavelengths);
            send(VispekPackets.SPECTRUM, withoutUV, data -> {
                String[] result = capture.accept(data);
                return result == null ? null : new Spectrum(result);
            }, callback);
        });
    }

    private boolean checkReady(Callback<?> callback) {
        if (!ready || closed) {
            callback.onResult(null, Error.DISCONNECTED);
            return false;
        }
        if (pending != null) {
            callback.onResult(null, Error.BUSY);
            return false;
        }
        return true;
    }

    private <T> void send(int command, Decoder<T> decoder, Callback<T> callback) {
        send(command, false, decoder, callback);
    }

    private <T> void send(int command, boolean withoutUV, Decoder<T> decoder, Callback<T> callback) {
        if (!checkReady(callback)) {
            return;
        }
        Pending<T> call = new Pending<>(command, decoder, callback);
        pending = call;
        handler.postDelayed(call.timeout, command == VispekPackets.SPECTRUM ? 30000 : 10000);
        byte[] request = VispekPackets.command(command, withoutUV);
        bluetooth.write(address, SERVICE_UUID, WRITE_UUID, request, status -> handler.post(() -> {
            if (pending != call) {
                return;
            }
            if (status != REQUEST_SUCCESS) {
                call.finish(null, Error.WRITE_FAILED);
                return;
            }
            call.writeAcknowledged = true;
            call.completeIfReady();
        }));
    }
}
