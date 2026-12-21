package io.github.davidandreuroqueta.tacito.meetingaudio

import android.media.MediaCodec
import android.media.MediaFormat
import java.nio.ByteBuffer
import java.nio.ByteOrder

const val SPEECH_RATE = 16_000

class SampleSink(private var rate: Int, private var channels: Int, private val start: Double, longest: Double) {
  private val samples = ShortArray((longest * SPEECH_RATE).toInt())
  private var count = 0

  val full: Boolean get() = count == samples.size

  fun describe(format: MediaFormat) {
    rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
    channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
  }

  fun take(buffer: ByteBuffer, info: MediaCodec.BufferInfo) {
    buffer.position(info.offset).limit(info.offset + info.size)
    val input = buffer.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
    val frames = input.remaining() / channels
    val first = info.presentationTimeUs / 1e6
    while (count < samples.size) {
      val frame = ((start + count.toDouble() / SPEECH_RATE - first) * rate).toInt()
      if (frame >= frames) return
      samples[count++] = if (frame < 0) 0 else mixed(frame) { input.get(it) }
    }
  }

  fun result(last: Boolean) = Decoded(samples.copyOf(count), SPEECH_RATE, last)

  private inline fun mixed(frame: Int, sample: (Int) -> Short): Short {
    var sum = 0
    for (channel in 0 until channels) sum += sample(frame * channels + channel)
    return (sum / channels).toShort()
  }
}
