// Copyright (C) 2026 Henrique Cícero
// SPDX-License-Identifier: GPL-3.0-or-later

package com.puzzlezle.bloodshot;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

/** The switch on the home screen. */
public final class KeepAwakeWidget extends AppWidgetProvider {
    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) { refresh(context); }

    /** Called after each change, and when the permission may have changed. */
    static void refresh(Context context) {
        AppWidgetManager manager = context.getSystemService(AppWidgetManager.class);
        ComponentName name = new ComponentName(context, KeepAwakeWidget.class);
        if (manager == null || manager.getAppWidgetIds(name).length == 0) return;
        String summary = KeepAwakeService.summary(context);
        RemoteViews views = new RemoteViews(context.getPackageName(),
                KeepAwakeService.isOn() ? R.layout.widget_on : R.layout.widget_off);
        views.setTextViewText(R.id.summary, summary);
        views.setContentDescription(android.R.id.background, context.getString(R.string.app_name) + ", " + summary);
        views.setOnClickPendingIntent(android.R.id.background, tap(context));
        manager.updateAppWidget(name, views);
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
