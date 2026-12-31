// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <AppKit/AppKit.h>
#include <stdint.h>

#if !__has_feature(objc_arc)
#error "bridge.m requires -fobjc-arc"
#endif

// Keep these codes in step with bridge.blood.
enum { EVENT_QUIT_SELECTED = 1 };
enum { DELIVERED = 0, BUSY = 1, REJECTED = 2 };

// Implemented in bridge.blood.
extern int32_t bloodshot_on_event(uint64_t session, int32_t code);

// The session handle, or 0 while the app isn't running. Main thread only.
static uint64_t current_session = 0;

static void deliver(int32_t code) {
    if (current_session == 0) return;
    int32_t result = bloodshot_on_event(current_session, code);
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

int32_t bloodshot_app_run(uint64_t session, const char *app_name, const char *quit_title) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];

        NSString *name = [NSString stringWithUTF8String:app_name];
        NSString *quit = [NSString stringWithUTF8String:quit_title];
        NSStatusBar *bar = [NSStatusBar systemStatusBar];
        NSStatusItem *item = [bar statusItemWithLength:NSVariableStatusItemLength];
        if (name == nil || quit == nil || item.button == nil) {
            if (item != nil) [bar removeStatusItem:item];
            return 1;
        }

        NSImage *icon = [NSImage imageWithSystemSymbolName:@"eye" accessibilityDescription:name];
        if (icon != nil) {
            item.button.image = icon;
        } else {
            item.button.title = name;
        }
        item.button.toolTip = name;

        BloodshotTarget *target = [BloodshotTarget new];
        NSMenu *menu = [NSMenu new];
        NSMenuItem *quit_item = [menu addItemWithTitle:quit
                                                action:@selector(quitSelected:)
                                         keyEquivalent:@"q"];
        quit_item.target = target;
        item.menu = menu;

        app.delegate = target;
        current_session = session;
        [app run];
        current_session = 0;

        [[NSAppleEventManager sharedAppleEventManager] removeEventHandlerForEventClass:kCoreEventClass
                                                                            andEventID:kAEQuitApplication];
        app.delegate = nil;
        quit_item.target = nil;
        [bar removeStatusItem:item];
        return 0;
    }
}

void bloodshot_app_stop(void) {
    if (current_session == 0) return;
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
