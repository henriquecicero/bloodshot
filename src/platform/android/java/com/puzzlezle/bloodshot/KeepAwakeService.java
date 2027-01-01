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
import android.os.BatteryManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;

/** Runs while the app is on. Delivers events to the core and carries out its effects. */
public final class KeepAwakeService extends Service {
    private static final String TURN_OFF = "com.puzzlezle.bloodshot.TURN_OFF";
    private static final String CHANNEL = "status";
    private static final int NOTIFICATION = 1;
    private static final long TIMER_MS = 1000;

    private static KeepAwakeService running;
    private static Runnable listener;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable timer = this::onTimer;
    private final BroadcastReceiver changes = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) {
            // The timeout must be put back before the device turns off.
            send(Intent.ACTION_SHUTDOWN.equals(intent.getAction()) ? Core.QUIT_SELECTED : Core.TIMER_FIRED, 0);
        }
    };
    private long session;
    private boolean holding;
    private String state = "off";
    private String status = "";
    private String left = "";

    static boolean isOn() { return running != null; }

    /** Whether the screen is being kept on right now: false while paused. */
    static boolean isActive() { return isOn() && running.state.equals("active"); }

    static String status() { return isOn() ? running.status : ""; }

    /** What the tile and the widget show under the name. */
    static String summary(Context context) {
        if (!isOn()) return context.getString(R.string.off);
        if (!isActive()) return running.status;
        return running.left.isEmpty() ? context.getString(R.string.on) : context.getString(R.string.left, running.left);
    }

    /** The time until the app turns off, or an empty text. */
    static String timeLeft() { return isOn() ? running.left : ""; }

    /** Called on the main thread after each change. Only the open app needs it. */
    static void setListener(Runnable changed) { listener = changed; }

    static void turnOn(Context context) { context.startForegroundService(turnOnIntent(context)); }

    static Intent turnOnIntent(Context context) { return new Intent(context, KeepAwakeService.class); }

    static Intent turnOffIntent(Context context) { return turnOnIntent(context).setAction(TURN_OFF); }

    static void turnOff() { if (isOn()) running.send(Core.QUIT_SELECTED, 0); }

    static void togglePauseOnBattery() { if (isOn()) running.send(Core.PAUSE_ON_BATTERY_TOGGLED, 0); }

    static void togglePauseOnLowBattery() { if (isOn()) running.send(Core.PAUSE_ON_LOW_BATTERY_TOGGLED, 0); }

    static void setQuitMinutes(int minutes) { if (isOn()) running.send(Core.QUIT_AFTER_SELECTED, minutes); }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && TURN_OFF.equals(intent.getAction())) {
            if (isOn()) turnOff(); else stopSelf();
            return START_NOT_STICKY;
        }
        if (isOn()) return START_STICKY;
        // Started again by the system after the process was killed: App has put the timeout back.
        if (intent == null) {
            stopSelf();
            return START_NOT_STICKY;
        }
        Options options = new Options(this);
        session = Core.start(options.pauseOnBattery(), options.pauseOnLowBattery());
        running = this;
        showNotification();
        IntentFilter filter = new IntentFilter(Intent.ACTION_SCREEN_ON);
        filter.addAction(Intent.ACTION_SCREEN_OFF);
        filter.addAction(Intent.ACTION_USER_PRESENT);
        filter.addAction(Intent.ACTION_POWER_CONNECTED);
        filter.addAction(Intent.ACTION_POWER_DISCONNECTED);
        filter.addAction(Intent.ACTION_SHUTDOWN);
        registerReceiver(changes, filter);
        send(Core.STARTED, 0);
        if (options.quitMinutes() != 0) send(Core.QUIT_AFTER_SELECTED, options.quitMinutes());
        return START_STICKY;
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
        // The permission can be removed at any time, and the user can choose another timeout.
        boolean lost = holding && !hold();
        send(lost ? Core.POWER_FAILED : Core.TIMER_FIRED, 0);
    }

    private void send(int code, long value) {
        if (session == 0) return;
        Intent battery = registerReceiver(null, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        String reply = Core.deliver(session, code, value, SystemClock.uptimeMillis(), SystemClock.elapsedRealtime(),
                isLocked(), plugged(battery), percent(battery));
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
                case "pause_on_low_battery": new Options(this).setPauseOnLowBattery(argument.equals("true")); break;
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

    private boolean hold() {
        holding = ScreenTimeout.hold(this);
        return holding;
    }

    private void release() {
        holding = false;
        ScreenTimeout.release(this);
    }

    private boolean isLocked() {
        return getSystemService(KeyguardManager.class).isKeyguardLocked()
                || !getSystemService(PowerManager.class).isInteractive();
    }

    /** 1 on mains power, 0 on battery, -1 if unknown. */
    private static int plugged(Intent battery) {
        int source = battery == null ? -1 : battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1);
        return source > 0 ? 1 : source;
    }

    /** -1 if unknown. */
    private static int percent(Intent battery) {
        if (battery == null) return -1;
        int level = battery.getIntExtra(BatteryManager.EXTRA_LEVEL, -1);
        int full = battery.getIntExtra(BatteryManager.EXTRA_SCALE, -1);
        return level < 0 || full <= 0 ? -1 : level * 100 / full;
    }

    private void showNotification() {
        NotificationChannel channel = new NotificationChannel(
                CHANNEL, getString(R.string.channel), NotificationManager.IMPORTANCE_LOW);
        channel.setShowBadge(false);
        getSystemService(NotificationManager.class).createNotificationChannel(channel);
        PendingIntent open = PendingIntent.getActivity(
                this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent turnOff = PendingIntent.getService(this, 0, turnOffIntent(this), PendingIntent.FLAG_IMMUTABLE);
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
        KeepAwakeWidget.refresh(this);
        if (listener != null) listener.run();
    }
}
