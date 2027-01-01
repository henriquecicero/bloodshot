// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

#import <Foundation/Foundation.h>
#include <stdbool.h>
#include <stdint.h>
#include <unistd.h>

#if !__has_feature(objc_arc)
#error "lid.m requires -fobjc-arc"
#endif

// Keep these codes in step with bridge.blood.
enum { EVENT_LID_CHANGED = 13, EVENT_LID_DECLINED = 14, EVENT_LID_FAILED = 15 };

// Implemented in bridge.m.
extern bool bloodshot_app_running(void);
extern void bloodshot_deliver_event(int32_t code);

// Only root can change this setting, and macOS keeps it even after a restart. So the script that turns
// it on stays behind as root, even after the app quits, and turns it off again once the flag file is gone.
// It only checks whether the file exists, and never reads it.
static NSString *const PREVENT_SCRIPT =
    @"pid=$1; flag=$2\n"
     "wanted() { [ -e \"$flag\" ]; }\n"
     "applied() { /usr/bin/pmset -g | /usr/bin/grep -q 'SleepDisabled[[:space:]]*1'; }\n"
     "wanted && kill -0 \"$pid\" 2>/dev/null || exit 0\n"
     "/usr/bin/pmset -a disablesleep 1 || exit 1\n"
     "tries=0\n"
     "until applied; do\n"
     "  tries=$((tries + 1))\n"
     "  if [ $tries -gt 10 ]; then /usr/bin/pmset -a disablesleep 0; exit 1; fi\n"
     "  /bin/sleep 0.2\n"
     "done\n"
     "(\n"
     "  trap '' HUP\n"
     "  trap 'exit 0' INT TERM\n"
     "  trap '/usr/bin/pmset -a disablesleep 0' EXIT\n"
     "  while wanted; do /bin/sleep 1 & wait $!; done\n"
     ") </dev/null >/dev/null 2>&1 &\n";

static NSString *const RESET_SCRIPT = @"/usr/bin/pmset -a disablesleep 0\n";

// The arguments are the shell script, the text of the password dialog, the process and the flag file.
static NSString *const RUN_AS_ADMINISTRATOR =
    @"on run argv\n"
     "do shell script \"/bin/sh -c \" & quoted form of item 1 of argv & \" bloodshot \" & "
     "quoted form of item 3 of argv & \" \" & quoted form of item 4 of argv "
     "with prompt (item 2 of argv) with administrator privileges\n"
     "end run";

// Used on the main thread only. The task is nil when no password dialog is open.
static NSTask *lid_task = nil;

static NSURL *flag_file(void) {
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory
                                                         inDomains:NSUserDomainMask].firstObject;
    return [caches URLByAppendingPathComponent:@"com.puzzlezle.bloodshot/keep-awake-with-lid-closed"];
}

static void remove_flag_file(void) {
    NSURL *flag = flag_file();
    if (flag != nil) unlink(flag.fileSystemRepresentation);
}

static void finish(NSTask *task, NSString *errors) {
    // A task that was given up may still end later.
    if (task != lid_task) return;
    lid_task = nil;
    if (task.terminationStatus == 0) {
        bloodshot_deliver_event(EVENT_LID_CHANGED);
        return;
    }
    remove_flag_file();
    // The AppleScript error for a dialog that the user cancelled. The number is the same in every language.
    if ([errors containsString:@"(-128)"]) {
        bloodshot_deliver_event(EVENT_LID_DECLINED);
        return;
    }
    NSLog(@"Bloodshot: changing the lid setting failed: %@", errors);
    bloodshot_deliver_event(EVENT_LID_FAILED);
}

// Asks for an administrator's password without blocking. The result arrives as an event.
static int32_t run_as_administrator(NSString *script, const char *prompt) {
    NSString *prompt_text = [NSString stringWithUTF8String:prompt];
    NSString *flag = flag_file().path;
    if (prompt_text == nil || flag == nil) return 1;

    NSPipe *errors = [NSPipe pipe];
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/osascript"];
    task.arguments = @[
        @"-e", RUN_AS_ADMINISTRATOR, script, prompt_text, [NSString stringWithFormat:@"%d", getpid()], flag
    ];
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    task.standardError = errors;
    task.terminationHandler = ^(NSTask *ended) {
        NSData *data = [errors.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
        NSString *message = data == nil ? nil : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        dispatch_async(dispatch_get_main_queue(), ^{ finish(ended, message != nil ? message : @""); });
    };
    if (![task launchAndReturnError:nil]) return 1;
    lid_task = task;
    return 0;
}

int32_t bloodshot_lid_prevent_sleep(const char *prompt) {
    if (!bloodshot_app_running() || lid_task != nil) return 1;
    NSURL *flag = flag_file();
    if (flag == nil) return 1;
    [NSFileManager.defaultManager createDirectoryAtURL:flag.URLByDeletingLastPathComponent
                           withIntermediateDirectories:YES
                                            attributes:nil
                                                 error:nil];
    if (![NSData.data writeToURL:flag atomically:NO]) return 1;
    if (run_as_administrator(PREVENT_SCRIPT, prompt) == 0) return 0;
    remove_flag_file();
    return 1;
}

bool bloodshot_lid_requested(void) {
    if (!bloodshot_app_running()) return false;
    NSURL *flag = flag_file();
    return flag != nil && access(flag.fileSystemRepresentation, F_OK) == 0;
}

void bloodshot_lid_allow_sleep(void) {
    if (!bloodshot_app_running()) return;
    remove_flag_file();
    NSTask *task = lid_task;
    lid_task = nil;
    if (task.running) [task terminate];
}

int32_t bloodshot_lid_reset(const char *prompt) {
    if (!bloodshot_app_running() || lid_task != nil) return 1;
    return run_as_administrator(RESET_SCRIPT, prompt);
}
