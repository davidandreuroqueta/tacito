import json
import os
import unittest
from unittest import mock

from after_case import AfterCase
from meeting_case import MeetingCase

from tacito import after, config, index, llm, process, progress, storage, summary, transcribe
from tacito.plugins import host


class Closed(BaseException):
    pass


class FailedSummaryTests(AfterCase):
    def stored(self):
        return storage.read_meta(self.d)

    def test_a_failed_summary_is_recorded_and_tried_again_until_it_works(self):
        self._fake_claude(1)
        meta = process.process(self.d)
        self.assertEqual(meta["state"], "transcribed")
        self.assertIn("claude", meta["summary_error"])
        self.assertEqual((meta["retries"], meta.get("unfinished")), (1, None))
        self.assertEqual(process.pending(), [self.d])
        self._fake_claude(0)
        meta = process.process(self.d)
        self.assertEqual(meta["state"], "summarized")
        self.assertEqual({"summary_error", "retries", "unfinished"} & set(meta), set())
        self.assertEqual(self.stored(), meta)
        self.assertEqual(process.pending(), [])

    def test_a_summary_that_always_fails_is_not_tried_forever(self):
        self._fake_claude(1)
        for _ in range(progress.MAX_RETRIES):
            self.assertEqual(process.pending() or [self.d], [self.d])
            process.process(self.d)
        self.assertEqual(process.pending(), [])
        self.assertIn("summary_error", self.stored())

    def test_processing_by_hand_starts_the_count_again(self):
        self._fake_claude(1)
        for _ in range(progress.MAX_RETRIES):
            process.process(self.d)
        with mock.patch.object(process, "_transcribe_recorded", lambda d, m: storage.update_meta(d, transcribed)):
            self.assertEqual(process.process(self.d, force=True)["retries"], 1)
        self.assertEqual(process.pending(), [self.d])

    def test_only_the_missing_part_of_the_summary_is_written_again(self):
        with mock.patch.object(after, "generate_after", side_effect=ValueError("the answer is not JSON")):
            meta = process.process(self.d)
        self.assertEqual((meta["state"], meta["summary_error"]), ("summarized", "the answer is not JSON"))
        self.assertEqual(process.pending(), [self.d])
        with mock.patch.object(summary, "summarize", side_effect=AssertionError("summary.md is already there")):
            process.process(self.d)
        self.assertEqual(self._summary()["template"], "client")
        self.assertEqual(process.pending(), [])

    def test_a_transcript_too_short_to_summarize_is_not_a_failure(self):
        with open(os.path.join(self.d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump([{"start": 0.0, "end": 1.0, "speaker": "Sam", "text": "hola"}], f)
        meta = process.process(self.d)
        self.assertEqual((meta["state"], meta.get("summary_error")), ("transcribed", None))
        self.assertEqual(process.pending(), [])

    def test_turning_the_summary_off_forgets_its_error(self):
        self._fake_claude(1)
        process.process(self.d)
        with mock.patch.dict(config.current()["summary"], enabled=False):
            self.assertNotIn("summary_error", process.process(self.d))
        self.assertEqual(process.pending(), [])

    def test_plugins_get_the_meeting_again_when_its_summary_arrives_late(self):
        with mock.patch.object(host, "meeting_processed") as processed:
            self._fake_claude(1)
            process.process(self.d)
            process.process(self.d)
            self.assertEqual(processed.call_count, 1)
            self._fake_claude(0)
            process.process(self.d)
            self.assertEqual(processed.call_count, 2)

    def test_a_meeting_transcribed_long_ago_without_a_summary_is_left_alone(self):
        self.assertEqual(self.stored()["state"], "transcribed")
        self.assertEqual(process.pending(), [])

    def test_closing_the_app_during_the_summary_leaves_the_meeting_to_be_finished(self):
        with mock.patch.object(llm, "ask", side_effect=Closed), self.assertRaises(Closed):
            process.process(self.d)
        self.assertEqual(process.pending(), [self.d])
        self.assertEqual(process.process(self.d)["state"], "summarized")
        self.assertEqual(process.pending(), [])

    def test_closing_the_app_before_the_tasks_leaves_the_meeting_to_be_finished(self):
        with mock.patch.object(after, "generate_after", side_effect=Closed), self.assertRaises(Closed):
            process.process(self.d)
        self.assertEqual((self.stored()["state"], process.pending()), ("summarized", [self.d]))
        process.process(self.d)
        self.assertEqual(self._summary()["template"], "client")

    def test_closing_the_app_before_the_plugins_leaves_the_meeting_to_be_finished(self):
        with mock.patch.object(index, "index_one", side_effect=Closed), self.assertRaises(Closed):
            process.process(self.d)
        self.assertEqual(process.pending(), [self.d])
        with mock.patch.object(llm, "ask", side_effect=AssertionError("the summary is already there")):
            self.assertIn("plugins_processed", process.process(self.d))
        self.assertEqual(process.pending(), [])


def transcribed(meta):
    meta.update(state="transcribed")


class UnfinishedRecordingTests(MeetingCase):
    def test_a_recording_that_is_closed_does_not_wait(self):
        self.assertEqual(process.pending(), [self.d])

    def test_a_recording_left_open_waits_until_its_audio_is_quiet(self):
        storage.update_meta(self.d, lambda meta: meta.update(state="recording"))
        self.assertEqual(process.pending(), [])
        for name in ("me.wav", "others.wav"):
            os.utime(os.path.join(self.d, name), (0, 0))
        self.assertEqual(process.pending(), [self.d])

    def test_closing_the_app_before_the_audio_is_compressed_leaves_it_to_be_finished(self):
        with mock.patch("tacito.audio.compress", side_effect=Closed), self.assertRaises(Closed):
            process.process(self.d)
        self.assertEqual((storage.read_meta(self.d)["state"], process.pending()), ("transcribed", [self.d]))
        with mock.patch.object(transcribe, "transcribe", side_effect=AssertionError("it is already transcribed")):
            meta = process.process(self.d)
        self.assertEqual(sorted(meta["audio"]), ["me.m4a", "others.m4a"])
        self.assertFalse(os.path.exists(os.path.join(self.d, "me.wav")))

    def test_a_failed_transcription_is_an_error_and_not_an_unfinished_meeting(self):
        with (
            mock.patch.object(transcribe, "transcribe", side_effect=RuntimeError("no model")),
            self.assertRaises(process.TranscriptionFailed),
        ):
            process.process(self.d)
        meta = storage.read_meta(self.d)
        self.assertEqual((meta["state"], meta["error"], meta.get("unfinished")), ("error", "no model", None))

    def test_failed_transcriptions_do_not_use_up_the_retries_of_the_summary(self):
        storage.update_meta(self.d, lambda meta: meta.update(state="error", error="boom", retries=2))
        self.assertNotIn("retries", process.process(self.d))

    def test_a_meeting_without_its_audio_can_be_processed_again_from_its_transcript(self):
        process.process(self.d)
        for name in ("me.m4a", "others.m4a"):
            os.remove(os.path.join(self.d, name))
        self.assertEqual(process.process(self.d, force=True)["state"], "transcribed")

    def test_processing_a_note_again_leaves_it_as_a_note(self):
        for name in ("me.wav", "others.wav"):
            os.remove(os.path.join(self.d, name))
        self.write_notes()
        storage.update_meta(self.d, lambda meta: meta.update(state="notes", kind="notes"))
        self.assertEqual(process.process(self.d, force=True)["state"], "notes")


if __name__ == "__main__":
    unittest.main()
