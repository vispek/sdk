#import <CoreBluetooth/CoreBluetooth.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^VispekValueCompletion)(id _Nullable value, NSError * _Nullable error);
/** Comma-separated samples and wavelengths paired by position in channel order.
 * Wavelengths are in nanometers (nm).
 */
typedef void (^VispekSpectrumCompletion)(NSString * _Nullable spectrumData,
                                        NSString * _Nullable wavelengths,
                                        NSError * _Nullable error);

/** Call the client on the main thread. */
@interface VispekDeviceClient : NSObject

@property (nonatomic, readonly, getter=isReady) BOOL ready;
@property (nonatomic, copy, nullable) void (^onDiscovery)(CBPeripheral *peripheral,
                                                        NSDictionary *advertisementData,
                                                        NSNumber *RSSI);
/** Reports each stage before the ready callback. Call disconnect to cancel the current attempt. */
@property (nonatomic, copy, nullable) void (^onConnectionStep)(NSString *step);
@property (nonatomic, copy, nullable) void (^onConnection)(BOOL ready, NSError * _Nullable error);

- (instancetype)initWithProfileBundle:(NSBundle *)bundle NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
- (void)startScan;
- (void)stopScan;
- (void)connect:(CBPeripheral *)peripheral;
/** Use connect: for new integrations. */
- (void)connect:(CBPeripheral *)peripheral advertisedName:(nullable NSString *)name;
- (void)disconnect;

- (void)readBattery:(VispekValueCompletion)completion;
- (void)readSerialNumber:(VispekValueCompletion)completion;
- (void)readHardwareVersion:(VispekValueCompletion)completion;
- (void)readSoftwareVersion:(VispekValueCompletion)completion;
- (void)readProductModel:(VispekValueCompletion)completion;
- (void)readTemperature:(VispekValueCompletion)completion;
- (void)shutdown:(VispekValueCompletion)completion;

- (void)captureSpectrum:(VispekSpectrumCompletion)completion;
- (void)captureSpectrumWithoutUV:(VispekSpectrumCompletion)completion;

@end

NS_ASSUME_NONNULL_END
