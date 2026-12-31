// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <ApplicationServices/ApplicationServices.h>
#include <stdbool.h>
#include <stdint.h>

// Marks the events Bloodshot posts, so they can be told apart from the user's ("BLDSHOT").
static const int64_t EVENT_MARK = 0x424C4453484F54;

bool bloodshot_pointer_can_post(void) {
    // CGPreflightPostEventAccess keeps its first answer until the app restarts, so it misses a
    // permission granted while the app is running.
    return AXIsProcessTrusted();
}

bool bloodshot_pointer_request_access(void) {
    return CGRequestPostEventAccess();
}

int32_t bloodshot_pointer_read(double *x, double *y) {
    CGEventRef event = CGEventCreate(NULL);
    if (event == NULL) return 1;
    CGPoint point = CGEventGetLocation(event);
    CFRelease(event);
    *x = point.x;
    *y = point.y;
    return 0;
}

int32_t bloodshot_pointer_move(double x, double y) {
    CGEventSourceRef source = CGEventSourceCreate(kCGEventSourceStatePrivate);
    if (source == NULL) return 1;
    CGEventRef event = CGEventCreateMouseEvent(source, kCGEventMouseMoved, CGPointMake(x, y), kCGMouseButtonLeft);
    CFRelease(source);
    if (event == NULL) return 1;
    CGEventSetIntegerValueField(event, kCGEventSourceUserData, EVENT_MARK);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
    return 0;
}
