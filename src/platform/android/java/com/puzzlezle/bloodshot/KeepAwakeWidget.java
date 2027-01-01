// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.util.TypedValue;
import android.widget.RemoteViews;

/** The switch on the home screen. */
public final class KeepAwakeWidget extends AppWidgetProvider {
    /** The height of the Google search bar. The layouts use it too. */
    private static final float HEIGHT_DP = 48;

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) { refresh(context); }

    @Override public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) {
        refresh(context);
    }

    /** Called after each change, and when the permission may have changed. */
    static void refresh(Context context) {
        AppWidgetManager manager = context.getSystemService(AppWidgetManager.class);
        ComponentName name = new ComponentName(context, KeepAwakeWidget.class);
        if (manager == null) return;
        for (int id : manager.getAppWidgetIds(name)) {
            manager.updateAppWidget(id, views(context, manager.getAppWidgetOptions(id)));
        }
    }

    private static RemoteViews views(Context context, Bundle options) {
        String summary = KeepAwakeService.summary(context);
        RemoteViews views = new RemoteViews(context.getPackageName(),
                KeepAwakeService.isOn() ? R.layout.widget_on : R.layout.widget_off);
        views.setTextViewText(R.id.summary, summary);
        views.setContentDescription(android.R.id.background, context.getString(R.string.app_name) + ", " + summary);
        views.setOnClickPendingIntent(android.R.id.background, tap(context));
        // Recent Samsung home screens draw widgets smaller than asked, and say by how much only here.
        float scale = options.getFloat("hsResizeRatio", 1);
        if (Build.VERSION.SDK_INT >= 31 && scale > 0 && scale < 1) {
            views.setViewLayoutHeight(android.R.id.background, HEIGHT_DP / scale, TypedValue.COMPLEX_UNIT_DIP);
        }
        return views;
    }

    static boolean canAdd(Context context) {
        AppWidgetManager manager = context.getSystemService(AppWidgetManager.class);
        return manager != null && manager.isRequestPinAppWidgetSupported();
    }

    static void add(Context context) {
        context.getSystemService(AppWidgetManager.class)
                .requestPinAppWidget(new ComponentName(context, KeepAwakeWidget.class), null, null);
    }

    /** Without the permission, a tap opens the app, which asks for it. */
    private static PendingIntent tap(Context context) {
        int flags = PendingIntent.FLAG_IMMUTABLE;
        if (KeepAwakeService.isOn()) {
            return PendingIntent.getService(context, 0, KeepAwakeService.turnOffIntent(context), flags);
        }
        if (ScreenTimeout.isAllowed(context)) {
            return PendingIntent.getForegroundService(context, 0, KeepAwakeService.turnOnIntent(context), flags);
        }
        return PendingIntent.getActivity(context, 0, new Intent(context, MainActivity.class), flags);
    }
}
