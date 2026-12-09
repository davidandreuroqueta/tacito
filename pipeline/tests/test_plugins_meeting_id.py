import hashlib
import os
import stat
import tempfile
import unittest
from unittest import mock

import support

from tacito import config
from tacito.plugins import meeting_id


class MeetingIdTests(support.IsolatedCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.data = os.path.join(tmp.name, "data")
        patch = mock.patch.dict(config.current()["plugins"], {"data": self.data})
        patch.start()
        self.addCleanup(patch.stop)
        self.key = os.path.join(self.data, meeting_id.MEETING_ID_KEY)

    def test_the_id_is_stable_and_differs_per_plugin_and_meeting(self):
        first = meeting_id.opaque_meeting_id("2026-03-02_1000_Weekly", "a")
        self.assertEqual(meeting_id.opaque_meeting_id("2026-03-02_1000_Weekly", "a"), first)
        self.assertNotEqual(meeting_id.opaque_meeting_id("2026-03-02_1000_Weekly", "b"), first)
        self.assertNotEqual(meeting_id.opaque_meeting_id("2026-03-03_1000_Weekly", "a"), first)
        self.assertEqual(len(first), meeting_id.OPAQUE_ID_CHARS)

    def test_an_unsalted_hash_does_not_recover_the_folder_name(self):
        guess = hashlib.sha256(b"a\x002026-03-02_1000_Weekly").hexdigest()[: meeting_id.OPAQUE_ID_CHARS]
        self.assertNotEqual(meeting_id.opaque_meeting_id("2026-03-02_1000_Weekly", "a"), guess)

    def test_the_key_is_private_to_the_user_and_kept_across_runs(self):
        first = meeting_id.opaque_meeting_id("m", "a")
        self.assertEqual(stat.S_IMODE(os.stat(self.key).st_mode), 0o600)
        self.assertEqual(len(meeting_id.meeting_id_key()), meeting_id.MEETING_ID_KEY_BYTES)
        self.assertEqual(meeting_id.opaque_meeting_id("m", "a"), first)
        self.assertEqual([n for n in os.listdir(self.data)], [meeting_id.MEETING_ID_KEY])

    def test_a_truncated_key_is_replaced(self):
        os.makedirs(self.data)
        with open(self.key, "wb") as f:
            f.write(b"short")
        self.assertEqual(len(meeting_id.meeting_id_key()), meeting_id.MEETING_ID_KEY_BYTES)

    def test_a_key_created_by_another_process_wins(self):
        other = b"k" * meeting_id.MEETING_ID_KEY_BYTES
        real_link = os.link

        def raced(src, dst):
            with open(dst, "wb") as f:
                f.write(other)
            real_link(src, dst)

        with mock.patch.object(meeting_id.os, "link", raced):
            self.assertEqual(meeting_id.meeting_id_key(), other)


if __name__ == "__main__":
    unittest.main()
