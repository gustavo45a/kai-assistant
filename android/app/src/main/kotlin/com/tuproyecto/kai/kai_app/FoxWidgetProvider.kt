package com.tuproyecto.kai.kai_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/**
 * Widget del zorrito animado. Los widgets no pueden reproducir GIF (RemoteViews no lo admite), así que
 * los 28 cuadros están en un ViewFlipper (ver res/layout/fox_widget.xml) que anima el propio lanzador:
 * arranca solo al agregar el widget, se pausa con la pantalla apagada y se reanuda al volver. Aquí solo
 * se asigna el toque que abre la app; no hay servicio, alarma ni actualizaciones periódicas.
 */
open class FoxWidgetProvider : AppWidgetProvider() {
    protected open val layoutId: Int = R.layout.fox_widget

    override fun onUpdate(context: Context, manager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, layoutId)
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (launch != null) {
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
                val pending = PendingIntent.getActivity(
                    context, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                views.setOnClickPendingIntent(R.id.widget_root, pending)
            }
            manager.updateAppWidget(id, views)
        }
    }
}

/** Misma mascota a 0,45 s por cuadro. */
class FoxWidgetFastProvider : FoxWidgetProvider() {
    override val layoutId: Int = R.layout.fox_widget_fast
}
