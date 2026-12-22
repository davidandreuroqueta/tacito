package io.github.davidandreuroqueta.tacito.meetingaudio

import android.content.Context
import android.net.Uri
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.io.File

class MeetingAudioModule : Module() {
  override fun definition() = ModuleDefinition {
    Name("MeetingAudio")

    AsyncFunction("seconds") { source: String ->
      AudioTrack(fileAt(source)).use { it.seconds }
    }

    AsyncFunction("archive") { source: String, destination: String ->
      archive(fileAt(source), fileAt(destination))
    }

    AsyncFunction("slice") { source: String, destination: String, start: Double, longest: Double ->
      val part = AudioTrack(fileAt(source)).use { it.decode(start, longest) }
      val length = if (part.last) part.samples.size else quietestCut(part.samples, part.rate)
      writeWav(fileAt(destination), part.samples, length, part.rate)
      mapOf(
        "end" to start + length.toDouble() / part.rate,
        "last" to part.last,
        "peak" to peak(part.samples, length),
      )
    }

    AsyncFunction("takeLent") { lent: String, destination: String ->
      takeLent(context().contentResolver, Uri.parse(lent), fileAt(destination))
    }

    Function("replaceNotice") { notice: RecordingNotice -> replaceNotice(context(), notice) }

    AsyncFunction("allowHaptics") { -> }

    AsyncFunction("setInBackup") { _: String, _: Boolean -> }
  }

  private fun context(): Context = requireNotNull(appContext.reactContext) { "the app is closed" }

  private fun fileAt(uri: String): File = File(requireNotNull(Uri.parse(uri).path) { "not a file: $uri" })
}
