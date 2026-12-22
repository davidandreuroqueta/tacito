package io.github.davidandreuroqueta.tacito.meetingaudio

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.Closeable
import java.io.File

private const val WAIT_US = 10_000L

class Decoded(val samples: ShortArray, val rate: Int, val last: Boolean)

class AudioTrack(file: File) : Closeable {
  private val extractor = MediaExtractor().apply { setDataSource(file.path) }
  private val format: MediaFormat = selectAudio()

  val type: String get() = requireNotNull(format.getString(MediaFormat.KEY_MIME))

  val seconds: Double
    get() = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) / 1e6 else 0.0

  fun decode(start: Double, longest: Double): Decoded {
    val codec = MediaCodec.createDecoderByType(type)
    try {
      codec.configure(format, null, null, 0)
      codec.start()
      extractor.seekTo((start * 1e6).toLong(), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
      return collect(codec, start, longest)
    } finally {
      codec.release()
    }
  }

  override fun close() = extractor.release()

  private fun selectAudio(): MediaFormat {
    val index = (0 until extractor.trackCount).firstOrNull {
      extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
    }
    extractor.selectTrack(requireNotNull(index) { "the file has no audio" })
    return extractor.getTrackFormat(index)
  }

  private fun collect(codec: MediaCodec, start: Double, longest: Double): Decoded {
    val sink = SampleSink(format.getInteger(MediaFormat.KEY_SAMPLE_RATE), format.getInteger(MediaFormat.KEY_CHANNEL_COUNT), start, longest)
    val info = MediaCodec.BufferInfo()
    var fed = false
    while (!sink.full) {
      if (!fed) fed = feed(codec)
      val index = codec.dequeueOutputBuffer(info, WAIT_US)
      if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
        sink.describe(codec.outputFormat)
      } else if (index >= 0) {
        val buffer = requireNotNull(codec.getOutputBuffer(index))
        sink.take(buffer, info)
        codec.releaseOutputBuffer(index, false)
        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return sink.result(last = true)
      }
    }
    return sink.result(last = false)
  }

  private fun feed(codec: MediaCodec): Boolean {
    val index = codec.dequeueInputBuffer(WAIT_US)
    if (index < 0) return false
    val size = extractor.readSampleData(requireNotNull(codec.getInputBuffer(index)), 0)
    if (size < 0) {
      codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
      return true
    }
    codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
    extractor.advance()
    return false
  }
}
