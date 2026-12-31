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
enum { EVENT_STARTED = 1, EVENT_TOGGLE_SELECTED = 2, EVENT_TIMER_FIRED = 3, EVENT_QUIT_SELECTED = 4 };
enum { DELIVERED = 0, BUSY = 1, REJECTED = 2 };

// Implemented in bridge.blood.
extern int32_t bloodshot_on_event(uint64_t session, int32_t code, uint64_t now_ms);

// Everything below is used on the main thread only. The session is 0 while the app isn't running.
static uint64_t current_session = 0;
static NSString *app_title = nil;
static NSStatusItem *status_item = nil;
static NSMenuItem *status_line = nil;
static NSMenuItem *toggle_item = nil;
static NSTimer *timer = nil;
static IOPMAssertionID power_assertion = kIOPMNullAssertionID;

static void deliver(int32_t code) {
    if (current_session == 0) return;
    uint64_t now_ms = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / NSEC_PER_MSEC;
    int32_t result = bloodshot_on_event(current_session, code, now_ms);
    if (result == BUSY) {
        dispatch_async(dispatch_get_main_queue(), ^{ deliver(code); });
    } else if (result != DELIVERED) {
        NSLog(@"Bloodshot: event %d was rejected", code);
    }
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
    deliver(EVENT_STARTED);
}

- (void)toggleSelected:(id)sender {
    (void)sender;
    deliver(EVENT_TOGGLE_SELECTED);
}

- (void)quitSelected:(id)sender {
    (void)sender;
    deliver(EVENT_QUIT_SELECTED);
}

// The default handler calls terminate:, which exits the process before Blood can clean up.
- (void)handleQuitEvent:(NSAppleEventDescriptor *)event
              withReply:(NSAppleEventDescriptor *)reply {
    (void)event;
    (void)reply;
    deliver(EVENT_QUIT_SELECTED);
}
@end

int32_t bloodshot_app_run(uint64_t session, const char *app_name, const char *toggle_title,
                          const char *quit_title) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];

        NSString *name = [NSString stringWithUTF8String:app_name];
        NSString *toggle = [NSString stringWithUTF8String:toggle_title];
        NSString *quit = [NSString stringWithUTF8String:quit_title];
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        NSStatusItem *item = [bar statusItemWithLength:NSVariableStatusItemLength];
        if (name == nil || toggle == nil || quit == nil || item.button == nil) {
            if (item != nil) [bar removeStatusItem:item];
            return 1;
        }

        BloodshotTarget *target = [BloodshotTarget new];
        NSMenu *menu = [NSMenu new];
        // An item without an action is shown as disabled.
        status_line = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        toggle_item = [menu addItemWithTitle:toggle action:@selector(toggleSelected:) keyEquivalent:@""];
        toggle_item.target = target;
        [menu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *quit_item = [menu addItemWithTitle:quit
                                                action:@selector(quitSelected:)
                                         keyEquivalent:@"q"];
        quit_item.target = target;
        item.menu = menu;

        app_title = name;
        status_item = item;
        app.delegate = target;
        current_session = session;
        [app run];
        current_session = 0;

        [[NSAppleEventManager sharedAppleEventManager] removeEventHandlerForEventClass:kCoreEventClass
                                                                            andEventID:kAEQuitApplication];
        app.delegate = nil;
        toggle_item.target = nil;
        quit_item.target = nil;
        [bar removeStatusItem:item];
        status_item = nil;
        status_line = nil;
        toggle_item = nil;
        app_title = nil;
        return 0;
    }
}

void bloodshot_app_stop(void) {
    if (current_session == 0) return;
    // An open menu runs its own event loop, which would hold back the stop until it closes.
    [status_item.menu cancelTrackingWithoutAnimation];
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

void bloodshot_tray_update(bool enabled, const uint8_t *status, size_t status_len) {
    if (current_session == 0) return;
    NSString *text = [[NSString alloc] initWithBytes:status length:status_len encoding:NSUTF8StringEncoding];
    if (text == nil) return;

    status_line.title = text;
    toggle_item.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;

    NSStatusBarButton *button = status_item.button;
    NSString *label = [NSString stringWithFormat:@"%@: %@", app_title, text];
    NSImage *icon = [NSImage imageWithSystemSymbolName:enabled ? @"eye" : @"eye.slash"
                              accessibilityDescription:label];
    button.image = icon;
    button.title = icon == nil ? app_title : @"";
    button.toolTip = label;
}

void bloodshot_timer_start(void) {
    if (current_session == 0 || timer != nil) return;
    timer = [NSTimer timerWithTimeInterval:1.0
                                   repeats:YES
                                     block:^(NSTimer *fired) {
                                         (void)fired;
                                         deliver(EVENT_TIMER_FIRED);
                                     }];
    // The common modes include menu tracking, so the timer keeps firing while the menu is open.
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}

void bloodshot_timer_stop(void) {
    [timer invalidate];
    timer = nil;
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
