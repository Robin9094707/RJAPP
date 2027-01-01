"""Release 13.13: the note that opens over the chat, topics that can be tidied, and the album page by page."""
import datetime as dt
import unittest
from unittest.mock import patch
from Tests import test_server131 as base

server = base.server


class Server1313Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)

    def note(self, who=0, **body): return self.call('/v1/chat/notice/set', who, 'POST', {'text': 'Ich schlafe gerade'} | body)
    def later(self, **delta): return patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(**delta))
    def until(self, **delta): return server.iso(server.utc_now() + dt.timedelta(**delta))

    # The note

    def test_both_see_the_note_and_it_can_be_taken_back(self):
        self.assertTrue(self.call('/v1/bootstrap', 0)['features']['notice_enabled'])
        mine = self.note(hold=5, repeats=True)['mine']
        self.assertEqual((mine['text'], mine['hold'], mine['repeats'], mine['until'], mine['seen_at']), ('Ich schlafe gerade', 5, True, None, None))
        theirs = self.call('/v1/chat/notice', 1); self.assertEqual(theirs['theirs']['id'], mine['id']); self.assertIsNone(theirs['mine'])
        self.call('/v1/chat/notice/clear', 0, 'POST', {})
        self.assertEqual(self.call('/v1/chat/notice', 1), {'mine': None, 'theirs': None})

    def test_both_at_the_same_time(self):
        self.note(0, text='Nickerchen'); both = self.note(1, text='Mir geht es nicht gut')
        self.assertEqual((both['mine']['text'], both['theirs']['text']), ('Mir geht es nicht gut', 'Nickerchen'))

    def test_seen_counts_only_for_the_note_that_was_shown(self):
        first = self.note()['mine']['id']; self.call('/v1/chat/notice/seen', 1, 'POST', {'id': first})
        self.assertEqual(self.call('/v1/chat/notice', 0)['mine']['seen_count'], 1)
        self.assertEqual(self.note(hold=0, until=self.until(hours=2))['mine']['id'], first)      # only the end is different
        self.assertEqual(self.call('/v1/chat/notice', 0)['mine']['seen_count'], 1)
        second = self.note(text='Jetzt etwas anderes')['mine']; self.assertNotEqual(second['id'], first); self.assertIsNone(second['seen_at'])
        self.call('/v1/chat/notice/seen', 1, 'POST', {'id': first}); self.assertIsNone(self.call('/v1/chat/notice', 0)['mine']['seen_at'])
        self.call('/v1/chat/notice/seen', 0, 'POST', {'id': second['id']}); self.assertIsNone(self.call('/v1/chat/notice', 0)['mine']['seen_at'])

    def test_it_ends_by_itself(self):
        self.note(until=self.until(minutes=30)); self.assertIsNotNone(self.call('/v1/chat/notice', 1)['theirs'])
        with self.later(minutes=31): self.assertIsNone(self.app.notice.answer(self.other)['theirs'])

    def test_together_with_the_quiet_time(self):
        self.assertEqual(self.error('/v1/chat/notice/set', 0, 'POST', {'text': 'Ruhe', 'with_quiet': True}), 409)
        self.call('/v1/quiet', 0, 'POST', {'until': self.until(hours=1)})
        self.assertTrue(self.note(with_quiet=True)['mine']['with_quiet'])
        self.call('/v1/quiet', 0, 'POST', {'until': self.until(hours=3)})
        self.assertGreater(self.call('/v1/chat/notice', 1)['theirs']['until'], self.until(hours=2))
        self.call('/v1/quiet', 0, 'POST', {'until': None}); self.assertIsNone(self.call('/v1/chat/notice', 1)['theirs'])
        # Without the link the note has nothing to do with the quiet time.
        self.call('/v1/quiet', 0, 'POST', {'until': self.until(hours=1)}); self.note(); self.call('/v1/quiet', 0, 'POST', {'until': None})
        self.assertIsNotNone(self.call('/v1/chat/notice', 1)['theirs'])

    def test_wrong_wishes_are_refused(self):
        for wrong in ({'text': ''}, {'text': 'x' * 201}, {'hold': 9}, {'hold': True}, {'repeats': 'ja'}, {'until': self.until(days=9)}, {'until': self.until(hours=-1)}):
            self.assertEqual(self.error('/v1/chat/notice/set', 0, 'POST', {'text': 'Hallo'} | wrong), 400, wrong)
        self.assertEqual(self.error('/v1/chat/notice/nix', 0, 'POST', {}), 404)

    def test_the_chat_brings_it_along_at_once(self):
        first = self.call('/v1/chat?after=0&live=x.y', 1); marks = ','.join(f'{k}.{v}' for k, v in first['live_marks'].items())
        self.assertNotIn('notice', self.call(f'/v1/chat?after={first["seq"]}&live={marks}', 1)['live'])
        self.note(); self.assertEqual(self.call(f'/v1/chat?after={first["seq"]}&live={marks}', 1)['live']['notice']['theirs']['text'], 'Ich schlafe gerade')
        self.assertNotIn('live', self.call('/v1/chat?after=0', 1))      # an older app

    # Topics

    def tag(self, message, *names): return self.call(f'/v1/chat/messages/{message}/tags', 0, 'POST', {'tags': list(names)})
    def names(self): return {t['name']: t['count'] for t in self.call('/v1/chat/tags', 1)['tags']}

    def test_topics_get_a_new_name_or_become_one(self):
        one, two = self.say(0, 'eins')['id'], self.say(0, 'zwei')['id']; self.tag(one, 'Urlaub', 'Meer'); self.tag(two, 'Urlaub')
        self.assertEqual(self.call('/v1/chat/tags/rename', 1, 'POST', {'name': 'Urlaub', 'to': 'Reisen'})['name'], 'Reisen'); self.assertEqual(self.names(), {'Reisen': 2, 'Meer': 1})
        self.call('/v1/chat/tags/rename', 0, 'POST', {'name': 'Meer', 'to': 'reisen'}); self.assertEqual(self.names(), {'Reisen': 2})
        self.call('/v1/chat/tags/rename', 0, 'POST', {'name': 'Reisen', 'to': 'REISEN'}); self.assertEqual(self.names(), {'REISEN': 2})
        self.assertEqual(self.error('/v1/chat/tags/rename', 0, 'POST', {'name': 'Fehlt', 'to': 'Neu'}), 404)
        self.assertEqual(self.error('/v1/chat/tags/rename', 0, 'POST', {'name': 'REISEN', 'to': ''}), 400)

    def test_deleting_a_topic_keeps_every_message(self):
        one = self.say(0, 'bleibt')['id']; self.tag(one, 'Weg', 'Bleibt')
        self.call('/v1/chat/tags/delete', 1, 'POST', {'name': 'Weg'}); self.assertEqual(self.names(), {'Bleibt': 1})
        self.assertIn(one.upper(), [m['id'].upper() for m in self.call('/v1/chat', 1)['messages']])

    # The album

    def album(self, count, who=0):
        with self.app.database.connect() as db:
            for n in range(count):
                db.execute("INSERT INTO love_notes VALUES(?,?,?,?,?,?,?,?,NULL)", (str(server.uuid.uuid4()).upper(), [self.user, self.other][who], [self.other, self.user][who], 'text', '', f'{who}-{n}', None, server.iso(server.utc_now() - dt.timedelta(minutes=n + 5))))

    def test_the_album_comes_page_by_page(self):
        self.album(70); self.album(5, 1); seen, before = [], ''
        while True:
            page = self.call(f'/v1/love-notes?limit=30&before={before}', 1); seen += [n['id'] for n in page['notes']]; self.assertEqual(page['total'], 75)
            if not page['has_more']: break
            before = seen[-1]
        self.assertEqual((len(seen), len(set(seen))), (75, 75))
        self.assertEqual(self.call('/v1/love-notes?limit=60&whose=mine', 1)['total'], 5); self.assertEqual(self.call('/v1/love-notes?limit=60&whose=theirs', 1)['total'], 70)
        old = self.call('/v1/love-notes', 1); self.assertEqual(list(old), ['notes'])
        self.assertEqual(self.error('/v1/love-notes?limit=5&whose=x', 1), 400)

    def test_same_moment_is_never_skipped(self):
        self.album(9)
        with self.app.database.connect() as db: db.execute("UPDATE love_notes SET created_at=?", (server.iso_now(),))
        first = self.call('/v1/love-notes?limit=4', 0); rest = self.call(f"/v1/love-notes?limit=20&before={first['notes'][-1]['id']}", 0)
        self.assertEqual(len({n['id'] for n in first['notes'] + rest['notes']}), 9)

    def test_clearing_the_album(self):
        self.album(6); self.album(4, 1)
        pick = [n['id'] for n in self.call('/v1/love-notes?limit=2', 0)['notes']]
        self.assertEqual(self.call('/v1/love-notes/clear', 0, 'POST', {'ids': pick})['deleted'], 2)
        self.assertEqual(self.error('/v1/love-notes/clear', 0, 'POST', {}), 400); self.assertEqual(self.error('/v1/love-notes/clear', 0, 'POST', {'ids': []}), 400)
        left = self.call('/v1/love-notes?limit=60&whose=mine', 0)['total']
        self.assertEqual(self.call('/v1/love-notes/clear', 0, 'POST', {'whose': 'mine'})['deleted'], left)
        self.assertEqual(self.call('/v1/love-notes/clear', 0, 'POST', {'whose': 'all', 'until': self.until(days=-1)})['deleted'], 0)
        self.call('/v1/love-notes/clear', 0, 'POST', {'whose': 'all', 'until': self.until()}); self.assertEqual(self.call('/v1/love-notes?limit=5', 1)['total'], 0)


if __name__ == '__main__': unittest.main()
