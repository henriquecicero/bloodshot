// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/ps/IOPSKeys.h>
#import <IOKit/ps/IOPowerSources.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <time.h>

#if !__has_feature(objc_arc)
#error "sensors.m requires -fobjc-arc"
#endif

// Keep these codes in step with sensors.blood.
enum { KEY_FALSE = 0, KEY_TRUE = 1, KEY_MISSING = 2, KEY_UNREADABLE = 3 };
enum { SOURCE_MAINS = 0, SOURCE_BATTERY = 1, SOURCE_UNKNOWN = 2 };

static int32_t key_code(id value) {
    if (value == nil) return KEY_MISSING;
    if (![value isKindOfClass:[NSNumber class]]) return KEY_UNREADABLE;
    return [value boolValue] ? KEY_TRUE : KEY_FALSE;
}

static int32_t read_key(NSDictionary *session, NSString *key) {
    return key_code(session[key]);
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

int32_t bloodshot_lid_read(int32_t *lid, int32_t *sleep_disabled) {
    @autoreleasepool {
        io_service_t root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
        if (root == IO_OBJECT_NULL) return 1;
        // Not public contracts. Only a Mac with a lid has the first key, which tells if it is closed.
        *lid = key_code(CFBridgingRelease(
            IORegistryEntryCreateCFProperty(root, CFSTR("AppleClamshellState"), kCFAllocatorDefault, 0)));
        *sleep_disabled = key_code(CFBridgingRelease(
            IORegistryEntryCreateCFProperty(root, CFSTR("SleepDisabled"), kCFAllocatorDefault, 0)));
        IOObjectRelease(root);
        return 0;
    }
}

int32_t bloodshot_power_source_read(void) {
    @autoreleasepool {
        id info = CFBridgingRelease(IOPSCopyPowerSourcesInfo());
        if (info == nil) return SOURCE_UNKNOWN;
        NSString *source = (__bridge NSString *)IOPSGetProvidingPowerSourceType((__bridge CFTypeRef)info);
        if ([source isEqualToString:@kIOPMACPowerKey]) return SOURCE_MAINS;
        if ([source isEqualToString:@kIOPMBatteryPowerKey] || [source isEqualToString:@kIOPMUPSPowerKey]) {
            return SOURCE_BATTERY;
        }
        return SOURCE_UNKNOWN;
    }
}

bool bloodshot_charge_limit_supported(void) {
    if (@available(macOS 26.4, *)) {
        @autoreleasepool {
            id info = CFBridgingRelease(IOPSCopyPowerSourcesInfo());
            if (info == nil) return false;
            NSArray *sources = CFBridgingRelease(IOPSCopyPowerSourcesList((__bridge CFTypeRef)info));
            for (id source in sources) {
                NSDictionary *details = (__bridge NSDictionary *)IOPSGetPowerSourceDescription(
                    (__bridge CFTypeRef)info, (__bridge CFTypeRef)source);
                if ([details[@kIOPSTypeKey] isEqual:@kIOPSInternalBatteryType]) return true;
            }
        }
    }
    return false;
}

uint64_t bloodshot_displays_read(double *bounds, size_t bounds_len) {
    CGDirectDisplayID displays[16];
    uint32_t count = 0;
    if (CGGetActiveDisplayList(16, displays, &count) != kCGErrorSuccess) return 0;
    uint64_t written = 0;
    for (uint32_t i = 0; i < count && (written + 1) * 4 <= bounds_len; i++) {
        CGRect rect = CGDisplayBounds(displays[i]);
        bounds[written * 4] = rect.origin.x;
        bounds[written * 4 + 1] = rect.origin.y;
        bounds[written * 4 + 2] = rect.size.width;
        bounds[written * 4 + 3] = rect.size.height;
        written++;
    }
    return written;
}

uint64_t bloodshot_continuous_ms(void) {
    // Unlike CLOCK_UPTIME_RAW, this clock goes on during sleep.
    return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) / NSEC_PER_MSEC;
}

bool bloodshot_button_held(void) {
    return CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft)
        || CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonRight)
        || CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonCenter);
}

uint64_t bloodshot_random_seed(void) {
    uint64_t seed;
    arc4random_buf(&seed, sizeof seed);
    return seed;
}
