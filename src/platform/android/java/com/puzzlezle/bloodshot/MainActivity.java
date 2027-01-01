// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.StatusBarManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.drawable.Icon;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.util.Log;
import android.view.View;
import android.widget.Switch;
import android.widget.TextView;
import android.widget.Toast;

/** The switch, the options and a short help. */
public final class MainActivity extends Activity {
    private static final String SOURCE = "https://github.com/henriquecicero/bloodshot";

    private Options options;
    private String[] quitNames;
    private int[] quitMinutes;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        setContentView(R.layout.main);
        options = new Options(this);
        readQuitChoices();
        // Also called when show() sets a switch, and then there is nothing to change.
        this.<Switch>findViewById(R.id.keep_awake).setOnCheckedChangeListener((view, checked) -> {
            if (checked != KeepAwakeService.isOn()) toggle();
        });
        this.<Switch>findViewById(R.id.pause_on_battery).setOnCheckedChangeListener((view, checked) -> {
            if (checked != options.pauseOnBattery()) togglePauseOnBattery();
        });
        this.<Switch>findViewById(R.id.pause_on_low_battery).setOnCheckedChangeListener((view, checked) -> {
            if (checked != options.pauseOnLowBattery()) togglePauseOnLowBattery();
        });
        findViewById(R.id.allow).setOnClickListener(view -> askForPermission());
        findViewById(R.id.quit_after).setOnClickListener(view -> chooseQuitAfter());
        findViewById(R.id.source).setOnClickListener(view -> open(SOURCE));
        findViewById(R.id.releases).setOnClickListener(view -> open(SOURCE + "/releases"));
        View addTile = findViewById(R.id.add_tile);
        addTile.setVisibility(Build.VERSION.SDK_INT >= 33 ? View.VISIBLE : View.GONE);
        addTile.setOnClickListener(view -> addTile());
        View addWidget = findViewById(R.id.add_widget);
        addWidget.setVisibility(KeepAwakeWidget.canAdd(this) ? View.VISIBLE : View.GONE);
        addWidget.setOnClickListener(view -> KeepAwakeWidget.add(this));
        this.<TextView>findViewById(R.id.version).setText(getString(R.string.version, version()));
    }

    @Override protected void onResume() {
        super.onResume();
        // The permission may have come back after it was removed.
        if (!KeepAwakeService.isActive()) ScreenTimeout.release(this);
        KeepAwakeWidget.refresh(this);
        KeepAwakeService.setListener(this::show);
        show();
    }

    @Override protected void onPause() {
        KeepAwakeService.setListener(null);
        super.onPause();
    }

    private void show() {
        boolean allowed = ScreenTimeout.isAllowed(this);
        boolean on = KeepAwakeService.isOn();
        String left = KeepAwakeService.timeLeft();
        String status = on ? KeepAwakeService.status() : getString(R.string.off);
        this.<TextView>findViewById(R.id.status).setText(
                left.isEmpty() ? status : status + "\n" + getString(R.string.turns_off_in, left));
        this.<Switch>findViewById(R.id.keep_awake).setChecked(on);
        this.<Switch>findViewById(R.id.pause_on_battery).setChecked(options.pauseOnBattery());
        this.<Switch>findViewById(R.id.pause_on_low_battery).setChecked(options.pauseOnLowBattery());
        findViewById(R.id.permission).setVisibility(allowed ? View.GONE : View.VISIBLE);
        this.<TextView>findViewById(R.id.quit_after_value).setText(quitNames[quitIndex()]);
    }

    private void toggle() {
        if (KeepAwakeService.isOn()) {
            KeepAwakeService.turnOff();
        } else if (ScreenTimeout.isAllowed(this)) {
            askForNotifications();
            KeepAwakeService.turnOn(this);
        } else {
            askForPermission();
        }
        // The switch shows what really happened, not the tap.
        show();
    }

    private void togglePauseOnBattery() {
        if (KeepAwakeService.isOn()) {
            KeepAwakeService.togglePauseOnBattery();
        } else {
            options.setPauseOnBattery(!options.pauseOnBattery());
        }
        show();
    }

    private void togglePauseOnLowBattery() {
        if (KeepAwakeService.isOn()) {
            KeepAwakeService.togglePauseOnLowBattery();
        } else {
            options.setPauseOnLowBattery(!options.pauseOnLowBattery());
        }
        show();
    }

    private void chooseQuitAfter() {
        new AlertDialog.Builder(this)
                .setTitle(R.string.quit_after)
                .setSingleChoiceItems(quitNames, quitIndex(), (dialog, index) -> {
                    options.setQuitMinutes(quitMinutes[index]);
                    KeepAwakeService.setQuitMinutes(quitMinutes[index]);
                    dialog.dismiss();
                    show();
                })
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void readQuitChoices() {
        String[] lines = Core.quitChoices().split("\n");
        quitNames = new String[lines.length];
        quitMinutes = new int[lines.length];
        for (int i = 0; i < lines.length; i++) {
            String[] parts = lines[i].split(" ", 2);
            quitMinutes[i] = Integer.parseInt(parts[0]);
            quitNames[i] = parts[1];
        }
    }

    private int quitIndex() {
        for (int i = 0; i < quitMinutes.length; i++) if (quitMinutes[i] == options.quitMinutes()) return i;
        return 0;
    }

    private void askForPermission() {
        startActivity(new Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:" + getPackageName())));
    }

    /** The app works without notifications, so the answer changes nothing. */
    private void askForNotifications() {
        if (Build.VERSION.SDK_INT < 33) return;
        String permission = Manifest.permission.POST_NOTIFICATIONS;
        if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] {permission}, 0);
        }
    }

    private void addTile() {
        if (Build.VERSION.SDK_INT < 33) return;
        getSystemService(StatusBarManager.class).requestAddTileService(
                new ComponentName(this, KeepAwakeTile.class), getString(R.string.app_name),
                Icon.createWithResource(this, R.drawable.ic_eye), getMainExecutor(), this::showTileResult);
    }

    /** The system says nothing when the tile is already there or the request fails. */
    private void showTileResult(int result) {
        if (result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED) return;
        boolean added = result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED
                || result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED;
        if (!added) Log.w("Bloodshot", "the tile was not added: " + result);
        Toast.makeText(this, added ? R.string.tile_added : R.string.tile_failed, Toast.LENGTH_LONG).show();
    }

    private void open(String page) { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(page))); }

    private String version() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException impossible) {
            return "";
        }
    }
}
