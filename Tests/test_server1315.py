"""Release 13.15: nothing grows with the history, and a photo wish never stays open for ever."""
import json, unittest, uuid
from Tests import test_server131 as base

server = base.server


class Server1315Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)

    def wish(self, who=0, key=None, title='Bitte lächeln'): return self.call('/v1/photo-requests', who, 'POST', {'id': key or str(uuid.uuid4()).upper(), 'title': title})
    def cards(self, who=0): return [e for e in self.call('/v1/chat?events=1', who)['events'] if e['kind'] == 'photo_request' and not e.get('deleted')]

    def test_a_wish_that_ran_out_leaves_the_chat_as_well(self):
        old = self.wish(); self.assertEqual(len(self.cards()), 1)
        with self.app.database.connect() as db: db.execute("UPDATE records SET created_at='2020-01-01T00:00:00Z' WHERE id=?", (old['id'],))
        self.assertIsNone(self.call('/v1/photo-requests', 0)['outgoing'])
        self.assertEqual((self.cards(0), self.cards(1)), ([], []))
        self.wish(title='Neu'); self.assertEqual(len(self.cards(1)), 1)

    def test_a_new_wish_while_another_runs_out(self):
        old = self.wish()
        with self.app.database.connect() as db: db.execute("UPDATE records SET created_at='2020-01-01T00:00:00Z' WHERE id=?", (old['id'],))
        new = self.wish(title='Neu'); cards = self.cards()                       # one and the same step on the server
        self.assertEqual([c['refs'] for c in cards], [[new['id']]])

    def test_old_cards_are_closed_when_the_server_starts(self):
        old = self.wish()
        with self.app.database.connect() as db: db.execute("UPDATE records SET deleted_at='2024-01-01T00:00:00Z' WHERE id=?", (old['id'],))
        self.app.close_stale_wishes(); self.assertEqual(self.cards(), [])

    def test_the_same_wish_twice_is_one_and_it_can_be_deleted_for_both(self):
        key = str(uuid.uuid4()).upper(); self.wish(key=key); self.wish(key=key); self.assertEqual(len(self.cards(1)), 1)
        self.assertEqual(self.error(f'/v1/records/{key}', 1, 'DELETE'), 403)
        self.call(f'/v1/records/{key}', 0, 'DELETE'); self.assertEqual((self.cards(0), self.cards(1)), ([], []))

    def test_shelves_follow_every_change(self):
        keys = [self.say(0, f'https://example.com/{i}') for i in range(5)]
        ids = [m['id'] for m in self.call('/v1/chat', 0)['messages']]
        first = self.call('/v1/chat/shared?kind=links', 0)['messages']; self.assertEqual(len(first), 5)
        rest = self.call(f"/v1/chat/shared?kind=links&before={first[1]['id']}", 0)['messages']
        self.assertEqual([m['id'] for m in rest], [m['id'] for m in first[2:]])
        self.call(f'/v1/chat/messages/{ids[0]}/edit', 0, 'POST', {'text': 'ohne'})
        self.assertEqual(len(self.call('/v1/chat/shared?kind=links', 0)['messages']), 4)

    def test_registers_are_right_after_a_start_on_an_old_database(self):
        for i in range(4): self.say(0, f'https://example.com/{i}')
        with self.app.database.connect() as db:
            before = [tuple(r) for r in db.execute('SELECT * FROM chat_shelf ORDER BY 1,2,3')]
            for name in [r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='trigger' AND name LIKE 'reg_%'")]: db.execute(f'DROP TRIGGER {name}')
            for table in ('chat_shelf', 'record_media', 'tallies'): db.execute(f'DROP TABLE {table}')
            self.app.database.upgrade_registers(db)
            self.assertEqual([tuple(r) for r in db.execute('SELECT * FROM chat_shelf ORDER BY 1,2,3')], before); self.assertEqual(len(before), 4)

    def test_archives_say_how_much_there_is(self):
        self.assertEqual(self.call('/v1/farts?limit=1', 0)['total'], 0)


if __name__ == '__main__': unittest.main()
