// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

/** The rules of the app, written in Blood. Only for the main thread. */
final class Core {
    // Keep these codes in step with adapter.blood.
    static final int STARTED = 1;
    static final int TIMER_FIRED = 2;
    static final int QUIT_SELECTED = 3;
    static final int PAUSE_ON_BATTERY_TOGGLED = 4;
    static final int QUIT_AFTER_SELECTED = 5;
    static final int POWER_FAILED = 6;
    static final int PAUSE_ON_LOW_BATTERY_TOGGLED = 7;

    static { System.loadLibrary("bloodshot_jni"); }

    private Core() {}

    static native long start(boolean pauseOnBattery, boolean pauseOnLowBattery);

    static native void end(long session);

    /** Applies one event and returns the effects, one per line. */
    static native String deliver(
            long session, int code, long value, long nowMs, long continuousMs, boolean locked, int plugged,
            int percent);

    /** One choice per line: the minutes, a space and the name. */
    static native String quitChoices();
}
