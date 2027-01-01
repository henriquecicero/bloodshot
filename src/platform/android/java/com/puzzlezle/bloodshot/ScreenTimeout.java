// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.content.Context;
import android.content.SharedPreferences;
import android.provider.Settings;
import android.util.Log;

/**
 * Keeps the screen on by raising the screen timeout of the system, and puts the value of the user back later.
 * The value is saved first, so it can be put back even if the app was killed in between.
 */
final class ScreenTimeout {
    private static final String ORIGINAL = "original_ms";
    private static final int NEVER_MS = Integer.MAX_VALUE;
    private static final int USUAL_MS = 30_000;

    private ScreenTimeout() {}

    static boolean isAllowed(Context context) { return Settings.System.canWrite(context); }

    /** Also takes over a timeout chosen by the user in the meantime. Returns false if it was refused. */
    static boolean hold(Context context) {
        if (!isAllowed(context)) return false;
        SharedPreferences saved = saved(context);
        int current = current(context);
        if (saved.contains(ORIGINAL) && current == NEVER_MS) return true;
        return saved.edit().putInt(ORIGINAL, current).commit() && write(context, NEVER_MS);
    }

    /** Does nothing if there is nothing to put back. Without the permission, it waits for the next call. */
    static void release(Context context) {
        SharedPreferences saved = saved(context);
        if (!saved.contains(ORIGINAL) || !isAllowed(context)) return;
        boolean changedByUser = current(context) != NEVER_MS;
        if (changedByUser || write(context, saved.getInt(ORIGINAL, USUAL_MS))) saved.edit().remove(ORIGINAL).commit();
    }

    private static SharedPreferences saved(Context context) {
        return context.getSharedPreferences("screen_timeout", Context.MODE_PRIVATE);
    }

    private static int current(Context context) {
        return Settings.System.getInt(context.getContentResolver(), Settings.System.SCREEN_OFF_TIMEOUT, USUAL_MS);
    }

    private static boolean write(Context context, int ms) {
        try {
            return Settings.System.putInt(context.getContentResolver(), Settings.System.SCREEN_OFF_TIMEOUT, ms);
        } catch (RuntimeException refused) {
            Log.w("Bloodshot", "the screen timeout was refused", refused);
            return false;
        }
    }
}
