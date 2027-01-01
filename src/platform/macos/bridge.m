// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <AppKit/AppKit.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#include <stdbool.h>
#include <stdint.h>
#include <time.h>

#if !__has_feature(objc_arc)
#error "bridge.m requires -fobjc-arc"
#endif

// Keep these codes in step with bridge.blood. The missing ones are in lid.m.
enum {
    EVENT_STARTED = 1,
    EVENT_TOGGLE_SELECTED = 2,
    EVENT_TIMER_FIRED = 3,
    EVENT_QUIT_SELECTED = 4,
    EVENT_ZEN_SELECTED = 5,
    EVENT_STANDARD_SELECTED = 6,
    EVENT_PERMISSION_DECLINED = 7,
    EVENT_BURST_TIMER_FIRED = 8,
    EVENT_INTERVAL_SELECTED = 9,
    EVENT_PAUSE_LOCKED_TOGGLED = 10,
    EVENT_PAUSE_BATTERY_TOGGLED = 11,
    EVENT_LID_TOGGLED = 12,
    EVENT_MENU_OPENED = 16,
    EVENT_CHARGE_LIMIT_SELECTED = 17,
    EVENT_QUIT_AFTER_SELECTED = 18,
    EVENT_QUIT_DATE_REQUESTED = 19,
    EVENT_QUIT_DATE_CHOSEN = 20,
    EVENT_ABOUT_SELECTED = 21,
    EVENT_HELP_SELECTED = 22,
    EVENT_UPDATES_SELECTED = 23,
};
enum { QUIT_AT_DATE = -1 };
enum { DELIVERED = 0, BUSY = 1, REJECTED = 2 };

// Implemented in pointer.m.
extern bool bloodshot_pointer_request_access(void);

// Implemented in bridge.blood.
extern int32_t bloodshot_on_event(uint64_t session, int32_t code, uint64_t value, uint64_t now_ms);

// Everything below is used on the main thread only. The session is 0 while the app isn't running.
static uint64_t current_session = 0;
static NSString *app_title = nil;
static NSStatusItem *status_item = nil;
static NSString *current_symbol = nil;
static NSMenuItem *status_line = nil;
static NSMenuItem *toggle_item = nil;
static NSMenuItem *lid_item = nil;
static NSMenuItem *zen_item = nil;
static NSMenuItem *standard_item = nil;
static NSMenuItem *interval_item = nil;
static NSMenu *interval_menu = nil;
static NSMenuItem *pause_locked_item = nil;
static NSMenuItem *pause_battery_item = nil;
static NSMenuItem *quit_after_item = nil;
static NSMenu *quit_after_menu = nil;
static NSTimer *timer = nil;
static NSTimer *burst_timer = nil;
static id<NSObject> activity = nil;
static NSAlert *permission_alert = nil;
static NSAlert *quit_date_alert = nil;
static NSDate *quit_date = nil;
static IOPMAssertionID power_assertion = kIOPMNullAssertionID;

static void deliver(int32_t code, uint64_t value) {
    if (current_session == 0) return;
    uint64_t now_ms = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / NSEC_PER_MSEC;
    int32_t result = bloodshot_on_event(current_session, code, value, now_ms);
    if (result == BUSY) {
        dispatch_async(dispatch_get_main_queue(), ^{ deliver(code, value); });
    } else if (result != DELIVERED) {
        NSLog(@"Bloodshot: event %d was rejected", code);
    }
}

static void deliver_event(int32_t code) {
    deliver(code, 0);
}

// Used by lid.m and updates.m.
bool bloodshot_app_running(void) {
    return current_session != 0;
}

void bloodshot_deliver_event(int32_t code) {
    deliver_event(code);
}

@interface BloodshotTarget : NSObject <NSApplicationDelegate, NSMenuDelegate>
@end

@implementation BloodshotTarget
// AppKit installs its own quit handler while launching, so replace it only afterwards.
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [[NSAppleEventManager sharedAppleEventManager] setEventHandler:self
                                                       andSelector:@selector(handleQuitEvent:withReply:)
                                                     forEventClass:kCoreEventClass
                                                        andEventID:kAEQuitApplication];
    deliver_event(EVENT_STARTED);
}

- (void)toggleSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_TOGGLE_SELECTED);
}

- (void)lidToggled:(id)sender {
    (void)sender;
    deliver_event(EVENT_LID_TOGGLED);
}

// No timer runs while the app is off, so the menu may be out of date.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    (void)menu;
    deliver_event(EVENT_MENU_OPENED);
}

- (void)zenSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_ZEN_SELECTED);
}

- (void)standardSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_STANDARD_SELECTED);
}

- (void)intervalSelected:(NSMenuItem *)sender {
    deliver(EVENT_INTERVAL_SELECTED, (uint64_t)sender.tag);
}

- (void)pauseLockedToggled:(id)sender {
    (void)sender;
    deliver_event(EVENT_PAUSE_LOCKED_TOGGLED);
}

- (void)pauseBatteryToggled:(id)sender {
    (void)sender;
    deliver_event(EVENT_PAUSE_BATTERY_TOGGLED);
}

- (void)chargeLimitSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_CHARGE_LIMIT_SELECTED);
}

- (void)aboutSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_ABOUT_SELECTED);
}

- (void)helpSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_HELP_SELECTED);
}

- (void)updatesSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_UPDATES_SELECTED);
}

- (void)quitAfterSelected:(NSMenuItem *)sender {
    if (sender.tag == QUIT_AT_DATE) {
        deliver_event(EVENT_QUIT_DATE_REQUESTED);
    } else {
        deliver(EVENT_QUIT_AFTER_SELECTED, (uint64_t)sender.tag);
    }
}

- (void)quitSelected:(id)sender {
    (void)sender;
    deliver_event(EVENT_QUIT_SELECTED);
}

// The default handler calls terminate:, which exits the process before Blood can clean up.
- (void)handleQuitEvent:(NSAppleEventDescriptor *)event
              withReply:(NSAppleEventDescriptor *)reply {
    (void)event;
    (void)reply;
    deliver_event(EVENT_QUIT_SELECTED);
}
@end

// The strings are UTF-8 literals from text.blood.
static NSString *text(const char *utf8) {
    NSString *string = [NSString stringWithUTF8String:utf8];
    return string != nil ? string : @"";
}

void bloodshot_interval_add(uint64_t seconds, const uint8_t *title, size_t title_len) {
    NSString *string = [[NSString alloc] initWithBytes:title length:title_len encoding:NSUTF8StringEncoding];
    if (string == nil) return;
    if (interval_menu == nil) interval_menu = [NSMenu new];
    NSMenuItem *item = [interval_menu addItemWithTitle:string action:@selector(intervalSelected:) keyEquivalent:@""];
    item.tag = (NSInteger)seconds;
}

void bloodshot_quit_choice_add(int64_t choice, const uint8_t *title, size_t title_len) {
    NSString *string = [[NSString alloc] initWithBytes:title length:title_len encoding:NSUTF8StringEncoding];
    if (string == nil) return;
    if (quit_after_menu == nil) quit_after_menu = [NSMenu new];
    NSMenuItem *item = [quit_after_menu addItemWithTitle:string action:nil keyEquivalent:@""];
    item.tag = (NSInteger)choice;
}

int32_t bloodshot_app_run(uint64_t session, const char *app_name, const char *toggle, const char *zen,
                          const char *standard, const char *pause_locked, const char *pause_battery,
                          const char *charge_limit, bool charge_limit_available, const char *about,
                          const char *updates, const char *help, const char *quit) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];

        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        NSStatusItem *item = [bar statusItemWithLength:NSVariableStatusItemLength];
        if (item.button == nil) {
            if (item != nil) [bar removeStatusItem:item];
            return 1;
        }

        BloodshotTarget *target = [BloodshotTarget new];
        NSMenu *menu = [NSMenu new];
        // An item without an action is shown as disabled.
        status_line = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        toggle_item = [menu addItemWithTitle:text(toggle) action:@selector(toggleSelected:) keyEquivalent:@""];
        toggle_item.target = target;
        lid_item = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        lid_item.target = target;
        [menu addItem:[NSMenuItem separatorItem]];
        zen_item = [menu addItemWithTitle:text(zen) action:@selector(zenSelected:) keyEquivalent:@""];
        zen_item.target = target;
        standard_item = [menu addItemWithTitle:text(standard)
                                        action:@selector(standardSelected:)
                                 keyEquivalent:@""];
        standard_item.target = target;
        interval_item = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        interval_item.submenu = interval_menu;
        for (NSMenuItem *choice in interval_menu.itemArray) choice.target = target;
        [menu addItem:[NSMenuItem separatorItem]];
        pause_locked_item = [menu addItemWithTitle:text(pause_locked)
                                            action:@selector(pauseLockedToggled:)
                                     keyEquivalent:@""];
        pause_locked_item.target = target;
        pause_battery_item = [menu addItemWithTitle:text(pause_battery)
                                             action:@selector(pauseBatteryToggled:)
                                      keyEquivalent:@""];
        pause_battery_item.target = target;
        NSMenuItem *charge_limit_item = [menu addItemWithTitle:text(charge_limit) action:nil keyEquivalent:@""];
        if (charge_limit_available) charge_limit_item.action = @selector(chargeLimitSelected:);
        charge_limit_item.target = target;
        [menu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *about_item = [menu addItemWithTitle:text(about)
                                                 action:@selector(aboutSelected:)
                                          keyEquivalent:@""];
        about_item.target = target;
        NSMenuItem *updates_item = [menu addItemWithTitle:text(updates) action:@selector(updatesSelected:) keyEquivalent:@""];
        updates_item.target = target;
        NSMenuItem *help_item = [menu addItemWithTitle:text(help) action:@selector(helpSelected:) keyEquivalent:@""];
        help_item.target = target;
        quit_after_item = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        quit_after_item.submenu = quit_after_menu;
        for (NSMenuItem *choice in quit_after_menu.itemArray) choice.target = target;
        NSMenuItem *quit_item = [menu addItemWithTitle:text(quit)
                                                action:@selector(quitSelected:)
                                         keyEquivalent:@"q"];
        quit_item.target = target;
        menu.delegate = target;
        item.menu = menu;

        app_title = text(app_name);
        status_item = item;
        app.delegate = target;
        current_session = session;
        [app run];
        current_session = 0;

        [[NSAppleEventManager sharedAppleEventManager] removeEventHandlerForEventClass:kCoreEventClass
                                                                            andEventID:kAEQuitApplication];
        app.delegate = nil;
        menu.delegate = nil;
        toggle_item.target = nil;
        lid_item.target = nil;
        zen_item.target = nil;
        standard_item.target = nil;
        for (NSMenuItem *choice in interval_menu.itemArray) choice.target = nil;
        pause_locked_item.target = nil;
        pause_battery_item.target = nil;
        charge_limit_item.target = nil;
        about_item.target = nil;
        updates_item.target = nil;
        help_item.target = nil;
        for (NSMenuItem *choice in quit_after_menu.itemArray) choice.target = nil;
        quit_item.target = nil;
        [bar removeStatusItem:item];
        status_item = nil;
        current_symbol = nil;
        status_line = nil;
        toggle_item = nil;
        lid_item = nil;
        zen_item = nil;
        standard_item = nil;
        interval_item = nil;
        interval_menu = nil;
        pause_locked_item = nil;
        pause_battery_item = nil;
        quit_after_item = nil;
        quit_after_menu = nil;
        app_title = nil;
        return 0;
    }
}

void bloodshot_app_stop(void) {
    if (current_session == 0) return;
    // An open menu runs its own event loop, which would hold back the stop until it closes.
    [status_item.menu cancelTrackingWithoutAnimation];
    // The same goes for the alert. Its loop is the one stopped now, so stop the app's afterwards.
    if (NSApp.modalWindow != nil) {
        [NSApp abortModal];
        dispatch_async(dispatch_get_main_queue(), ^{ bloodshot_app_stop(); });
        return;
    }
    [NSApp stop:nil];
    // stop: only takes effect after the next event, so post one.
    NSEvent *wake = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                       location:NSZeroPoint
                                  modifierFlags:0
                                      timestamp:0
                                   windowNumber:0
                                        context:nil
                                        subtype:0
                                          data1:0
                                          data2:0];
    [NSApp postEvent:wake atStart:YES];
}

void bloodshot_tray_update(bool enabled, bool standard, bool pause_locked, bool pause_battery,
                           uint64_t interval_seconds, const uint8_t *interval, size_t interval_len,
                           const char *symbol_name, const uint8_t *status, size_t status_len,
                           const uint8_t *lid, size_t lid_len, bool lid_checked, bool lid_available,
                           const uint8_t *quit, size_t quit_len, int64_t quit_choice, bool quit_available) {
    if (current_session == 0) return;
    NSString *line = [[NSString alloc] initWithBytes:status length:status_len encoding:NSUTF8StringEncoding];
    NSString *interval_title = [[NSString alloc] initWithBytes:interval
                                                        length:interval_len
                                                      encoding:NSUTF8StringEncoding];
    NSString *lid_title = [[NSString alloc] initWithBytes:lid length:lid_len encoding:NSUTF8StringEncoding];
    NSString *quit_title = [[NSString alloc] initWithBytes:quit length:quit_len encoding:NSUTF8StringEncoding];
    if (line == nil || interval_title == nil || lid_title == nil || quit_title == nil) return;

    status_line.title = line;
    toggle_item.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;
    lid_item.title = lid_title;
    lid_item.state = lid_checked ? NSControlStateValueOn : NSControlStateValueOff;
    lid_item.action = lid_available ? @selector(lidToggled:) : nil;
    zen_item.state = standard ? NSControlStateValueOff : NSControlStateValueOn;
    standard_item.state = standard ? NSControlStateValueOn : NSControlStateValueOff;
    pause_locked_item.state = pause_locked ? NSControlStateValueOn : NSControlStateValueOff;
    pause_battery_item.state = pause_battery ? NSControlStateValueOn : NSControlStateValueOff;
    interval_item.title = interval_title;
    for (NSMenuItem *choice in interval_menu.itemArray) {
        bool chosen = (uint64_t)choice.tag == interval_seconds;
        choice.state = chosen ? NSControlStateValueOn : NSControlStateValueOff;
    }
    quit_after_item.title = quit_title;
    for (NSMenuItem *choice in quit_after_menu.itemArray) {
        bool chosen = choice.tag == quit_choice;
        choice.state = chosen ? NSControlStateValueOn : NSControlStateValueOff;
        choice.action = quit_available ? @selector(quitAfterSelected:) : nil;
    }

    NSStatusBarButton *button = status_item.button;
    NSString *label = [NSString stringWithFormat:@"%@: %@", app_title, line];
    button.toolTip = label;
    button.accessibilityLabel = label;

    // macOS redraws the icon every time it is set, so set it only when it changes.
    NSString *symbol = text(symbol_name);
    if ([symbol isEqualToString:current_symbol]) return;
    current_symbol = symbol;
    NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    button.image = icon;
    button.title = icon == nil ? app_title : @"";
}

void bloodshot_timer_start(void) {
    if (current_session == 0 || timer != nil) return;
    // Without this, App Nap may delay the timers. The computer may still sleep.
    activity = [[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                              reason:app_title];
    timer = [NSTimer timerWithTimeInterval:1.0
                                   repeats:YES
                                     block:^(NSTimer *fired) {
                                         (void)fired;
                                         deliver_event(EVENT_TIMER_FIRED);
                                     }];
    // The common modes include menu tracking, so the timer keeps firing while the menu is open.
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}

void bloodshot_timer_stop(void) {
    [timer invalidate];
    timer = nil;
    if (activity != nil) [[NSProcessInfo processInfo] endActivity:activity];
    activity = nil;
}

void bloodshot_burst_timer_start(void) {
    if (current_session == 0 || burst_timer != nil) return;
    burst_timer = [NSTimer timerWithTimeInterval:0.02
                                         repeats:YES
                                           block:^(NSTimer *fired) {
                                               (void)fired;
                                               deliver_event(EVENT_BURST_TIMER_FIRED);
                                           }];
    [[NSRunLoop mainRunLoop] addTimer:burst_timer forMode:NSRunLoopCommonModes];
}

void bloodshot_burst_timer_stop(void) {
    [burst_timer invalidate];
    burst_timer = nil;
}

// Queued, so that the event that asked for it finishes before the alert runs its own event loop.
void bloodshot_permission_explain(const char *title, const char *message, const char *proceed,
                                  const char *decline) {
    if (current_session == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (current_session == 0 || permission_alert != nil) return;
        permission_alert = [NSAlert new];
        permission_alert.messageText = text(title);
        permission_alert.informativeText = text(message);
        [permission_alert addButtonWithTitle:text(proceed)];
        [permission_alert addButtonWithTitle:text(decline)];
        [NSApp activate];
        NSModalResponse response = [permission_alert runModal];
        permission_alert = nil;
        if (response == NSAlertFirstButtonReturn) {
            bloodshot_pointer_request_access();
        } else if (response == NSAlertSecondButtonReturn) {
            deliver_event(EVENT_PERMISSION_DECLINED);
        }
    });
}

void bloodshot_about_show(const char *credits) {
    if (current_session == 0) return;
    NSString *string = text(credits);
    NSMutableParagraphStyle *centered = [NSMutableParagraphStyle new];
    centered.alignment = NSTextAlignmentCenter;
    NSMutableAttributedString *styled = [[NSMutableAttributedString alloc]
        initWithString:string
            attributes:@{
                NSFontAttributeName : [NSFont systemFontOfSize:NSFont.smallSystemFontSize],
                NSForegroundColorAttributeName : NSColor.labelColor,
                NSParagraphStyleAttributeName : centered,
            }];
    NSDataDetector *links = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil];
    for (NSTextCheckingResult *link in [links matchesInString:string options:0 range:NSMakeRange(0, string.length)]) {
        [styled addAttribute:NSLinkAttributeName value:link.URL range:link.range];
    }
    [NSApp activate];
    // The empty build number leaves only the version, because both are the same.
    [NSApp orderFrontStandardAboutPanelWithOptions:@{
        NSAboutPanelOptionCredits : styled,
        NSAboutPanelOptionVersion : @"",
    }];
}

void bloodshot_help_open(void) {
    if (current_session == 0) return;
    NSURL *page = [[NSBundle mainBundle] URLForResource:@"help" withExtension:@"html"];
    if (page == nil || ![[NSWorkspace sharedWorkspace] openURL:page]) NSLog(@"Bloodshot: could not open the help");
}

void bloodshot_battery_settings_open(void) {
    if (current_session == 0) return;
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.Battery-Settings.extension"];
    if (![[NSWorkspace sharedWorkspace] openURL:url]) NSLog(@"Bloodshot: could not open the Battery settings");
}

static NSDate *whole_minute(NSDate *date) {
    return [NSDate dateWithTimeIntervalSinceReferenceDate:floor(date.timeIntervalSinceReferenceDate / 60) * 60];
}

// Queued for the same reason as the permission alert.
void bloodshot_quit_date_ask(const char *title, const char *message, const char *confirm, const char *cancel,
                             uint64_t max_minutes) {
    if (current_session == 0) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (current_session == 0 || quit_date_alert != nil) return;
        NSDatePicker *picker = [NSDatePicker new];
        picker.datePickerStyle = NSDatePickerStyleTextFieldAndStepper;
        picker.datePickerElements = NSDatePickerElementFlagYearMonthDay | NSDatePickerElementFlagHourMinute;
        picker.presentsCalendarOverlay = YES;
        picker.accessibilityLabel = text(title);
        // The last choice, if it is still ahead, or an hour from now.
        NSDate *start = quit_date.timeIntervalSinceNow > 0 ? quit_date : [NSDate dateWithTimeIntervalSinceNow:3600];
        picker.dateValue = whole_minute(start);
        [picker sizeToFit];

        quit_date_alert = [NSAlert new];
        quit_date_alert.messageText = text(title);
        quit_date_alert.informativeText = text(message);
        [quit_date_alert addButtonWithTitle:text(confirm)];
        [quit_date_alert addButtonWithTitle:text(cancel)];
        quit_date_alert.accessoryView = picker;
        quit_date_alert.window.initialFirstResponder = picker;
        [NSApp activate];

        NSModalResponse response;
        NSTimeInterval seconds;
        do {
            picker.minDate = [whole_minute([NSDate date]) dateByAddingTimeInterval:60];
            picker.maxDate = whole_minute([NSDate dateWithTimeIntervalSinceNow:(NSTimeInterval)max_minutes * 60]);
            response = [quit_date_alert runModal];
            seconds = whole_minute(picker.dateValue).timeIntervalSinceNow;
            // The chosen minute may pass while the dialog is open. Then it asks again.
        } while (response == NSAlertFirstButtonReturn && seconds <= 0);
        if (response == NSAlertFirstButtonReturn) {
            quit_date = whole_minute(picker.dateValue);
            deliver(EVENT_QUIT_DATE_CHOSEN, (uint64_t)ceil(seconds * 1000));
        }
        quit_date_alert = nil;
    });
}

int32_t bloodshot_power_acquire(const char *reason) {
    if (current_session == 0) return 1;
    if (power_assertion != kIOPMNullAssertionID) return 0;
    NSString *name = [NSString stringWithUTF8String:reason];
    if (name == nil) return 1;
    IOReturn result = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep,
                                                  kIOPMAssertionLevelOn,
                                                  (__bridge CFStringRef)name,
                                                  &power_assertion);
    if (result == kIOReturnSuccess) return 0;
    power_assertion = kIOPMNullAssertionID;
    return 1;
}

void bloodshot_power_release(void) {
    if (power_assertion == kIOPMNullAssertionID) return;
    IOReturn result = IOPMAssertionRelease(power_assertion);
    if (result != kIOReturnSuccess) NSLog(@"Bloodshot: releasing the power request failed (0x%x)", result);
    power_assertion = kIOPMNullAssertionID;
}
