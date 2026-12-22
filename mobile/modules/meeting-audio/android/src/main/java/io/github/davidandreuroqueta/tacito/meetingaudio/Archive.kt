package io.github.davidandreuroqueta.tacito.meetingaudio

import android.media.MediaFormat
import java.io.File

private const val PART_SECONDS = 60.0

fun archive(source: File, destination: File) {
  val partial = File(destination.path + ".tmp")
  if (AudioTrack(source).use { it.type } == MediaFormat.MIMETYPE_AUDIO_AAC) remux(source, partial) else transcode(source, partial)
  check(partial.renameTo(destination)) { "could not save ${destination.name}" }
}

private fun transcode(source: File, destination: File) {
  AudioTrack(source).use { track ->
    AacFile(destination).use { file ->
      var start = 0.0
      do {
        val part = track.decode(start, PART_SECONDS)
        file.write(part.samples)
        start += PART_SECONDS
      } while (!part.last)
      file.finish()
    }
  }
}
