package io.github.davidandreuroqueta.tacito.meetingaudio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import expo.modules.kotlin.records.Field
import expo.modules.kotlin.records.Record

private const val CHANNEL = "recording"
private const val NOTICE_OF_THE_RECORDER = 2001

class RecordingNotice : Record {
  @Field val title: String = ""

  @Field val text: String = ""

  @Field val channel: String = ""

  @Field val since: Double? = null
}

fun replaceNotice(context: Context, notice: RecordingNotice): Boolean {
  val manager = context.getSystemService(NotificationManager::class.java)
  if (manager.activeNotifications.none { it.id == NOTICE_OF_THE_RECORDER }) return false
  manager.createNotificationChannel(silentButOnTheLockedScreen(notice.channel))
  manager.notify(NOTICE_OF_THE_RECORDER, built(context, notice))
  return true
}

private fun silentButOnTheLockedScreen(name: String) =
  NotificationChannel(CHANNEL, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
    setSound(null, null)
    enableVibration(false)
    setShowBadge(false)
  }

private fun built(context: Context, notice: RecordingNotice): Notification {
  val builder = Notification.Builder(context, CHANNEL)
    .setSmallIcon(R.drawable.recording_notice)
    .setContentTitle(notice.title)
    .setContentText(notice.text)
    .setCategory(Notification.CATEGORY_SERVICE)
    .setVisibility(Notification.VISIBILITY_PUBLIC)
    .setOngoing(true)
    .setOnlyAlertOnce(true)
    .setShowWhen(notice.since != null)
    .setUsesChronometer(notice.since != null)
  notice.since?.let { builder.setWhen(it.toLong()) }
  context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
    val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    builder.setContentIntent(PendingIntent.getActivity(context, 0, it, flags))
  }
  return builder.build()
}
