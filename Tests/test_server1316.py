"""Release 13.16: formatted words, hidden words that stay hidden, and naps."""
import datetime as dt, json, unittest, uuid
from Tests import test_server131 as base

server = base.server
def later(**k): return server.iso(server.utc_now() + dt.timedelta(**k))


class Server1316Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)

    def post(self, text, formats, who=0):
        return self.call('/v1/chat/messages', who, 'POST', {'id': str(uuid.uuid4()).upper(), 'text': text, 'formats': formats})
    def last(self, who=1): return self.call('/v1/chat', who)['messages'][-1]
    def nap(self, what, who=0, **body): return self.call('/v1/chat/nap/' + what, who, 'POST', body)
    def seen(self, who=1): return self.call('/v1/chat/nap', who)['theirs']
    def presence(self, who=1):
        parts = self.call('/v1/bootstrap', who)
        return parts['partners'][0].get('presence') or {}
    def set_nap(self, **values):
        with self.app.database.connect() as db:
            for key, value in values.items(): db.execute(f'UPDATE naps SET {key}=? WHERE user_id=?', (value, self.app.config['users'][0]['id']))
    def told(self, who=1):
        with self.app.database.connect() as db: return [r[0] for r in db.execute("SELECT title FROM events WHERE target_id=? AND kind='nap' ORDER BY rowid", (self.app.config['users'][who]['id'],))]

    def test_formats_reach_the_other_one(self):
        self.post('Hallo 🫶 du', [{'at': 0, 'count': 5, 'weight': 'bold', 'color': '#FF2D78'}, {'at': 9, 'count': 2, 'effect': 'wave'}])
        formats = self.last()['payload']['formats']
        self.assertEqual([(f['at'], f['count']) for f in formats], [(0, 5), (9, 2)]); self.assertEqual(formats[0]['color'].lower(), '#ff2d78')

    def test_wrong_formats_are_refused(self):
        for bad in ([{'at': 0, 'count': 99, 'weight': 'bold'}], [{'at': -1, 'count': 2, 'weight': 'bold'}], [{'at': 2, 'count': 2, 'weight': 'bold'}, {'at': 0, 'count': 2, 'weight': 'bold'}], 'bold'):
            with self.subTest(bad=bad): self.assertEqual(self.error('/v1/chat/messages', 0, 'POST', {'id': str(uuid.uuid4()).upper(), 'text': 'Hallo', 'formats': bad}), 400)
        # A look from a newer app is left out, the words arrive. Something that should be hidden stays hidden.
        self.post('Hallo', [{'at': 0, 'count': 2, 'weight': 'fat', 'color': 'red', 'script': 'x'}, {'at': 2, 'count': 2, 'cover': 'new'}])
        self.assertEqual(self.last()['payload']['formats'], [{'at': 2, 'count': 2, 'cover': 'tap'}])

    def test_hidden_words_are_told_nowhere(self):
        self.post('Ich habe Kuchen gekauft', [{'at': 9, 'count': 6, 'cover': 'tap'}])
        with self.app.database.connect() as db: rows = [dict(r) for r in db.execute("SELECT title,body FROM events")]
        self.assertTrue(rows); self.assertNotIn('Kuchen', json.dumps(rows, ensure_ascii=False))
        self.assertEqual(self.call('/v1/chat/search?q=Kuchen', 1)['messages'], [])
        self.assertEqual(len(self.call('/v1/chat/search?q=gekauft', 1)['messages']), 1)

    def test_both_see_a_nap_and_it_is_quiet(self):
        mine = self.nap('start', until=later(hours=2))['mine']
        self.assertEqual((mine['kind'], mine['quiet'], self.seen()['kind']), ('nap', True, 'nap'))
        presence = self.presence(); self.assertEqual(presence['nap']['kind'], 'nap')
        self.assertEqual(presence['quiet']['label'], 'Macht ein Nickerchen')            # apps before 13.16 see this
        self.assertEqual(len(self.told()), 1)
        self.nap('start', kind='rest', until=later(hours=1)); self.assertEqual((self.seen()['kind'], len(self.told())), ('rest', 1))
        self.nap('end'); self.assertIsNone(self.seen()); self.assertNotIn('quiet', self.presence())

    def test_four_hours_at_most(self):
        self.assertEqual(self.error('/v1/chat/nap/start', 0, 'POST', {'until': later(hours=4, minutes=5)}), 400)
        self.assertEqual(self.error('/v1/chat/nap/start', 0, 'POST', {'until': later(hours=-1)}), 400)
        self.assertEqual(self.error('/v1/chat/nap/start', 0, 'POST', {}), 400)
        self.assertEqual(self.error('/v1/chat/nap/move', 0, 'POST', {'until': later(hours=1)}), 409)
        self.nap('start', until=later(hours=4)); self.assertEqual(self.error('/v1/chat/nap/move', 0, 'POST', {'until': later(hours=5)}), 400)

    def test_it_ends_by_itself(self):
        self.nap('start', until=later(hours=1), note='Ich schlafe'); self.assertEqual(self.call('/v1/chat/notice', 1)['theirs']['text'], 'Ich schlafe')
        self.set_nap(until=later(minutes=-1)); self.assertIsNone(self.seen()); self.assertNotIn('nap', self.presence())

    def test_awake_takes_the_note_along_but_never_another_one(self):
        self.nap('start', until=later(hours=1), note='Ich schlafe'); self.nap('move', until=later(hours=2))
        self.set_nap(since=later(minutes=-50)); self.nap('end')
        self.assertIsNone(self.call('/v1/chat/notice', 1)['theirs']); self.assertIn('wieder wach', self.told()[-1])
        self.call('/v1/chat/notice/set', 0, 'POST', {'text': 'Bin krank'}); self.nap('start', until=later(hours=1), note='Ich schlafe'); self.nap('end')
        self.assertEqual(self.call('/v1/chat/notice', 1)['theirs']['text'], 'Bin krank')

    def test_switching_the_quiet_off_ends_it_and_another_end_keeps_it(self):
        self.nap('start', until=later(hours=1)); self.call('/v1/quiet', 0, 'POST', {'until': ''}); self.assertIsNone(self.seen())
        self.nap('start', until=later(hours=1)); self.call('/v1/quiet', 0, 'POST', {'until': later(hours=6)})
        self.assertEqual((self.seen()['quiet'], self.presence()['quiet']['label']), (False, 'Ruhezeit'))

    def test_the_longer_quiet_counts(self):
        self.call('/v1/quiet', 0, 'POST', {'until': later(hours=9)}); self.nap('start', until=later(hours=1))
        self.assertEqual(self.presence()['quiet']['label'], 'Ruhezeit'); self.nap('end'); self.assertIn('quiet', self.presence())

    def test_the_watch_only_speaks_when_it_may(self):
        self.nap('auto', on=False); self.nap('sense', asleep=True, at=later(minutes=-20)); self.assertIsNone(self.seen())
        self.assertTrue(self.nap('auto', on=True)['auto']); self.nap('sense', asleep=True, at=later(minutes=-20))
        seen = self.seen(); self.assertEqual((seen['kind'], seen['source'], seen['quiet'], seen['asleep']), ('sleep', 'watch', False, True))
        self.assertNotIn('quiet', self.presence()); self.assertEqual(self.told(), [])
        self.nap('sense', asleep=False, at=later(seconds=0)); self.assertIsNone(self.seen()); self.assertEqual(self.told(), [])
        self.nap('sense', asleep=True, at=later(minutes=-10)); self.assertIsNone(self.seen())   # older than "awake"
        self.nap('auto', on=True); self.nap('auto', on=False); self.assertFalse(self.call('/v1/chat/nap', 0)['auto'])

    def test_the_watch_confirms_and_ends_a_nap_by_hand(self):
        self.nap('auto', on=True); self.nap('start', until=later(hours=2)); self.nap('sense', asleep=True, at=later(seconds=0))
        self.assertTrue(self.seen()['asleep']); self.nap('sense', asleep=False, at=later(seconds=0)); self.assertIsNotNone(self.seen())   # only just lay down
        self.set_nap(since=later(minutes=-40)); self.nap('sense', asleep=False, at=later(seconds=0)); self.assertIsNone(self.seen()); self.assertIn('wieder wach', self.told()[-1])

    def test_a_waiting_chat_hears_of_it(self):
        state = self.call('/v1/chat?after=0&state=x', 1).get('state')
        before = self.call('/v1/chat?live=1&after=0', 1); self.nap('start', until=later(hours=1)); after = self.call('/v1/chat?live=1&after=0', 1)
        self.assertNotEqual(json.dumps(before, sort_keys=True), json.dumps(after, sort_keys=True))


if __name__ == '__main__': unittest.main()
