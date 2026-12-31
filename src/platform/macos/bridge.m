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

// Keep these codes in step with bridge.blood.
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
};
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
static NSMenuItem *zen_item = nil;
static NSMenuItem *standard_item = nil;
static NSMenuItem *interval_item = nil;
static NSMenu *interval_menu = nil;
static NSTimer *timer = nil;
static NSTimer *burst_timer = nil;
static id<NSObject> activity = nil;
static NSAlert *permission_alert = nil;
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

@interface BloodshotTarget : NSObject <NSApplicationDelegate>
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

int32_t bloodshot_app_run(uint64_t session, const char *app_name, const char *toggle, const char *zen,
                          const char *standard, const char *quit) {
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
        NSMenuItem *quit_item = [menu addItemWithTitle:text(quit)
                                                action:@selector(quitSelected:)
                                         keyEquivalent:@"q"];
        quit_item.target = target;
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
        toggle_item.target = nil;
        zen_item.target = nil;
        standard_item.target = nil;
        for (NSMenuItem *choice in interval_menu.itemArray) choice.target = nil;
        quit_item.target = nil;
        [bar removeStatusItem:item];
        status_item = nil;
        current_symbol = nil;
        status_line = nil;
        toggle_item = nil;
        zen_item = nil;
        standard_item = nil;
        interval_item = nil;
        interval_menu = nil;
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

void bloodshot_tray_update(bool enabled, bool standard, uint64_t interval_seconds, const uint8_t *interval,
                           size_t interval_len, const uint8_t *status, size_t status_len) {
    if (current_session == 0) return;
    NSString *line = [[NSString alloc] initWithBytes:status length:status_len encoding:NSUTF8StringEncoding];
    NSString *interval_title = [[NSString alloc] initWithBytes:interval
                                                        length:interval_len
                                                      encoding:NSUTF8StringEncoding];
    if (line == nil || interval_title == nil) return;

    status_line.title = line;
    toggle_item.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;
    zen_item.state = standard ? NSControlStateValueOff : NSControlStateValueOn;
    standard_item.state = standard ? NSControlStateValueOn : NSControlStateValueOff;
    interval_item.title = interval_title;
    for (NSMenuItem *choice in interval_menu.itemArray) {
        bool chosen = (uint64_t)choice.tag == interval_seconds;
        choice.state = chosen ? NSControlStateValueOn : NSControlStateValueOff;
    }

    NSStatusBarButton *button = status_item.button;
    NSString *label = [NSString stringWithFormat:@"%@: %@", app_title, line];
    button.toolTip = label;
    button.accessibilityLabel = label;

    // macOS redraws the icon every time it is set, so set it only when it changes.
    NSString *symbol = enabled ? @"eye" : @"eye.slash";
    if ([symbol isEqualToString:current_symbol]) return;
    current_symbol = symbol;
    NSImage *icon = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    button.image = icon;
    button.title = icon == nil ? app_title : @"";
}

void bloodshot_timer_start(void) {
    if (current_session == 0 || timer != nil) return;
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
}

void bloodshot_burst_timer_start(void) {
    if (current_session == 0 || burst_timer != nil) return;
    burst_timer = [NSTimer timerWithTimeInterval:0.01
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

int32_t bloodshot_power_acquire(const char *reason) {
    if (current_session == 0) return 1;
    if (power_assertion != kIOPMNullAssertionID) return 0;
    NSString *name = [NSString stringWithUTF8String:reason];
    if (name == nil) return 1;
    IOReturn result = IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep,
                                                  kIOPMAssertionLevelOn,
                                                  (__bridge CFStringRef)name,
                                                  &power_assertion);
    if (result == kIOReturnSuccess) {
        // Without this, App Nap may delay the timers.
        activity = [[NSProcessInfo processInfo]
            beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                              reason:name];
        return 0;
    }
    power_assertion = kIOPMNullAssertionID;
    return 1;
}

void bloodshot_power_release(void) {
    if (power_assertion == kIOPMNullAssertionID) return;
    if (activity != nil) [[NSProcessInfo processInfo] endActivity:activity];
    activity = nil;
    IOReturn result = IOPMAssertionRelease(power_assertion);
    if (result != kIOReturnSuccess) NSLog(@"Bloodshot: releasing the power request failed (0x%x)", result);
    power_assertion = kIOPMNullAssertionID;
}
