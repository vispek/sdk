#import "VispekDeviceClient.h"
#import "VispekPackets.h"

#import <CoreFoundation/CoreFoundation.h>
#import <dispatch/dispatch.h>
#import <math.h>

typedef NS_ENUM(NSInteger, VispekDeviceError) {
    VispekDeviceDisconnected = 1,
    VispekDeviceBusy,
    VispekDeviceWriteFailed,
    VispekDeviceTimeout,
    VispekDeviceInvalidResponse,
    VispekDeviceRejected,
    VispekDeviceUnknownModel,
    VispekDeviceMissingWavelengths,
    VispekDeviceUnavailable = 10
};

static NSError *VSError(VispekDeviceError code, NSString *message) {
    return [NSError errorWithDomain:@"VispekDevice" code:code
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

static CBUUID *VSService(void) { return [CBUUID UUIDWithString:@"6E400001-B5A3-F393-E0A9-E50E24DCCA9E"]; }
static CBUUID *VSRx(void) { return [CBUUID UUIDWithString:@"6E400002-B5A3-F393-E0A9-E50E24DCCA9E"]; }
static CBUUID *VSTx(void) { return [CBUUID UUIDWithString:@"6E400003-B5A3-F393-E0A9-E50E24DCCA9E"]; }

@interface VispekPendingRequest : NSObject {
@public
    VSCapture capture;
}
@property (nonatomic) uint8_t command;
@property (nonatomic, copy) VispekValueCompletion completion;
@property (nonatomic, copy) NSArray<NSString *> *wavelengths;
@property (nonatomic) BOOL writeAcknowledged;
@property (nonatomic, strong) id result;
@property (nonatomic, strong) NSError *responseError;
@end

@implementation VispekPendingRequest
@end

@interface VispekDeviceClient () <CBCentralManagerDelegate, CBPeripheralDelegate>
@property (nonatomic, readwrite, getter=isReady) BOOL ready;
@property (nonatomic, strong) CBCentralManager *central;
@property (nonatomic, strong) CBPeripheral *peripheral;
@property (nonatomic, strong) CBCharacteristic *rx;
@property (nonatomic, strong) CBCharacteristic *tx;
@property (nonatomic, strong) NSUUID *connectionTimeoutToken;
@property (nonatomic, copy, nullable) NSString *connectionStep;
@property (nonatomic, strong) VispekPendingRequest *pending;
@property (nonatomic, copy) NSDictionary *profiles;
@property (nonatomic) BOOL wantsScan;
@end

@implementation VispekDeviceClient

- (instancetype)initWithProfileBundle:(NSBundle *)bundle {
    self = [super init];
    if (self) {
        NSURL *url = [bundle URLForResource:@"wavelength_profiles" withExtension:@"json"];
        NSData *data = url ? [NSData dataWithContentsOfURL:url] : nil;
        id profiles = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        _profiles = [profiles isKindOfClass:[NSDictionary class]] ? profiles : @{};
        _central = [[CBCentralManager alloc] initWithDelegate:self queue:dispatch_get_main_queue()];
    }
    return self;
}

- (void)startScan {
    self.wantsScan = YES;
    if (self.central.state == CBManagerStatePoweredOn) {
        [self.central scanForPeripheralsWithServices:nil options:nil];
    } else if (self.central.state != CBManagerStateUnknown && self.central.state != CBManagerStateResetting) {
        [self endConnection:VSError(VispekDeviceUnavailable, @"Bluetooth unavailable")];
    }
}

- (void)stopScan {
    self.wantsScan = NO;
    if (self.central.isScanning) {
        [self.central stopScan];
    }
}

- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (central.state == CBManagerStatePoweredOn) {
        if (self.wantsScan) {
            [self startScan];
        }
        return;
    }
    if (central.state != CBManagerStateUnknown && (self.peripheral || self.wantsScan)) {
        [self endConnection:VSError(VispekDeviceUnavailable, @"Bluetooth unavailable")];
    }
}

- (void)centralManager:(CBCentralManager *)central didDiscoverPeripheral:(CBPeripheral *)peripheral
     advertisementData:(NSDictionary<NSString *, id> *)advertisementData RSSI:(NSNumber *)RSSI {
    if (self.wantsScan && self.onDiscovery) {
        self.onDiscovery(peripheral, advertisementData, RSSI);
    }
}

- (void)connect:(CBPeripheral *)peripheral advertisedName:(NSString *)name {
    [self connect:peripheral];
}

- (void)connect:(CBPeripheral *)peripheral {
    [self stopScan];
    if (self.peripheral) {
        [self disconnect];
    }
    if (self.central.state != CBManagerStatePoweredOn) {
        [self endConnection:VSError(VispekDeviceUnavailable, @"Bluetooth unavailable")];
        return;
    }
    if (peripheral.state == CBPeripheralStateDisconnecting) {
        [self endConnection:VSError(VispekDeviceDisconnected, @"Device is disconnecting. Try again.")];
        return;
    }
    self.peripheral = peripheral;
    [self startConnectionTimeout:@"Connection timed out"];
    if (![self reportConnectionStep:@"Bluetooth connection"]) {
        return;
    }
    NSDictionary *options = @{
        CBConnectPeripheralOptionNotifyOnConnectionKey: @YES,
        CBConnectPeripheralOptionNotifyOnDisconnectionKey: @YES,
        CBConnectPeripheralOptionNotifyOnNotificationKey: @YES
    };
    [self.central connectPeripheral:peripheral options:options];
}

- (void)startConnectionTimeout:(NSString *)message {
    NSUUID *attempt = [NSUUID UUID];
    self.connectionTimeoutToken = attempt;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (weakSelf.connectionTimeoutToken == attempt && !weakSelf.isReady) {
            [weakSelf endConnection:VSError(VispekDeviceTimeout, message)];
        }
    });
}

- (void)disconnect {
    [self endConnection:nil];
}

- (BOOL)reportConnectionStep:(NSString *)step {
    NSUUID *attempt = self.connectionTimeoutToken;
    if (!attempt) {
        return NO;
    }
    self.connectionStep = step;
    if (self.onConnectionStep) {
        self.onConnectionStep(step);
    }
    return self.connectionTimeoutToken == attempt;
}

- (void)endConnection:(NSError *)error {
    if (error && self.connectionStep) {
        NSMutableDictionary *details = [error.userInfo mutableCopy];
        details[NSLocalizedDescriptionKey] = [NSString stringWithFormat:@"%@ failed.\n%@",
                                             self.connectionStep, error.localizedDescription];
        error = [NSError errorWithDomain:error.domain code:error.code userInfo:details];
    }
    self.connectionStep = nil;
    [self stopScan];
    CBPeripheral *peripheral = self.peripheral;
    self.ready = NO;
    self.peripheral = nil;
    self.connectionTimeoutToken = nil;
    self.rx = nil;
    self.tx = nil;
    peripheral.delegate = nil;
    if (peripheral && peripheral.state != CBPeripheralStateDisconnected) {
        [self.central cancelPeripheralConnection:peripheral];
    }
    if (self.pending) {
        [self finish:nil error:error ?: VSError(VispekDeviceDisconnected, @"Device disconnected")];
    }
    if (self.onConnection) {
        self.onConnection(NO, error);
    }
}

- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)peripheral {
    if (peripheral == self.peripheral) {
        peripheral.delegate = self;
        [self startConnectionTimeout:@"Device setup timed out"];
        if ([self reportConnectionStep:@"Device service discovery"]) {
            [peripheral discoverServices:@[VSService()]];
        }
    }
}

- (void)centralManager:(CBCentralManager *)central didFailToConnectPeripheral:(CBPeripheral *)peripheral
                 error:(NSError *)error {
    if (peripheral == self.peripheral) {
        [self endConnection:error ?: VSError(VispekDeviceDisconnected, @"Connection failed")];
    }
}

- (void)centralManager:(CBCentralManager *)central didDisconnectPeripheral:(CBPeripheral *)peripheral
                 error:(NSError *)error {
    if (peripheral == self.peripheral) {
        [self endConnection:error ?: VSError(VispekDeviceDisconnected, @"The device disconnected.")];
    }
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverServices:(NSError *)error {
    if (peripheral != self.peripheral) {
        return;
    }
    if (!error) {
        for (CBService *service in peripheral.services) {
            if ([service.UUID isEqual:VSService()]) {
                if ([self reportConnectionStep:@"Device channel discovery"]) {
                    [peripheral discoverCharacteristics:@[VSRx(), VSTx()] forService:service];
                }
                return;
            }
        }
    }
    [self endConnection:error ?: VSError(VispekDeviceUnavailable, @"Device service unavailable")];
}

- (void)peripheral:(CBPeripheral *)peripheral didDiscoverCharacteristicsForService:(CBService *)service
             error:(NSError *)error {
    if (peripheral != self.peripheral) {
        return;
    }
    if (!error) {
        for (CBCharacteristic *characteristic in service.characteristics) {
            if ([characteristic.UUID isEqual:VSRx()]) {
                self.rx = characteristic;
            } else if ([characteristic.UUID isEqual:VSTx()]) {
                self.tx = characteristic;
            }
        }
        CBCharacteristicProperties write = CBCharacteristicPropertyWrite | CBCharacteristicPropertyWriteWithoutResponse;
        CBCharacteristicProperties notify = CBCharacteristicPropertyNotify | CBCharacteristicPropertyIndicate;
        if ((self.rx.properties & write) && (self.tx.properties & notify)) {
            if ([self reportConnectionStep:@"Response subscription"]) {
                [peripheral setNotifyValue:YES forCharacteristic:self.tx];
            }
            return;
        }
    }
    [self endConnection:error ?: VSError(VispekDeviceUnavailable, @"Device connection unavailable")];
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)characteristic
             error:(NSError *)error {
    if (peripheral != self.peripheral || characteristic != self.tx) {
        return;
    }
    if (error || !characteristic.isNotifying) {
        [self endConnection:error ?: VSError(VispekDeviceUnavailable, @"Device responses unavailable")];
        return;
    }
    if (self.isReady) {
        return;
    }

    self.connectionTimeoutToken = nil;
    self.connectionStep = nil;
    self.ready = YES;
    if (self.onConnection) {
        self.onConnection(YES, nil);
    }
}

- (NSError *)requestError {
    if (!self.isReady) {
        return VSError(VispekDeviceDisconnected, @"Connect to a device first");
    }
    return self.pending ? VSError(VispekDeviceBusy, @"Wait for the current request") : nil;
}

- (void)send:(uint8_t)command withoutUV:(BOOL)withoutUV wavelengths:(NSArray<NSString *> *)wavelengths
  completion:(VispekValueCompletion)completion {
    NSError *error = [self requestError];
    if (error) {
        completion(nil, error);
        return;
    }
    [self writeCommand:command withoutUV:withoutUV wavelengths:wavelengths completion:completion];
}

- (void)writeCommand:(uint8_t)command withoutUV:(BOOL)withoutUV wavelengths:(NSArray<NSString *> *)wavelengths
              completion:(VispekValueCompletion)completion {
    VispekPendingRequest *request = [VispekPendingRequest new];
    request.command = command;
    request.completion = completion;
    request.wavelengths = wavelengths;
    if (command == VSSpectrum) {
        request->capture.recordCount = (int)(wavelengths.count / 2);
    }
    self.pending = request;
    CBCharacteristicWriteType type = (self.rx.properties & CBCharacteristicPropertyWrite)
        ? CBCharacteristicWriteWithResponse : CBCharacteristicWriteWithoutResponse;
    request.writeAcknowledged = type == CBCharacteristicWriteWithoutResponse;

    uint8_t bytes[VSCommandSize];
    VSWriteCommand(bytes, command, withoutUV);
    [self.peripheral writeValue:[NSData dataWithBytes:bytes length:sizeof(bytes)] forCharacteristic:self.rx type:type];

    __weak typeof(self) weakSelf = self;
    __weak VispekPendingRequest *weakRequest = request;
    int64_t delay = (command == VSSpectrum ? 30 : 10) * NSEC_PER_SEC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
        VispekPendingRequest *active = weakRequest;
        if (active && weakSelf.pending == active) {
            [weakSelf endConnection:VSError(VispekDeviceTimeout, @"Device response timed out")];
        }
    });
}

- (void)peripheral:(CBPeripheral *)peripheral didWriteValueForCharacteristic:(CBCharacteristic *)characteristic
             error:(NSError *)error {
    if (peripheral != self.peripheral || characteristic != self.rx || !self.pending) {
        return;
    }
    if (error) {
        [self endConnection:error];
        return;
    }
    self.pending.writeAcknowledged = YES;
    [self completeIfReady];
}

- (void)peripheral:(CBPeripheral *)peripheral didUpdateValueForCharacteristic:(CBCharacteristic *)characteristic
             error:(NSError *)error {
    VispekPendingRequest *request = self.pending;
    if (peripheral != self.peripheral || characteristic != self.tx || !request || request.result || request.responseError) {
        return;
    }
    if (error) {
        [self endConnection:error];
        return;
    }

    NSData *data = characteristic.value;
    const uint8_t *bytes = data.bytes;
    size_t count = data.length;
    if (!VSMatchesCommand(bytes, count, request.command)) {
        return;
    }

    if (request.command == VSSpectrum) {
        VSCaptureState state = VSConsumeCapture(&request->capture, bytes, count);
        if (state == VSCapturePending) {
            return;
        }
        if (state == VSCaptureRejected) {
            request.responseError = VSError(VispekDeviceRejected, @"Capture rejected");
            [self completeIfReady];
            return;
        }
        if (state == VSCaptureComplete) {
            request.result = [self captureResult:request];
        }
    } else {
        request.result = [self valueForCommand:request.command bytes:bytes count:count];
    }

    if (request.result) {
        [self completeIfReady];
    } else {
        [self endConnection:VSError(VispekDeviceInvalidResponse, @"Invalid or incomplete device response")];
    }
}

- (id)valueForCommand:(uint8_t)command bytes:(const uint8_t *)bytes count:(size_t)count {
    switch (command) {
        case VSBattery:
            return count >= 3 && bytes[2] <= 100 ? @(bytes[2]) : nil;
        case VSTemperature:
            return count >= 5 ? @((((uint16_t)bytes[3] << 8) | bytes[4]) / 100.0) : nil;
        case VSShutdown:
            return count >= 4 && bytes[3] == 0 ? @YES : nil;
        default: {
            if (count < 4 || bytes[3] == 0 || bytes[3] > 15 || count < (size_t)(4 + bytes[3])) {
                return nil;
            }
            NSString *value = [[NSString alloc] initWithBytes:bytes + 4 length:bytes[3]
                                                    encoding:NSUTF8StringEncoding];
            NSMutableCharacterSet *padding = [[NSCharacterSet whitespaceAndNewlineCharacterSet] mutableCopy];
            [padding formUnionWithCharacterSet:[NSCharacterSet controlCharacterSet]];
            value = [value stringByTrimmingCharactersInSet:padding];
            return value.length ? value : nil;
        }
    }
}

- (NSArray<NSString *> *)captureResult:(VispekPendingRequest *)request {
    const VSCapture *capture = &request->capture;
    NSUInteger sampleCount = request.wavelengths.count;
    NSMutableArray<NSString *> *values = [NSMutableArray arrayWithCapacity:sampleCount];
    for (NSUInteger index = 0; index < sampleCount; index++) {
        [values addObject:[NSString stringWithFormat:@"%u", (unsigned int)capture->samples[index]]];
    }
    return @[[values componentsJoinedByString:@","], [request.wavelengths componentsJoinedByString:@","]];
}

- (void)completeIfReady {
    VispekPendingRequest *request = self.pending;
    if (request.writeAcknowledged && (request.result || request.responseError)) {
        [self finish:request.result error:request.responseError];
    }
}

- (void)finish:(id)result error:(NSError *)error {
    VispekValueCompletion completion = self.pending.completion;
    self.pending = nil;
    if (completion) {
        completion(result, error);
    }
}

- (void)send:(uint8_t)command completion:(VispekValueCompletion)completion {
    [self send:command withoutUV:NO wavelengths:nil completion:completion];
}

- (void)readBattery:(VispekValueCompletion)completion {
    [self send:VSBattery completion:completion];
}

- (void)readSerialNumber:(VispekValueCompletion)completion {
    [self send:VSSerial completion:completion];
}

- (void)readHardwareVersion:(VispekValueCompletion)completion {
    [self send:VSHardware completion:completion];
}

- (void)readSoftwareVersion:(VispekValueCompletion)completion {
    [self send:VSSoftware completion:completion];
}

- (void)readProductModel:(VispekValueCompletion)completion {
    [self send:VSProduct completion:completion];
}

- (void)readTemperature:(VispekValueCompletion)completion {
    [self send:VSTemperature completion:completion];
}

- (void)shutdown:(VispekValueCompletion)completion {
    [self send:VSShutdown completion:completion];
}

- (void)captureSpectrum:(VispekSpectrumCompletion)completion {
    [self captureWithUVDisabled:NO completion:completion];
}

- (void)captureSpectrumWithoutUV:(VispekSpectrumCompletion)completion {
    [self captureWithUVDisabled:YES completion:completion];
}

- (void)captureWithUVDisabled:(BOOL)withoutUV completion:(VispekSpectrumCompletion)completion {
    [self readProductModel:^(id model, NSError *readError) {
        if (readError) {
            completion(nil, nil, readError);
            return;
        }
        NSDictionary *models = self.profiles[@"productModels"];
        id mappedChip = [models isKindOfClass:[NSDictionary class]] ? models[model] : nil;
        if (![mappedChip isKindOfClass:[NSString class]] || [mappedChip length] == 0) {
            completion(nil, nil, VSError(VispekDeviceUnknownModel, @"Product model is not configured"));
            return;
        }
        NSArray<NSString *> *wavelengths = [self wavelengthsForChip:mappedChip];
        if (!wavelengths) {
            completion(nil, nil, VSError(VispekDeviceMissingWavelengths, @"Wavelength profile unavailable"));
            return;
        }
        [self send:VSSpectrum withoutUV:withoutUV wavelengths:wavelengths completion:^(id value, NSError *error) {
            if (error) {
                completion(nil, nil, error);
            } else {
                NSArray<NSString *> *result = value;
                completion(result[0], result[1], nil);
            }
        }];
    }];
}

- (NSArray<NSString *> *)wavelengthsForChip:(NSString *)chip {
    NSDictionary *chips = self.profiles[@"chips"];
    NSDictionary *profile = [chips isKindOfClass:[NSDictionary class]] ? chips[chip] : nil;
    if (![profile isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSNumber *flag = profile[@"placeholder"];
    if (![flag isKindOfClass:[NSNumber class]] ||
        CFGetTypeID((__bridge CFTypeRef)flag) != CFBooleanGetTypeID() || flag.boolValue) {
        return nil;
    }
    NSArray *items = profile[@"wavelengths"];
    if (![items isKindOfClass:[NSArray class]] ||
        items.count == 0 || items.count > VSMaxSampleRecords * 2 || items.count % 2 != 0) {
        return nil;
    }
    NSMutableArray<NSString *> *values = [NSMutableArray arrayWithCapacity:items.count];
    for (id item in items) {
        if (![item isKindOfClass:[NSNumber class]] ||
            CFGetTypeID((__bridge CFTypeRef)item) == CFBooleanGetTypeID()) {
            return nil;
        }
        double wavelength = [item doubleValue];
        if (!(wavelength > 0) || !isfinite(wavelength)) {
            return nil;
        }
        [values addObject:[item stringValue]];
    }
    return values;
}

@end
