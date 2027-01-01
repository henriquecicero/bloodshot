// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.content.Context;
import android.content.SharedPreferences;

/** The saved options. */
final class Options {
    private final SharedPreferences saved;

    Options(Context context) { saved = context.getSharedPreferences("options", Context.MODE_PRIVATE); }

    boolean pauseOnBattery() { return saved.getBoolean("pause_on_battery", false); }

    void setPauseOnBattery(boolean on) { saved.edit().putBoolean("pause_on_battery", on).apply(); }

    boolean pauseOnLowBattery() { return saved.getBoolean("pause_on_low_battery", true); }

    void setPauseOnLowBattery(boolean on) { saved.edit().putBoolean("pause_on_low_battery", on).apply(); }

    /** 0 means never. Applied each time the app is turned on. */
    int quitMinutes() { return saved.getInt("quit_minutes", 0); }

    void setQuitMinutes(int minutes) { saved.edit().putInt("quit_minutes", minutes).apply(); }
}
