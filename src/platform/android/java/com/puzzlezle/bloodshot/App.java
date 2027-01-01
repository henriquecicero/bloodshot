// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.app.Application;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** A new process is never on yet, so a raised timeout or a widget that says so was left by one that
 * was killed. */
public final class App extends Application {
    @Override public void onCreate() {
        super.onCreate();
        ScreenTimeout.release(this);
        KeepAwakeWidget.refresh(this);
    }

    /** After a restart of the device or an update. Starting the process is all that is needed. */
    public static final class Started extends BroadcastReceiver {
        @Override public void onReceive(Context context, Intent intent) {}
    }
}
