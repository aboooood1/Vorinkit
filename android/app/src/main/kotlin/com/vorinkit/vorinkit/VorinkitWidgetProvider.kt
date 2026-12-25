package com.vorinkit.vorinkit

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Home-screen widget: Search, Scan QR, Remove EXIF and Compress image.
 * Each button launches [MainActivity] with the "vorinkit_action" extra
 * ("search" or "tool:<toolId>"), which MainActivity forwards to Dart
 * through the incoming platform channels.
 */
class VorinkitWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_vorinkit)
            views.setOnClickPendingIntent(
                R.id.widget_title,
                actionPendingIntent(context, REQUEST_OPEN, null)
            )
            views.setOnClickPendingIntent(
                R.id.widget_search,
                actionPendingIntent(context, REQUEST_SEARCH, "search")
            )
            views.setOnClickPendingIntent(
                R.id.widget_scan_qr,
                actionPendingIntent(context, REQUEST_SCAN_QR, "tool:qr_code_scanner")
            )
            views.setOnClickPendingIntent(
                R.id.widget_remove_exif,
                actionPendingIntent(context, REQUEST_REMOVE_EXIF, "tool:remove_exif_data")
            )
            views.setOnClickPendingIntent(
                R.id.widget_compress_image,
                actionPendingIntent(context, REQUEST_COMPRESS_IMAGE, "tool:compress_image")
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    private fun actionPendingIntent(
        context: Context,
        requestCode: Int,
        action: String?
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            // Intent equality ignores extras, so each button needs its own
            // action string (and request code) or every tap would reuse the
            // first PendingIntent's extra.
            this.action = context.packageName + ".action.WIDGET_" + requestCode
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            if (action != null) {
                putExtra(MainActivity.EXTRA_ACTION, action)
            }
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private companion object {
        const val REQUEST_OPEN = 1000
        const val REQUEST_SEARCH = 1001
        const val REQUEST_SCAN_QR = 1002
        const val REQUEST_REMOVE_EXIF = 1003
        const val REQUEST_COMPRESS_IMAGE = 1004
    }
}
