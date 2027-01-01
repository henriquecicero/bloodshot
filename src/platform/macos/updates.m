// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

// Asks GitHub for the latest release, only when the user chooses to. Nothing is downloaded or installed.

#import <AppKit/AppKit.h>
#include <stdbool.h>

#if !__has_feature(objc_arc)
#error "updates.m requires -fobjc-arc"
#endif

// Implemented in bridge.m.
extern bool bloodshot_app_running(void);

static NSString *const LATEST_RELEASE = @"https://api.github.com/repos/henriquecicero/bloodshot/releases/latest";
// Opened instead of an address from the answer, so that the answer can't choose the page.
static NSString *const RELEASE_PAGE = @"https://github.com/henriquecicero/bloodshot/releases/latest";

// Main thread only. True from the request until its dialog closes.
static bool checking = false;

static NSString *current_version(void) {
    return [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
}

// The version of the latest release. Empty if nothing was released yet, nil if the answer can't be used.
static NSString *latest_version(NSData *data, NSURLResponse *response) {
    if (![response isKindOfClass:NSHTTPURLResponse.class]) return nil;
    NSInteger status = ((NSHTTPURLResponse *)response).statusCode;
    if (status == 404) return @"";
    if (status != 200 || data == nil) return nil;
    NSDictionary *release = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![release isKindOfClass:NSDictionary.class]) return nil;
    NSString *tag = release[@"tag_name"];
    if (![tag isKindOfClass:NSString.class]) return nil;
    NSRange version = [tag rangeOfString:@"^v?[0-9]{1,6}(\\.[0-9]{1,6}){2}$" options:NSRegularExpressionSearch];
    if (version.location == NSNotFound) return nil;
    return [tag hasPrefix:@"v"] ? [tag substringFromIndex:1] : tag;
}

void bloodshot_updates_check(const char *none_title, const char *new_title, const char *new_message,
                             const char *failed_title, const char *failed_message, const char *open,
                             const char *dismiss) {
    NSString *current = current_version();
    if (!bloodshot_app_running() || checking || current == nil) return;
    checking = true;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:LATEST_RELEASE]
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:15];
    request.HTTPShouldHandleCookies = NO;
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    // The texts are constants of the program, so they are still there when the answer arrives.
    void (^show)(NSString *) = ^(NSString *latest) {
        if (!bloodshot_app_running()) {
            checking = false;
            return;
        }
        NSAlert *alert = [NSAlert new];
        bool is_new = latest.length > 0 && [latest compare:current options:NSNumericSearch] == NSOrderedDescending;
        if (is_new) {
            alert.messageText = @(new_title);
            NSString *message = [@(new_message) stringByReplacingOccurrencesOfString:@"{latest}" withString:latest];
            alert.informativeText = [message stringByReplacingOccurrencesOfString:@"{current}" withString:current];
            [alert addButtonWithTitle:@(open)];
        } else if (latest != nil) {
            alert.messageText = @(none_title);
            alert.informativeText = current;
        } else {
            alert.messageText = @(failed_title);
            alert.informativeText = @(failed_message);
        }
        [alert addButtonWithTitle:@(dismiss)];
        [NSApp activate];
        NSModalResponse response = [alert runModal];
        checking = false;
        if (is_new && response == NSAlertFirstButtonReturn) {
            [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:RELEASE_PAGE]];
        }
    };
    [[NSURLSession.sharedSession dataTaskWithRequest:request
                                   completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                                       NSString *latest = error == nil ? latest_version(data, response) : nil;
                                       dispatch_async(dispatch_get_main_queue(), ^{ show(latest); });
                                   }] resume];
}
