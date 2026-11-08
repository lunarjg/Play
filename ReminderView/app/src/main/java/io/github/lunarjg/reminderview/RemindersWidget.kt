package io.github.lunarjg.reminderview

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.text.format.DateUtils
import android.view.View
import android.widget.RemoteViews

/** Home-screen widget listing the Reminders lists last seen in the app. */
class RemindersWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = build(context)
        ids.forEach { manager.updateAppWidget(it, views) }
    }

    companion object {
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, RemindersWidget::class.java))
            if (ids.isNotEmpty()) {
                val views = build(context)
                ids.forEach { manager.updateAppWidget(it, views) }
            }
        }

        private fun build(context: Context): RemoteViews {
            val snapshot = ReminderStore.load(context)
            val views = RemoteViews(context.packageName, R.layout.widget_reminders)

            val openApp = PendingIntent.getActivity(
                context, 0,
                Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_header, openApp)
            views.setOnClickPendingIntent(R.id.widget_empty, openApp)
            // List rows fill in this template, so it has to be mutable.
            views.setPendingIntentTemplate(
                R.id.widget_lists,
                PendingIntent.getActivity(
                    context, 1,
                    Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    PendingIntent.FLAG_MUTABLE,
                ),
            )

            views.setTextViewText(
                R.id.widget_updated,
                snapshot?.let {
                    DateUtils.getRelativeTimeSpanString(
                        it.updatedAt, System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS,
                    )
                } ?: "",
            )

            val items = RemoteViews.RemoteCollectionItems.Builder().setViewTypeCount(1)
            snapshot?.lists?.forEachIndexed { index, list ->
                val row = RemoteViews(context.packageName, R.layout.widget_reminder_row)
                row.setTextViewText(R.id.row_name, list.name)
                if (list.count != null) {
                    row.setTextViewText(R.id.row_count, list.count.toString())
                    row.setViewVisibility(R.id.row_count, View.VISIBLE)
                } else {
                    row.setViewVisibility(R.id.row_count, View.GONE)
                }
                row.setOnClickFillInIntent(R.id.row_root, Intent())
                items.addItem(index.toLong(), row)
            }
            views.setRemoteAdapter(R.id.widget_lists, items.build())
            views.setEmptyView(R.id.widget_lists, R.id.widget_empty)
            return views
        }
    }
}
