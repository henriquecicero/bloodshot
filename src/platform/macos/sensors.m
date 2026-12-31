// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#include <stdint.h>

#if !__has_feature(objc_arc)
#error "sensors.m requires -fobjc-arc"
#endif

// Keep these codes in step with sensors.blood.
enum { KEY_FALSE = 0, KEY_TRUE = 1, KEY_MISSING = 2, KEY_UNREADABLE = 3 };

static int32_t read_key(NSDictionary *session, NSString *key) {
    id value = session[key];
    if (value == nil) return KEY_MISSING;
    if (![value isKindOfClass:[NSNumber class]]) return KEY_UNREADABLE;
    return [value boolValue] ? KEY_TRUE : KEY_FALSE;
}

double bloodshot_idle_seconds(void) {
    @autoreleasepool {
        io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"));
        if (service == IO_OBJECT_NULL) return -1;
        id value = CFBridgingRelease(
            IORegistryEntryCreateCFProperty(service, CFSTR("HIDIdleTime"), kCFAllocatorDefault, 0));
        IOObjectRelease(service);
        if (![value isKindOfClass:[NSNumber class]]) return -1;
        return (double)[value unsignedLongLongValue] / NSEC_PER_SEC;
    }
}

int32_t bloodshot_session_read(int32_t *on_console, int32_t *locked) {
    @autoreleasepool {
        NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
        if (session == nil) return 1;
        *on_console = read_key(session, (__bridge NSString *)kCGSessionOnConsoleKey);
        // Not a public contract: macOS adds this key while the screen is locked.
        *locked = read_key(session, @"CGSSessionScreenIsLocked");
        return 0;
    }
}
