import support

from tacito import model_reply


class ParseModelJsonTests(support.IsolatedCase):
    def test_object_alone(self):
        self.assertEqual(model_reply.parse_model_json('{"a": 1}'), {"a": 1})

    def test_object_inside_prose_and_fence(self):
        out = 'Here it is:\n```json\n{"a": {"b": 2}}\n```\nDone.'
        self.assertEqual(model_reply.parse_model_json(out), {"a": {"b": 2}})

    def test_trailing_text_with_braces_is_ignored(self):
        out = '{"sections": [{"title": "x"}]}\n\nNote: the {notes} were screenshots {sic}.'
        self.assertEqual(model_reply.parse_model_json(out), {"sections": [{"title": "x"}]})

    def test_second_object_after_the_first_is_ignored(self):
        self.assertEqual(model_reply.parse_model_json('{"a": 1}\n{"a": 2}'), {"a": 1})

    def test_truncated_reply_raises_instead_of_returning_a_nested_object(self):
        with self.assertRaises(ValueError):
            model_reply.parse_model_json('{"sections": [{"title": "x"}')

    def test_no_object_raises(self):
        for out in ("", "no json here", "[1, 2]", "{not json}"):
            with self.subTest(out=out), self.assertRaises(ValueError):
                model_reply.parse_model_json(out)
