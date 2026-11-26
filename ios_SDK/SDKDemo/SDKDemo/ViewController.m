#import "ViewController.h"
#import "VispekDeviceClient.h"

@interface VispekDevicePicker : UITableViewController
@property (nonatomic, copy) void (^onSelect)(CBPeripheral *peripheral);
@property (nonatomic, copy) void (^onCancel)(void);
- (void)addPeripheral:(CBPeripheral *)peripheral name:(NSString *)name;
@end

@implementation VispekDevicePicker {
    NSMutableArray<CBPeripheral *> *_peripherals;
    NSMutableDictionary<NSUUID *, NSString *> *_names;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _peripherals = [NSMutableArray array];
    _names = [NSMutableDictionary dictionary];
    self.title = @"Scanning for devices";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
}

- (void)addPeripheral:(CBPeripheral *)peripheral name:(NSString *)name {
    if (_names[peripheral.identifier]) {
        return;
    }
    _names[peripheral.identifier] = name.length ? name : peripheral.identifier.UUIDString;
    [_peripherals addObject:peripheral];
    self.title = @"Select a device";
    [self.tableView reloadData];
}

- (void)cancel {
    if (self.onCancel) {
        self.onCancel();
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return _peripherals.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const reuseIdentifier = @"VispekPeripheral";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseIdentifier];
    if (cell == nil) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseIdentifier];
    }
    CBPeripheral *peripheral = _peripherals[indexPath.row];
    cell.textLabel.text = _names[peripheral.identifier];
    cell.detailTextLabel.text = peripheral.identifier.UUIDString;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    CBPeripheral *peripheral = _peripherals[indexPath.row];
    if (self.onSelect) {
        self.onSelect(peripheral);
    }
}

@end

typedef NS_ENUM(NSInteger, VispekInfoField) {
    VispekInfoBattery,
    VispekInfoTemperature,
    VispekInfoSerial,
    VispekInfoHardware,
    VispekInfoSoftware,
    VispekInfoModel
};

@interface ViewController ()
@property (nonatomic, weak) UIButton *blueToothConnect;
@property (nonatomic, weak) UITextView *spectrumDataView;
@property (nonatomic, weak) UITextView *wavelengthsView;
@property (nonatomic, strong) VispekDeviceClient *device;
@property (nonatomic, strong) VispekDevicePicker *picker;
@property (nonatomic) BOOL connecting;
@property (nonatomic, copy) NSString *selectedDeviceName;
@property (nonatomic, weak) UILabel *connectionStatus;
@property (nonatomic, weak) UILabel *connectionDetail;
@property (nonatomic, weak) UILabel *spectrumStatus;
@property (nonatomic, weak) UIActivityIndicatorView *spectrumActivity;
@property (nonatomic, weak) UILabel *informationStatus;
@property (nonatomic, weak) UILabel *deviceControlStatus;
@property (nonatomic, weak) UIButton *shutdownButton;
@property (nonatomic, weak) UIStackView *shutdownConfirmation;
@property (nonatomic, copy) NSArray<UIButton *> *deviceActions;
@property (nonatomic, copy) NSArray<UILabel *> *informationValues;
@property (nonatomic, strong) NSUUID *commandToken;
@end

@implementation ViewController

- (UILabel *)labelWithStyle:(UIFontTextStyle)style secondary:(BOOL)secondary {
    UILabel *label = [[UILabel alloc] init];
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.numberOfLines = 0;
    if (@available(iOS 13.0, *)) {
        label.textColor = secondary ? UIColor.secondaryLabelColor : UIColor.labelColor;
    } else {
        label.textColor = secondary ? UIColor.darkGrayColor : UIColor.blackColor;
    }
    return label;
}

- (UIButton *)buttonWithTitle:(NSString *)title action:(SEL)action primary:(BOOL)primary {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    button.titleLabel.adjustsFontForContentSizeCategory = YES;
    button.titleLabel.numberOfLines = 0;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.contentEdgeInsets = UIEdgeInsetsMake(12, 14, 12, 14);
    button.layer.cornerRadius = 12;
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    if (primary) {
        button.backgroundColor = [UIColor colorWithRed:0.07 green:0.33 blue:0.55 alpha:1];
        [button setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    } else if (@available(iOS 13.0, *)) {
        button.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    } else {
        button.backgroundColor = UIColor.whiteColor;
    }
    return button;
}

- (UILabel *)addSection:(NSString *)title toStack:(UIStackView *)stack
               activity:(UIActivityIndicatorView *)activity {
    UILabel *heading = [self labelWithStyle:UIFontTextStyleTitle2 secondary:NO];
    heading.text = title;
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;
    [stack addArrangedSubview:heading];
    UILabel *status = [self labelWithStyle:UIFontTextStyleFootnote secondary:YES];
    if (activity) {
        UIStackView *feedback = [[UIStackView alloc] initWithArrangedSubviews:@[activity, status]];
        feedback.alignment = UIStackViewAlignmentCenter;
        feedback.spacing = 8;
        [stack addArrangedSubview:feedback];
    } else {
        [stack addArrangedSubview:status];
    }
    [stack setCustomSpacing:6 afterView:heading];
    return status;
}

- (UILabel *)addInformationRow:(NSString *)title field:(VispekInfoField)field toStack:(UIStackView *)stack
                       buttons:(NSMutableArray<UIButton *> *)buttons {
    UILabel *label = [self labelWithStyle:UIFontTextStyleSubheadline secondary:NO];
    label.text = title;
    UILabel *value = [self labelWithStyle:UIFontTextStyleFootnote secondary:YES];
    value.text = @"—";
    value.accessibilityLabel = title;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[label, value]];
    text.axis = UILayoutConstraintAxisVertical;
    text.spacing = 3;

    UIButton *read = [self buttonWithTitle:@"Read" action:@selector(readInformation:) primary:NO];
    read.tag = field;
    read.accessibilityLabel = [NSString stringWithFormat:@"Read %@", title.lowercaseString];
    [read setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [read setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[text, read]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 12;
    [stack addArrangedSubview:row];
    [buttons addObject:read];
    return value;
}

- (UITextView *)addResult:(NSString *)title toStack:(UIStackView *)stack {
    UILabel *label = [self labelWithStyle:UIFontTextStyleSubheadline secondary:YES];
    label.text = title;
    UITextView *result = [[UITextView alloc] init];
    result.accessibilityLabel = title;
    result.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    result.adjustsFontForContentSizeCategory = YES;
    result.editable = NO;
    result.scrollEnabled = NO;
    result.textContainer.lineBreakMode = NSLineBreakByCharWrapping;
    result.textContainerInset = UIEdgeInsetsMake(10, 10, 10, 10);
    result.layer.cornerRadius = 10;
    if (@available(iOS 13.0, *)) {
        result.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
        result.textColor = UIColor.labelColor;
    } else {
        result.backgroundColor = UIColor.whiteColor;
        result.textColor = UIColor.blackColor;
    }
    result.text = @"—";
    [result.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [stack addArrangedSubview:label];
    [stack addArrangedSubview:result];
    return result;
}

- (void)buildInterface {
    if (@available(iOS 13.0, *)) {
        self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    } else {
        self.view.backgroundColor = UIColor.groupTableViewBackgroundColor;
    }

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = YES;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 12;
    [scroll addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [stack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-40]
    ]];

    UILabel *brand = [self labelWithStyle:UIFontTextStyleCaption1 secondary:YES];
    brand.text = @"VISPEK";
    [stack addArrangedSubview:brand];

    UILabel *title = [self labelWithStyle:UIFontTextStyleLargeTitle secondary:NO];
    title.text = @"Spectrum Capture";
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    [stack addArrangedSubview:title];

    UILabel *status = [self labelWithStyle:UIFontTextStyleHeadline secondary:NO];
    status.text = @"Disconnected";
    [stack addArrangedSubview:status];
    self.connectionStatus = status;

    UILabel *detail = [self labelWithStyle:UIFontTextStyleFootnote secondary:YES];
    detail.text = @"Select your spectrometer to start.";
    [stack addArrangedSubview:detail];
    self.connectionDetail = detail;

    UIButton *connect = [self buttonWithTitle:@"Connect device" action:@selector(blueConnectedBtnClicked:) primary:YES];
    [stack addArrangedSubview:connect];
    [stack setCustomSpacing:24 afterView:connect];
    self.blueToothConnect = connect;

    NSMutableArray<UIButton *> *actions = [NSMutableArray array];

    UIActivityIndicatorView *activity;
    if (@available(iOS 13.0, *)) {
        activity = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    } else {
        activity = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    }
    activity.hidesWhenStopped = YES;
    activity.hidden = YES;
    activity.isAccessibilityElement = NO;
    [activity setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [activity setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    self.spectrumStatus = [self addSection:@"Spectrum" toStack:stack activity:activity];
    self.spectrumActivity = activity;
    self.spectrumStatus.text = @"Connect a device to start a scan.";
    UIButton *fullScan = [self buttonWithTitle:@"Full spectrum scan" action:@selector(fullSpectrumScan:) primary:NO];
    UIButton *withoutUV = [self buttonWithTitle:@"Scan without UV" action:@selector(scanWithoutUV:) primary:NO];
    [stack addArrangedSubview:fullScan];
    [stack addArrangedSubview:withoutUV];
    [actions addObjectsFromArray:@[fullScan, withoutUV]];
    self.spectrumDataView = [self addResult:@"Sample values" toStack:stack];
    self.wavelengthsView = [self addResult:@"Wavelengths (nm)" toStack:stack];
    [stack setCustomSpacing:24 afterView:self.wavelengthsView];

    self.informationStatus = [self addSection:@"Device information" toStack:stack activity:nil];
    self.informationStatus.text = @"The app reads these values after connection.";
    UIStackView *information = [[UIStackView alloc] init];
    information.axis = UILayoutConstraintAxisVertical;
    information.spacing = 6;
    [stack addArrangedSubview:information];

    NSArray<NSString *> *titles = @[@"Battery level", @"Temperature", @"Serial number",
                                   @"Hardware version", @"Software version", @"Product model"];
    NSMutableArray<UILabel *> *values = [NSMutableArray arrayWithCapacity:titles.count];
    for (NSInteger field = 0; field < (NSInteger)titles.count; field++) {
        [values addObject:[self addInformationRow:titles[field] field:field toStack:information buttons:actions]];
    }
    self.informationValues = values;
    [stack setCustomSpacing:24 afterView:information];

    self.deviceControlStatus = [self addSection:@"Device control" toStack:stack activity:nil];
    self.deviceControlStatus.text = @"Turn off the connected spectrometer.";
    UIButton *shutdown = [self buttonWithTitle:@"Shut down" action:@selector(showShutdownConfirmation:) primary:NO];
    [shutdown setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    [stack addArrangedSubview:shutdown];
    [actions addObject:shutdown];
    self.shutdownButton = shutdown;

    UIButton *confirm = [self buttonWithTitle:@"Confirm shutdown" action:@selector(shutdownDevice:) primary:NO];
    [confirm setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    UIButton *cancel = [self buttonWithTitle:@"Cancel" action:@selector(cancelShutdown:) primary:NO];
    UIStackView *confirmation = [[UIStackView alloc] initWithArrangedSubviews:@[confirm, cancel]];
    confirmation.axis = UILayoutConstraintAxisVertical;
    confirmation.spacing = 6;
    confirmation.hidden = YES;
    [stack addArrangedSubview:confirmation];
    self.shutdownConfirmation = confirmation;
    self.deviceActions = actions;
    [self setDeviceActionsEnabled:NO];
}

- (void)setDeviceActionsEnabled:(BOOL)enabled {
    for (UIButton *button in self.deviceActions) {
        button.enabled = enabled;
        button.alpha = enabled ? 1.0 : 0.75;
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self buildInterface];
    self.device = [[VispekDeviceClient alloc] initWithProfileBundle:[NSBundle mainBundle]];
    [self.blueToothConnect setTitle:@"Connect device" forState:UIControlStateNormal];

    __weak typeof(self) weakSelf = self;
    self.device.onDiscovery = ^(CBPeripheral *peripheral, NSDictionary *advertisementData, NSNumber *RSSI) {
        NSNumber *connectable = advertisementData[CBAdvertisementDataIsConnectable];
        if (connectable && !connectable.boolValue) {
            return;
        }
        NSString *name = advertisementData[CBAdvertisementDataLocalNameKey];
        if (![name isKindOfClass:[NSString class]] ||
            (![name hasPrefix:@"VSPK"] && ![name hasPrefix:@"VSNU"])) {
            return;
        }
        [weakSelf.picker addPeripheral:peripheral name:name];
    };
    self.device.onConnectionStep = ^(NSString *step) {
        ViewController *controller = weakSelf;
        controller.connectionDetail.text = [NSString stringWithFormat:@"%@ · %@", controller.selectedDeviceName, step];
    };
    self.device.onConnection = ^(BOOL ready, NSError *error) {
        [weakSelf connectionChanged:ready error:error];
    };
}

- (void)connectionChanged:(BOOL)ready error:(NSError *)error {
    self.connecting = NO;
    self.commandToken = nil;
    if (self.spectrumActivity.isAnimating) {
        [self.spectrumActivity stopAnimating];
        self.spectrumStatus.text = @"Scan stopped. Reconnect the device.";
    }
    [self cancelShutdown:nil];
    [self.blueToothConnect setTitle:ready ? @"Disconnect" : @"Connect device" forState:UIControlStateNormal];
    self.connectionStatus.text = ready ? @"Bluetooth ready" : (error ? @"Connection ended" : @"Disconnected");
    self.connectionDetail.text = ready ? self.selectedDeviceName
        : (error ? error.localizedDescription : @"Select your spectrometer to start.");

    if (ready) {
        self.spectrumStatus.text = @"Select a scan mode.";
        self.informationStatus.text = @"Reading device information…";
        NSUUID *token = [self beginCommand];
        [self readField:VispekInfoBattery automatic:YES token:token];
        return;
    }

    [self setDeviceActionsEnabled:NO];
    if (error && self.picker) {
        self.picker = nil;
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)blueConnectedBtnClicked:(UIButton *)sender {
    if (self.connecting || self.device.isReady) {
        [self.device disconnect];
        return;
    }

    VispekDevicePicker *picker = [[VispekDevicePicker alloc] initWithStyle:UITableViewStylePlain];
    self.picker = picker;
    __weak typeof(self) weakSelf = self;
    picker.onCancel = ^{
        [weakSelf.device stopScan];
        weakSelf.picker = nil;
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    };
    picker.onSelect = ^(CBPeripheral *peripheral) {
        [weakSelf.device stopScan];
        weakSelf.picker = nil;
        [weakSelf dismissViewControllerAnimated:YES completion:^{
            [weakSelf connectTo:peripheral];
        }];
    };

    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    navigation.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:navigation animated:YES completion:^{
        [self.device startScan];
    }];
}

- (void)connectTo:(CBPeripheral *)peripheral {
    self.connecting = YES;
    self.selectedDeviceName = peripheral.name.length ? peripheral.name : @"Selected spectrometer";
    self.connectionStatus.text = @"Connecting…";
    self.connectionDetail.text = self.selectedDeviceName;
    [self.blueToothConnect setTitle:@"Cancel connection" forState:UIControlStateNormal];
    self.spectrumStatus.text = @"Connect a device to start a scan.";
    self.spectrumDataView.text = @"—";
    self.wavelengthsView.text = @"—";
    self.deviceControlStatus.text = @"Turn off the connected spectrometer.";
    self.informationStatus.text = @"The app reads these values after connection.";
    for (UILabel *value in self.informationValues) {
        value.text = @"—";
    }
    [self.device connect:peripheral];
}

- (NSUUID *)beginCommand {
    if (!self.device.isReady || self.commandToken) {
        return nil;
    }
    [self cancelShutdown:nil];
    NSUUID *token = [NSUUID UUID];
    self.commandToken = token;
    [self setDeviceActionsEnabled:NO];
    return token;
}

- (void)endCommand:(NSUUID *)token {
    if (self.commandToken == token) {
        self.commandToken = nil;
        [self setDeviceActionsEnabled:self.device.isReady];
    }
}

- (void)readInformation:(UIButton *)sender {
    NSUUID *token = [self beginCommand];
    if (token) {
        self.informationStatus.text = @"Reading device information…";
        [self readField:sender.tag automatic:NO token:token];
    }
}

- (void)readField:(VispekInfoField)field automatic:(BOOL)automatic token:(NSUUID *)token {
    if (self.commandToken != token || !self.device.isReady) {
        return;
    }

    UILabel *label = self.informationValues[field];
    __weak typeof(self) weakSelf = self;
    VispekValueCompletion completion = ^(id value, NSError *error) {
        ViewController *controller = weakSelf;
        if (!controller || controller.commandToken != token) {
            return;
        }
        if (error) {
            label.text = @"Read failed";
            controller.informationStatus.text = error.localizedDescription;
        } else if (field == VispekInfoBattery) {
            label.text = [NSString stringWithFormat:@"%@%%", value];
        } else if (field == VispekInfoTemperature) {
            label.text = [NSString stringWithFormat:@"%.2f °C", [value doubleValue]];
        } else {
            label.text = [value description];
        }

        if (automatic && !error && field + 1 < (NSInteger)controller.informationValues.count) {
            [controller readField:field + 1 automatic:YES token:token];
            return;
        }
        if (!error) {
            controller.informationStatus.text = automatic ? @"Device information loaded." : @"Value updated.";
        }
        [controller endCommand:token];
    };

    switch (field) {
        case VispekInfoBattery: [self.device readBattery:completion]; break;
        case VispekInfoTemperature: [self.device readTemperature:completion]; break;
        case VispekInfoSerial: [self.device readSerialNumber:completion]; break;
        case VispekInfoHardware: [self.device readHardwareVersion:completion]; break;
        case VispekInfoSoftware: [self.device readSoftwareVersion:completion]; break;
        case VispekInfoModel: [self.device readProductModel:completion]; break;
    }
}

- (void)fullSpectrumScan:(UIButton *)sender {
    [self startScanWithoutUV:NO];
}

- (void)scanWithoutUV:(UIButton *)sender {
    [self startScanWithoutUV:YES];
}

- (void)startScanWithoutUV:(BOOL)withoutUV {
    NSUUID *token = [self beginCommand];
    if (!token) {
        return;
    }
    self.spectrumStatus.text = withoutUV ? @"Scanning without UV…" : @"Scanning full spectrum…";
    [self.spectrumActivity startAnimating];
    __weak typeof(self) weakSelf = self;
    VispekSpectrumCompletion completion = ^(NSString *data, NSString *wavelengths, NSError *error) {
        ViewController *controller = weakSelf;
        if (!controller || controller.commandToken != token) {
            return;
        }
        [controller.spectrumActivity stopAnimating];
        if (error) {
            controller.spectrumStatus.text = error.localizedDescription;
        } else {
            controller.spectrumStatus.text = withoutUV ? @"Scan without UV complete." : @"Full spectrum scan complete.";
            controller.spectrumDataView.text = data;
            controller.wavelengthsView.text = wavelengths;
        }
        [controller endCommand:token];
    };
    if (withoutUV) {
        [self.device captureSpectrumWithoutUV:completion];
    } else {
        [self.device captureSpectrum:completion];
    }
}

- (void)showShutdownConfirmation:(UIButton *)sender {
    self.shutdownButton.hidden = YES;
    self.shutdownConfirmation.hidden = NO;
    self.deviceControlStatus.text = @"Confirm to turn off the spectrometer.";
}

- (void)cancelShutdown:(UIButton *)sender {
    self.shutdownButton.hidden = NO;
    self.shutdownConfirmation.hidden = YES;
    if (sender) {
        self.deviceControlStatus.text = @"Turn off the connected spectrometer.";
    }
}

- (void)shutdownDevice:(UIButton *)sender {
    NSUUID *token = [self beginCommand];
    if (!token) {
        return;
    }
    self.deviceControlStatus.text = @"Sending shutdown command…";
    __weak typeof(self) weakSelf = self;
    [self.device shutdown:^(id value, NSError *error) {
        ViewController *controller = weakSelf;
        if (!controller || controller.commandToken != token) {
            return;
        }
        controller.deviceControlStatus.text = error ? error.localizedDescription : @"Device confirmed shutdown.";
        [controller endCommand:token];
    }];
}

@end
