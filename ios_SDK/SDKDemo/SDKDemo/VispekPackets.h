#ifndef VispekPackets_h
#define VispekPackets_h

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

enum {
    VSBattery = 0x01,
    VSSpectrum = 0x11,
    VSShutdown = 0x13,
    VSSerial = 0x15,
    VSHardware = 0x16,
    VSSoftware = 0x17,
    VSProduct = 0x22,
    VSTemperature = 0x23,
    VSFullScan = 0x17,
    VSMaxSampleRecords = 22,
    VSCommandSize = 20
};

typedef struct {
    int recordCount;
    uint32_t receivedRecords;
    uint32_t samples[VSMaxSampleRecords * 2];
} VSCapture;

typedef enum {
    VSCapturePending,
    VSCaptureComplete,
    VSCaptureInvalid,
    VSCaptureRejected
} VSCaptureState;

static inline void VSWriteCommand(uint8_t bytes[VSCommandSize], uint8_t command,
                                   bool withoutUV) {
    memset(bytes, 0, VSCommandSize);
    bytes[0] = 0x3D;
    bytes[1] = command;
    if (command == VSSpectrum) {
        bytes[2] = VSFullScan;
        bytes[3] = 3;
        bytes[4] = 0xFF;
        bytes[5] = withoutUV ? 0x04 : 0x01;
    }
    uint8_t crc = 0;
    for (size_t index = 0; index < VSCommandSize - 1; index++) {
        crc ^= bytes[index];
        for (int bit = 0; bit < 8; bit++) {
            crc = (uint8_t)((crc << 1) ^ ((crc & 0x80) ? 0x07 : 0));
        }
    }
    bytes[VSCommandSize - 1] = crc;
}

static inline bool VSMatchesCommand(const uint8_t *bytes, size_t size, uint8_t command) {
    if (size < 2 || bytes[0] != 0x5A) {
        return false;
    }
    if ((command == VSBattery || command == VSSpectrum) && bytes[1] == command) {
        return true;
    }
    return command != VSBattery && size >= 3 && bytes[1] == 0xFF && bytes[2] == command;
}

static inline uint32_t VSReadSample(const uint8_t *bytes) {
    return ((uint32_t)bytes[0] << 16) | ((uint32_t)bytes[1] << 8) | bytes[2];
}

static inline VSCaptureState VSConsumeCapture(VSCapture *capture, const uint8_t *bytes, size_t size) {
    if (!VSMatchesCommand(bytes, size, VSSpectrum)) {
        return VSCapturePending;
    }
    if (bytes[1] == VSSpectrum) {
        if (size < 11 || bytes[2] == 0 || bytes[2] > capture->recordCount) {
            return VSCaptureInvalid;
        }
        int recordIndex = bytes[2] - 1;
        uint32_t bit = UINT32_C(1) << recordIndex;
        if ((capture->receivedRecords & bit) != 0) {
            return VSCaptureInvalid;
        }
        capture->receivedRecords |= bit;
        // Bytes 8 to 10 map to the odd channel. Bytes 5 to 7 map to the even channel.
        int sampleIndex = recordIndex * 2;
        capture->samples[sampleIndex] = VSReadSample(bytes + 8);
        capture->samples[sampleIndex + 1] = VSReadSample(bytes + 5);
        return VSCapturePending;
    }
    if (size < 4) {
        return VSCaptureInvalid;
    }
    switch (bytes[3]) {
        case 0:
            return VSCapturePending;
        case 1:
            return VSCaptureRejected;
        case 2: {
            uint32_t allRecords = (UINT32_C(1) << capture->recordCount) - 1;
            return capture->receivedRecords == allRecords ? VSCaptureComplete : VSCaptureInvalid;
        }
        default:
            return VSCaptureInvalid;
    }
}

#endif
