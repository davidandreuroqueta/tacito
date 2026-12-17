package io.github.davidandreuroqueta.tacito.meetingaudio

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer

private const val LARGEST_SAMPLE = 1 shl 16

fun remux(source: File, destination: File) {
  val partial = File(destination.path + ".tmp")
  val extractor = MediaExtractor().apply { setDataSource(source.path) }
  try {
    val track = (0 until extractor.trackCount).first {
      extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
    }
    extractor.selectTrack(track)
    val muxer = MediaMuxer(partial.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    try {
      val output = muxer.addTrack(extractor.getTrackFormat(track))
      muxer.start()
      copySamples(extractor, muxer, output)
      muxer.stop()
    } finally {
      muxer.release()
    }
  } finally {
    extractor.release()
  }
  check(partial.renameTo(destination)) { "could not save ${destination.name}" }
}

private fun copySamples(extractor: MediaExtractor, muxer: MediaMuxer, output: Int) {
  val buffer = ByteBuffer.allocate(LARGEST_SAMPLE)
  val info = MediaCodec.BufferInfo()
  while (true) {
    val size = extractor.readSampleData(buffer, 0)
    if (size < 0) return
    info.set(0, size, extractor.sampleTime, MediaCodec.BUFFER_FLAG_KEY_FRAME)
    muxer.writeSampleData(output, buffer, info)
    extractor.advance()
  }
}
