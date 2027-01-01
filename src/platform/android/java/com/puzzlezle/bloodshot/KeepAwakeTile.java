// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.app.PendingIntent;
import android.content.Intent;
import android.os.Build;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/** The switch in Quick Settings. */
public final class KeepAwakeTile extends TileService {
    /** Set only while Quick Settings shows the tile. */
    private static KeepAwakeTile visible;

    /** Called on the main thread after each change. */
    static void refresh() { if (visible != null) visible.update(); }

    @Override public void onStartListening() {
        visible = this;
        update();
    }

    @Override public void onStopListening() { visible = null; }

    private void update() {
        Tile tile = getQsTile();
        if (tile == null) return;
        tile.setState(KeepAwakeService.isOn() ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        if (Build.VERSION.SDK_INT >= 29) tile.setSubtitle(subtitle());
        tile.updateTile();
    }

    @Override public void onClick() {
        if (KeepAwakeService.isOn()) {
            KeepAwakeService.turnOff();
        } else if (KeepAwakeService.isAllowed(this)) {
            KeepAwakeService.turnOn(this);
        } else {
            unlockAndRun(this::openApp);
        }
    }

    private String subtitle() {
        if (!KeepAwakeService.isOn()) return getString(R.string.off);
        if (!KeepAwakeService.isActive()) return KeepAwakeService.status();
        String left = KeepAwakeService.timeLeft();
        return left.isEmpty() ? getString(R.string.on) : getString(R.string.left, left);
    }

    @SuppressWarnings("deprecation")
    private void openApp() {
        Intent app = new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 0, app, PendingIntent.FLAG_IMMUTABLE));
        } else {
            startActivityAndCollapse(app);
        }
    }
}
