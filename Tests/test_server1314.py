"""Release 13.14: many new effects, effects somebody makes up, and favourites."""
import unittest, uuid
from Tests import test_server131 as base

server = base.server


class Server1314Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)
    LOOK = {'name': 'Mein Regen', 'signs': ['🐷', '💗'], 'colors': ['#FF5A8A'], 'motion': 'rain', 'light': 'jelly', 'backdrop': 'tint', 'amount': 0.7, 'size': 0.4, 'speed': 0.5, 'seconds': 4}
    LINE = {'color': '#FF0000', 'width': 20, 'points': [0, 0, 500, 500, 1000, 1000]}

    def save(self, who=0, key=None, **look): return self.call('/v1/chat/effects/save', who, 'POST', {'id': key or str(uuid.uuid4()), 'look': self.LOOK | look})
    def send(self, who=0, **body): return self.call('/v1/chat/messages', who, 'POST', {'id': str(uuid.uuid4()), 'text': 'Hallo'} | body)['message']['payload']

    def test_all_new_effects_can_be_sent(self):
        self.assertTrue(self.call('/v1/bootstrap', 0)['features']['effects_enabled'])
        for effect in ('cupid', 'iloveyou', 'forever', 'heartrain', 'magnet', 'snuggle', 'blanket', 'bearhug', 'cocoa', 'purr', 'goodnight', 'pummel', 'bacon', 'poke', 'pillows', 'ducks', 'snacks', 'disco', 'rainbow', 'meadow'):
            self.assertEqual(self.send(effect=effect)['effect'], effect)
        self.assertEqual(self.error('/v1/chat/messages', 0, 'POST', {'id': str(uuid.uuid4()), 'text': 'x', 'effect': 'nothing'}), 400)

    def test_own_effects_are_saved_changed_and_deleted(self):
        key = str(uuid.uuid4()).upper(); own = self.save(key=key)['own']
        self.assertEqual((own[0]['id'], own[0]['look']['colors'], own[0]['look']['signs']), (key, ['#ff5a8a'], ['🐷', '💗']))
        self.assertEqual([e['look']['name'] for e in self.save(key=key, name='Anders')['own']], ['Anders'])
        self.assertEqual(self.call('/v1/chat/effects', 1)['own'], [])                       # everybody has their own
        self.assertEqual(self.error('/v1/chat/effects/save', 1, 'POST', {'id': key, 'look': self.LOOK}), 403)
        self.call('/v1/chat/effects/delete', 1, 'POST', {'id': key}); self.assertEqual(len(self.call('/v1/chat/effects', 0)['own']), 1)
        self.assertEqual(self.call('/v1/chat/effects/delete', 0, 'POST', {'id': key})['own'], [])

    def test_a_sent_effect_outlives_its_original(self):
        key = str(uuid.uuid4()); self.save(key=key, lines=[self.LINE])
        sent = self.send(effect='custom', custom_effect=self.LOOK | {'lines': [self.LINE]})
        self.call('/v1/chat/effects/delete', 0, 'POST', {'id': key})
        self.assertEqual(sent['custom_effect']['lines'][0]['points'], self.LINE['points'])
        seen = self.call('/v1/chat?after=0', 1)['messages'][-1]['payload']; self.assertEqual(seen['custom_effect']['name'], 'Mein Regen')

    def test_an_edited_message_keeps_its_effect(self):
        key = str(uuid.uuid4()); self.send(id=key, effect='custom', custom_effect=self.LOOK)
        edited = self.call(f'/v1/chat/messages/{key}/edit', 0, 'POST', {'text': 'Neu'})['message']['payload']
        self.assertEqual((edited['text'], edited['custom_effect']['name']), ('Neu', 'Mein Regen'))

    def test_wrong_looks_are_refused(self):
        bad = [{'signs': []}, {'signs': ['x'] * 7}, {'signs': ['a\nb']}, {'signs': ['x' * 17]}, {'colors': []}, {'colors': ['rot']}, {'colors': ['#ffffff'] * 4}, {'motion': 'away'}, {'motion': []}, {'light': 3}, {'seconds': 'lang'}, {'speed': True},
               {'lines': [{'color': '#ff0000', 'width': 20, 'points': [1]}]}, {'lines': [self.LINE | {'points': [0, 1001]}]}, {'lines': [self.LINE | {'width': 500}]}, {'lines': [self.LINE] * 41}, {'lines': [self.LINE | {'points': [5] * 2402}]}]
        for look in bad:
            with self.subTest(look=str(look)[:60]): self.assertEqual(self.error('/v1/chat/effects/save', 0, 'POST', {'id': str(uuid.uuid4()), 'look': self.LOOK | look}), 400)
        self.assertEqual(self.error('/v1/chat/messages', 0, 'POST', {'id': str(uuid.uuid4()), 'text': 'x', 'effect': 'custom'}), 400)
        self.assertEqual(self.save(seconds=90)['own'][0]['look']['seconds'], 7)
        self.assertEqual(self.save(signs=['👩‍❤️‍👨'])['own'][0]['look']['signs'], ['👩‍❤️‍👨'])

    def test_favourites(self):
        love = lambda effect, on=True, who=0: self.call('/v1/chat/effects/favorite', who, 'POST', {'effect': effect, 'on': on})['favorites']
        self.assertEqual(love('pummel'), ['pummel']); love('pummel'); self.assertEqual(love('hearts'), ['pummel', 'hearts'])
        self.assertEqual(self.call('/v1/chat/effects', 1)['favorites'], [])
        self.assertEqual(love('pummel', False), ['hearts'])
        key = str(uuid.uuid4()).upper(); self.save(key=key); self.assertEqual(love('own:' + key)[-1], 'own:' + key)
        for wrong in ('custom', 'nothing', 'own:' + str(uuid.uuid4()).upper()): self.assertEqual(self.error('/v1/chat/effects/favorite', 0, 'POST', {'effect': wrong, 'on': True}), 400)
        self.assertEqual(self.error('/v1/chat/effects/favorite', 1, 'POST', {'effect': 'own:' + key, 'on': True}), 400)
        self.assertEqual(self.call('/v1/chat/effects/delete', 0, 'POST', {'id': key})['favorites'], ['hearts'])


if __name__ == '__main__': unittest.main()
