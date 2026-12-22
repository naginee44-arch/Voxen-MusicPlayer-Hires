package com.sonicflow.sonic_flow_player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.widget.RemoteViews

open class VoxenWidgetProvider : AppWidgetProvider() {

    protected open val layoutResId: Int
        get() = R.layout.voxen_home_widget

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            val views = buildViews(
                context = context,
                layoutResId = layoutResId,
                title = lastTitle,
                artist = lastArtist,
                isPlaying = lastIsPlaying,
                bgBitmap = lastBgBitmap,
                coverBitmap = lastCoverBitmap
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    companion object {
        private var lastTitle: String = "Voxen MusicPlayer-Hires"
        private var lastArtist: String = "แตะเพื่อเปิดเพลง Hi-Res"
        private var lastIsPlaying: Boolean = false
        private var lastBgBitmap: Bitmap? = null
        private var lastCoverBitmap: Bitmap? = null

        private val allProviders: List<Pair<Class<out VoxenWidgetProvider>, Int>> = listOf(
            VoxenWidgetProvider::class.java to R.layout.voxen_home_widget,
            VoxenWidget4x2Provider::class.java to R.layout.voxen_widget_4x2,
            VoxenWidget2x2Provider::class.java to R.layout.voxen_widget_2x2,
            VoxenWidget4x4Provider::class.java to R.layout.voxen_widget_4x4
        )

        fun updateAllWidgets(
            context: Context,
            title: String,
            artist: String,
            isPlaying: Boolean,
            bgBitmap: Bitmap?,
            coverBitmap: Bitmap?
        ) {
            lastTitle = title
            lastArtist = artist
            lastIsPlaying = isPlaying
            lastBgBitmap = bgBitmap
            lastCoverBitmap = coverBitmap

            try {
                val manager = AppWidgetManager.getInstance(context)
                for ((providerClass, layoutRes) in allProviders) {
                    val component = ComponentName(context, providerClass)
                    val ids = manager.getAppWidgetIds(component)
                    if (ids.isEmpty()) continue
                    val views = buildViews(
                        context = context,
                        layoutResId = layoutRes,
                        title = title,
                        artist = artist,
                        isPlaying = isPlaying,
                        bgBitmap = bgBitmap,
                        coverBitmap = coverBitmap
                    )
                    for (id in ids) {
                        manager.updateAppWidget(id, views)
                    }
                }
            } catch (_: Exception) {}
        }

        private fun servicePendingIntent(
            context: Context,
            action: String,
            requestCode: Int
        ): PendingIntent {
            val intent = Intent(context, MusicPlaybackService::class.java).apply {
                this.action = action
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            return PendingIntent.getService(context, requestCode, intent, flags)
        }

        private fun buildViews(
            context: Context,
            layoutResId: Int,
            title: String,
            artist: String,
            isPlaying: Boolean,
            bgBitmap: Bitmap?,
            coverBitmap: Bitmap?
        ): RemoteViews {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val openAppPi = PendingIntent.getActivity(
                context,
                99,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val playIcon = if (isPlaying) {
                android.R.drawable.ic_media_pause
            } else {
                android.R.drawable.ic_media_play
            }
            val playAction = if (isPlaying) {
                MusicPlaybackService.ACTION_PAUSE
            } else {
                MusicPlaybackService.ACTION_PLAY
            }

            return RemoteViews(context.packageName, layoutResId).apply {
                if (bgBitmap != null) {
                    setImageViewBitmap(R.id.widget_bg, bgBitmap)
                } else {
                    setInt(R.id.widget_bg, "setBackgroundColor", 0xFF10121A.toInt())
                }
                if (coverBitmap != null) {
                    setImageViewBitmap(R.id.widget_cover, coverBitmap)
                } else {
                    setImageViewResource(R.id.widget_cover, R.mipmap.ic_launcher)
                }
                setTextViewText(R.id.widget_title, title)
                setTextViewText(R.id.widget_artist, artist)
                setImageViewResource(R.id.widget_play_pause, playIcon)
                setOnClickPendingIntent(R.id.widget_root, openAppPi)
                setOnClickPendingIntent(
                    R.id.widget_prev,
                    servicePendingIntent(context, MusicPlaybackService.ACTION_PREV, 201)
                )
                setOnClickPendingIntent(
                    R.id.widget_play_pause,
                    servicePendingIntent(context, playAction, 202)
                )
                setOnClickPendingIntent(
                    R.id.widget_next,
                    servicePendingIntent(context, MusicPlaybackService.ACTION_NEXT, 203)
                )
                setOnClickPendingIntent(
                    R.id.widget_shuffle,
                    servicePendingIntent(context, MusicPlaybackService.ACTION_SHUFFLE, 204)
                )
            }
        }
    }
}

class VoxenWidget4x2Provider : VoxenWidgetProvider() {
    override val layoutResId: Int
        get() = R.layout.voxen_widget_4x2
}

class VoxenWidget2x2Provider : VoxenWidgetProvider() {
    override val layoutResId: Int
        get() = R.layout.voxen_widget_2x2
}

class VoxenWidget4x4Provider : VoxenWidgetProvider() {
    override val layoutResId: Int
        get() = R.layout.voxen_widget_4x4
}
