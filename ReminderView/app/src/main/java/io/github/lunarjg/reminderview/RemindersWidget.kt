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
            // List rows fill in this template, so it has to be mutable. It goes to an invisible
            // activity so that ticking a reminder does not bring up the app.
            views.setPendingIntentTemplate(
                R.id.widget_lists,
                PendingIntent.getActivity(
                    context, 1,
                    Intent(context, WidgetActionActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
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

            // Each list is a heading row followed by its open reminders. Lists known to have
            // nothing left to do are left out.
            val shown = snapshot?.lists.orEmpty().filter { it.count != 0 }
            val items = RemoteViews.RemoteCollectionItems.Builder()
                .setViewTypeCount(2)
                .setHasStableIds(true)
            var id = 0L
            shown.forEach { list ->
                val heading = RemoteViews(context.packageName, R.layout.widget_reminder_row)
                heading.setTextViewText(R.id.row_name, list.name)
                if (list.count != null) {
                    heading.setTextViewText(R.id.row_count, list.count.toString())
                    heading.setViewVisibility(R.id.row_count, View.VISIBLE)
                } else {
                    heading.setViewVisibility(R.id.row_count, View.GONE)
                }
                heading.setOnClickFillInIntent(R.id.row_root, Intent())
                items.addItem(id++, heading)

                list.items.forEach { reminder ->
                    val row = RemoteViews(context.packageName, R.layout.widget_reminder_item)
                    row.setTextViewText(R.id.item_title, reminder.title)
                    if (reminder.due != null) {
                        row.setTextViewText(R.id.item_due, formatDue(context, reminder.due))
                        row.setViewVisibility(R.id.item_due, View.VISIBLE)
                    } else {
                        row.setViewVisibility(R.id.item_due, View.GONE)
                    }
                    row.setOnClickFillInIntent(R.id.item_root, Intent())
                    if (reminder.id != null) {
                        row.setViewVisibility(R.id.item_check, View.VISIBLE)
                        row.setOnClickFillInIntent(
                            R.id.item_check,
                            Intent()
                                .putExtra(CompleteService.EXTRA_ID, reminder.id)
                                .putExtra(CompleteService.EXTRA_TITLE, reminder.title),
                        )
                    } else {
                        row.setViewVisibility(R.id.item_check, View.INVISIBLE)
                    }
                    items.addItem(id++, row)
                }
            }
            views.setRemoteAdapter(R.id.widget_lists, items.build())
            views.setEmptyView(R.id.widget_lists, R.id.widget_empty)
            views.setTextViewText(
                R.id.widget_empty,
                context.getString(if (snapshot == null) R.string.widget_empty else R.string.widget_all_done),
            )
            return views
        }

        private fun formatDue(context: Context, due: Long): String =
            DateUtils.formatDateTime(context, due, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_ABBREV_MONTH)
    }
}
