package com.vispec.sdkdemo;

import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.util.List;

final class VispekPackets {
    static final int BATTERY = 0x01;
    static final int SPECTRUM = 0x11;
    static final int SHUTDOWN = 0x13;
    static final int SERIAL = 0x15;
    static final int HARDWARE = 0x16;
    static final int SOFTWARE = 0x17;
    static final int PRODUCT = 0x22;
    static final int TEMPERATURE = 0x23;
    static final int FULL_SCAN = 0x17;
    static final int MAX_SAMPLE_RECORDS = 22;

    private VispekPackets() {
    }

    static byte[] command(int command, boolean withoutUV) {
        byte[] frame = new byte[20];
        frame[0] = 0x3D;
        frame[1] = (byte) command;
        if (command == SPECTRUM) {
            frame[2] = (byte) FULL_SCAN;
            frame[3] = 3;
            frame[4] = (byte) 0xFF;
            frame[5] = (byte) (withoutUV ? 0x04 : 0x01);
        }
        int crc = 0;
        for (int index = 0; index < frame.length - 1; index++) {
            crc ^= unsigned(frame[index]);
            for (int bit = 0; bit < 8; bit++) {
                crc = ((crc << 1) & 0xFF) ^ ((crc & 0x80) == 0 ? 0 : 0x07);
            }
        }
        frame[frame.length - 1] = (byte) crc;
        return frame;
    }

    static boolean matches(byte[] data, int command) {
        if (data.length < 2 || unsigned(data[0]) != 0x5A) {
            return false;
        }
        if (command == BATTERY || command == SPECTRUM) {
            if (unsigned(data[1]) == command) {
                return true;
            }
        }
        return command != BATTERY && data.length >= 3
                && unsigned(data[1]) == 0xFF && unsigned(data[2]) == command;
    }

    static int battery(byte[] data) {
        requireLength(data, 3);
        int percent = unsigned(data[2]);
        if (percent > 100) {
            throw new IllegalArgumentException("Invalid battery percentage");
        }
        return percent;
    }

    static double temperature(byte[] data) {
        requireLength(data, 5);
        return ((unsigned(data[3]) << 8) | unsigned(data[4])) / 100.0;
    }

    static String textValue(byte[] data) {
        requireLength(data, 4);
        int size = unsigned(data[3]);
        if (size == 0 || size > 15) {
            throw new IllegalArgumentException("Invalid text length");
        }
        requireLength(data, 4 + size);
        try {
            String value = StandardCharsets.UTF_8.newDecoder()
                    .decode(ByteBuffer.wrap(data, 4, size)).toString().trim();
            if (value.isEmpty()) {
                throw new IllegalArgumentException("Empty text value");
            }
            return value;
        } catch (CharacterCodingException exception) {
            throw new IllegalArgumentException("Invalid text value", exception);
        }
    }

    static boolean shutdown(byte[] data) {
        requireLength(data, 4);
        if (data[3] != 0) {
            throw new IllegalStateException("Shutdown rejected");
        }
        return true;
    }

    private static int unsigned(byte value) {
        return value & 0xFF;
    }

    private static int unsigned24(byte[] data, int offset) {
        return (unsigned(data[offset]) << 16) | (unsigned(data[offset + 1]) << 8)
                | unsigned(data[offset + 2]);
    }

    private static void requireLength(byte[] data, int length) {
        if (data.length < length) {
            throw new IllegalArgumentException("Incomplete device response");
        }
    }

    static final class Capture {
        private final int recordCount;
        private final int[] samples;
        private final List<String> wavelengths;
        private int receivedRecords;

        Capture(List<String> wavelengths) {
            recordCount = wavelengths.size() / 2;
            samples = new int[wavelengths.size()];
            this.wavelengths = wavelengths;
        }

        String[] accept(byte[] data) {
            if (unsigned(data[1]) == SPECTRUM) {
                requireLength(data, 11);
                int recordIndex = unsigned(data[2]) - 1;
                if (recordIndex < 0 || recordIndex >= recordCount) {
                    throw new IllegalArgumentException("Unexpected capture channel");
                }
                int bit = 1 << recordIndex;
                if ((receivedRecords & bit) != 0) {
                    throw new IllegalArgumentException("Duplicate capture channel");
                }
                receivedRecords |= bit;
                // Bytes 8 to 10 map to the odd channel. Bytes 5 to 7 map to the even channel.
                int sampleIndex = recordIndex * 2;
                samples[sampleIndex] = unsigned24(data, 8);
                samples[sampleIndex + 1] = unsigned24(data, 5);
                return null;
            }

            requireLength(data, 4);
            switch (unsigned(data[3])) {
                case 0:
                    return null;
                case 1:
                    throw new IllegalStateException("Capture rejected");
                case 2:
                    return finish();
                default:
                    throw new IllegalArgumentException("Unknown capture status");
            }
        }

        private String[] finish() {
            int allRecords = (1 << recordCount) - 1;
            if (receivedRecords != allRecords) {
                throw new IllegalArgumentException("Capture data is incomplete");
            }
            StringBuilder values = new StringBuilder();
            StringBuilder bands = new StringBuilder();
            for (int index = 0; index < samples.length; index++) {
                if (index > 0) {
                    values.append(',');
                    bands.append(',');
                }
                values.append(samples[index]);
                bands.append(wavelengths.get(index));
            }
            return new String[]{values.toString(), bands.toString()};
        }
    }
}
