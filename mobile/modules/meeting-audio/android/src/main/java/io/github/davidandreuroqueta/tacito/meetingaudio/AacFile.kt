package io.github.davidandreuroqueta.tacito.meetingaudio

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.Closeable
import java.io.File
import java.nio.ByteOrder

private const val BIT_RATE = 48_000
private const val WAIT_US = 10_000L

class AacFile(file: File) : Closeable {
  private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
  private val muxer = MediaMuxer(file.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
  private val info = MediaCodec.BufferInfo()
  private var track = -1
  private var frames = 0L

  init {
    val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, SPEECH_RATE, 1)
    format.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
    format.setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE)
    codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
    codec.start()
  }

  fun write(samples: ShortArray) {
    var sent = 0
    while (sent < samples.size) {
      sent += feed(samples, sent)
      drain()
    }
  }

  fun finish() {
    while (!feedEnd()) drain()
    while (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM == 0) drain()
    muxer.stop()
  }

  override fun close() {
    codec.release()
    muxer.release()
  }

  private fun feed(samples: ShortArray, from: Int): Int {
    val index = codec.dequeueInputBuffer(WAIT_US)
    if (index < 0) return 0
    val input = requireNotNull(codec.getInputBuffer(index)).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
    val count = minOf(input.remaining(), samples.size - from)
    input.put(samples, from, count)
    codec.queueInputBuffer(index, 0, count * 2, frames * 1_000_000 / SPEECH_RATE, 0)
    frames += count
    return count
  }

  private fun feedEnd(): Boolean {
    val index = codec.dequeueInputBuffer(WAIT_US)
    if (index < 0) return false
    codec.queueInputBuffer(index, 0, 0, frames * 1_000_000 / SPEECH_RATE, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
    return true
  }

  private fun drain() {
    while (true) {
      val index = codec.dequeueOutputBuffer(info, WAIT_US)
      if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
        track = muxer.addTrack(codec.outputFormat)
        muxer.start()
      } else if (index >= 0) {
        val settings = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
        if (info.size > 0 && !settings) muxer.writeSampleData(track, requireNotNull(codec.getOutputBuffer(index)), info)
        codec.releaseOutputBuffer(index, false)
      } else {
        return
      }
    }
  }
}
