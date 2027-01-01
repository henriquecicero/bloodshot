// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ServiceInfo;
import android.graphics.PixelFormat;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;
import android.view.View;
import android.view.WindowManager;

/** Runs while the app is on. Delivers events to the core and carries out its effects. */
public final class KeepAwakeService extends Service {
    private static final String TAG = "Bloodshot";
    private static final String TURN_OFF = "com.puzzlezle.bloodshot.TURN_OFF";
    private static final String CHANNEL = "status";
    private static final int NOTIFICATION = 1;
    private static final long TIMER_MS = 1000;

    private static KeepAwakeService running;
    private static Runnable listener;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable timer = this::onTimer;
    private final BroadcastReceiver changes = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) { send(Core.TIMER_FIRED, 0); }
    };
    private long session;
    private View overlay;
    private String state = "off";
    private String status = "";
    private String left = "";

    static boolean isOn() { return running != null; }

    /** Whether the screen is being kept on right now: false while paused. */
    static boolean isActive() { return isOn() && running.state.equals("active"); }

    static String status() { return isOn() ? running.status : ""; }

    /** The time until the app turns off, or an empty text. */
    static String timeLeft() { return isOn() ? running.left : ""; }

    /** Called on the main thread after each change. Only the open app needs it. */
    static void setListener(Runnable changed) { listener = changed; }

    static boolean isAllowed(Context context) { return Settings.canDrawOverlays(context); }

    static void turnOn(Context context) {
        context.startForegroundService(new Intent(context, KeepAwakeService.class));
    }

    static void turnOff() { if (isOn()) running.send(Core.QUIT_SELECTED, 0); }

    static void togglePauseOnBattery() { if (isOn()) running.send(Core.PAUSE_ON_BATTERY_TOGGLED, 0); }

    static void setQuitMinutes(int minutes) { if (isOn()) running.send(Core.QUIT_AFTER_SELECTED, minutes); }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && TURN_OFF.equals(intent.getAction())) {
            if (isOn()) turnOff(); else stopSelf();
            return START_NOT_STICKY;
        }
        if (isOn()) return START_NOT_STICKY;
        Options options = new Options(this);
        session = Core.start(options.pauseOnBattery());
        running = this;
        showNotification();
        IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_ON);
        filter.addAction(Intent.ACTION_SCREEN_OFF);
        filter.addAction(Intent.ACTION_USER_PRESENT);
        filter.addAction(Intent.ACTION_POWER_CONNECTED);
        filter.addAction(Intent.ACTION_POWER_DISCONNECTED);
        registerReceiver(changes, filter);
        send(Core.STARTED, 0);
        if (options.quitMinutes() != 0) send(Core.QUIT_AFTER_SELECTED, options.quitMinutes());
        return START_NOT_STICKY;
    }

    @Override public void onDestroy() {
        if (session != 0) {
            unregisterReceiver(changes);
            handler.removeCallbacks(timer);
            release();
            Core.end(session);
            session = 0;
            running = null;
        }
        notifyChange();
    }

    private void onTimer() {
        handler.postDelayed(timer, TIMER_MS);
        // Without the permission, the system hides the overlay and says nothing.
        boolean lost = overlay != null && !isAllowed(this);
        if (lost) release();
        send(lost ? Core.POWER_FAILED : Core.TIMER_FIRED, 0);
    }

    private void send(int code, long value) {
        if (session == 0) return;
        String reply = Core.deliver(session, code, value, SystemClock.uptimeMillis(), SystemClock.elapsedRealtime(),
                isLocked(), plugged());
        String before = state + status + left;
        for (String line : reply.split("\n")) {
            int space = line.indexOf(' ');
            String name = space < 0 ? line : line.substring(0, space);
            String argument = space < 0 ? "" : line.substring(space + 1);
            switch (name) {
                case "hold":
                    if (!hold()) {
                        send(Core.POWER_FAILED, 0);
                        return;
                    }
                    break;
                case "release": release(); break;
                case "timer":
                    handler.removeCallbacks(timer);
                    if (argument.equals("on")) handler.postDelayed(timer, TIMER_MS);
                    break;
                case "pause_on_battery": new Options(this).setPauseOnBattery(argument.equals("true")); break;
                case "state":
                    state = argument;
                    left = "";
                    break;
                case "status": status = argument; break;
                case "left": left = argument; break;
                case "stop":
                    stopSelf();
                    return;
                default: break;
            }
        }
        if (!before.equals(state + status + left)) {
            showNotification();
            notifyChange();
        }
    }

    /** An invisible window over the other apps keeps the screen on. Returns false if it was refused. */
    private boolean hold() {
        if (overlay != null) return true;
        WindowManager.LayoutParams params = new WindowManager.LayoutParams(1, 1,
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                        | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
                PixelFormat.TRANSLUCENT);
        params.setTitle(TAG);
        View view = new View(this);
        try {
            getSystemService(WindowManager.class).addView(view, params);
        } catch (RuntimeException refused) {
            Log.w(TAG, "the overlay was refused", refused);
            return false;
        }
        overlay = view;
        return true;
    }

    private void release() {
        if (overlay == null) return;
        getSystemService(WindowManager.class).removeViewImmediate(overlay);
        overlay = null;
    }

    private boolean isLocked() {
        return getSystemService(KeyguardManager.class).isKeyguardLocked()
                || !getSystemService(PowerManager.class).isInteractive();
    }

    /** 1 on mains power, 0 on battery, -1 if unknown. */
    private int plugged() {
        Intent battery = registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        int source = battery == null ? -1 : battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1);
        return source > 0 ? 1 : source;
    }

    private void showNotification() {
        NotificationChannel channel = new NotificationChannel(
                CHANNEL, getString(R.string.channel), NotificationManager.IMPORTANCE_LOW);
        channel.setShowBadge(false);
        getSystemService(NotificationManager.class).createNotificationChannel(channel);
        PendingIntent open = PendingIntent.getActivity(
                this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent turnOff = PendingIntent.getService(this, 0,
                new Intent(this, KeepAwakeService.class).setAction(TURN_OFF), PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder builder = new Notification.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_eye)
                .setColor(getColor(R.color.accent))
                .setContentTitle(status.isEmpty() ? getString(R.string.app_name) : status)
                .setContentIntent(open)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .addAction(new Notification.Action.Builder(null, getString(R.string.turn_off), turnOff).build());
        if (!left.isEmpty()) builder.setContentText(getString(R.string.turns_off_in, left));
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION, builder.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        } else {
            startForeground(NOTIFICATION, builder.build());
        }
    }

    private void notifyChange() {
        KeepAwakeTile.refresh();
        if (listener != null) listener.run();
    }
}
