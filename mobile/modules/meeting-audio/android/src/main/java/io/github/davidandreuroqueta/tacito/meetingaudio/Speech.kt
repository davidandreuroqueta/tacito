package io.github.davidandreuroqueta.tacito.meetingaudio

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

private const val WINDOWS_PER_SECOND = 5
private const val SEARCHED_SHARE = 3
private const val WAV_HEADER = 44

fun quietestCut(samples: ShortArray, rate: Int): Int {
  val window = rate / WINDOWS_PER_SECOND
  var best = samples.size
  var lowest = Long.MAX_VALUE
  var at = samples.size - samples.size / SEARCHED_SHARE
  while (at + window <= samples.size) {
    var loudness = 0L
    for (index in at until at + window) loudness += abs(samples[index].toInt())
    if (loudness <= lowest) {
      lowest = loudness
      best = at + window / 2
    }
    at += window / 2
  }
  return best
}

fun peak(samples: ShortArray, length: Int): Double {
  var highest = 0
  for (index in 0 until length) highest = maxOf(highest, abs(samples[index].toInt()))
  return highest / 32768.0
}

fun writeWav(file: File, samples: ShortArray, length: Int, rate: Int) {
  val bytes = length * 2
  val out = ByteBuffer.allocate(WAV_HEADER + bytes).order(ByteOrder.LITTLE_ENDIAN)
  out.put("RIFF".toByteArray()).putInt(WAV_HEADER - 8 + bytes).put("WAVEfmt ".toByteArray())
  out.putInt(16).putShort(1).putShort(1).putInt(rate).putInt(rate * 2).putShort(2).putShort(16)
  out.put("data".toByteArray()).putInt(bytes)
  for (index in 0 until length) out.putShort(samples[index])
  RandomAccessFile(file, "rw").use {
    it.setLength(0)
    it.write(out.array())
  }
}
