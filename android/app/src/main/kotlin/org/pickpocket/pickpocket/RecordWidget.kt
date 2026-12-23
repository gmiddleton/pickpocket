package org.pickpocket.pickpocket

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * The home-screen widget: a Record and a Stop button for the Pocket. Each
 * opens the app, which connects to the Pocket if it has to and then starts
 * or stops the recording (see `AppState.fromWidget`). The widget does not
 * show whether the Pocket is recording: only the Pocket knows, and it can
 * only be asked while the app is connected.
 */
class RecordWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = RemoteViews(context.packageName, R.layout.record_widget)
        views.setOnClickPendingIntent(R.id.record, open(context, ACTION_RECORD, 1))
        views.setOnClickPendingIntent(R.id.stop, open(context, ACTION_STOP, 2))
        manager.updateAppWidget(ids, views)
    }

    companion object {
        const val ACTION_RECORD = "org.pickpocket.pickpocket.RECORD"
        const val ACTION_STOP = "org.pickpocket.pickpocket.STOP"

        private fun open(context: Context, action: String, code: Int): PendingIntent =
            PendingIntent.getActivity(
                context,
                code,
                Intent(context, MainActivity::class.java)
                    .setAction(action)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
    }
}
