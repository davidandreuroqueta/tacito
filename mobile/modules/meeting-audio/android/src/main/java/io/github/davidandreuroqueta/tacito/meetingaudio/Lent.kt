package io.github.davidandreuroqueta.tacito.meetingaudio

import android.content.ContentResolver
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File

fun takeLent(resolver: ContentResolver, lent: Uri, destination: File): String {
  val input = requireNotNull(resolver.openInputStream(lent)) { "the other app does not lend the file any more" }
  input.use { from -> destination.outputStream().use { from.copyTo(it) } }
  return resolver.query(lent, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
    if (it.moveToFirst() && !it.isNull(0)) it.getString(0) else null
  }.orEmpty()
}
