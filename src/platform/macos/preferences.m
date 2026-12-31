// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <Foundation/Foundation.h>
#include <stdbool.h>
#include <stdint.h>

#if !__has_feature(objc_arc)
#error "preferences.m requires -fobjc-arc"
#endif

int32_t bloodshot_preference_read_number(const char *key, int64_t *value) {
    @autoreleasepool {
        id saved = [[NSUserDefaults standardUserDefaults] objectForKey:@(key)];
        if (![saved isKindOfClass:[NSNumber class]] || CFNumberIsFloatType((__bridge CFNumberRef)saved)) return 1;
        *value = [saved longLongValue];
        return 0;
    }
}

int64_t bloodshot_preference_read_text(const char *key, uint8_t *text, size_t text_len) {
    @autoreleasepool {
        id saved = [[NSUserDefaults standardUserDefaults] objectForKey:@(key)];
        if (![saved isKindOfClass:[NSString class]]) return -1;
        NSData *bytes = [saved dataUsingEncoding:NSUTF8StringEncoding];
        if (bytes == nil || bytes.length > text_len) return -1;
        [bytes getBytes:text length:bytes.length];
        return (int64_t)bytes.length;
    }
}

void bloodshot_preference_write_number(const char *key, int64_t value) {
    [[NSUserDefaults standardUserDefaults] setObject:@(value) forKey:@(key)];
}

void bloodshot_preference_write_bool(const char *key, bool value) {
    [[NSUserDefaults standardUserDefaults] setBool:value forKey:@(key)];
}

void bloodshot_preference_write_text(const char *key, const uint8_t *text, size_t text_len) {
    NSString *string = [[NSString alloc] initWithBytes:text length:text_len encoding:NSUTF8StringEncoding];
    if (string != nil) [[NSUserDefaults standardUserDefaults] setObject:string forKey:@(key)];
}
