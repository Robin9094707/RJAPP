"""Release 13.2: big reactions, nicknames, iOS version and temperature."""
import unittest
from Tests import test_server130 as base

server = base.server


class Server132Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server130Tests, name)

    def message(self, who=1, text='Hallo'):
        self.say(who, text); return next(m['id'] for m in self.call('/v1/chat', 0)['messages'] if m['payload'].get('text') == text)
    def react(self, who, key, emoji, **more): return self.call(f'/v1/chat/messages/{key}/react', who, 'POST', {'emoji': emoji, **more})['message']['reactions']
    def events(self, kind):
        with self.app.database.connect() as db: return [dict(r) for r in db.execute('SELECT * FROM events WHERE kind=? ORDER BY rowid', (kind,))]
    def nick(self, who, name): return self.call('/v1/nickname', who, 'POST', {'name': name})
    def partner(self, who): return self.call('/v1/bootstrap', who)['partners'][0]

    def test_super_waits_until_it_was_seen(self):
        key = self.message()
        before = self.call('/v1/chat', 1)
        self.assertTrue(self.react(0, key, '😂', super=True)[0]['super'])
        now = self.call('/v1/chat', 1)
        self.assertNotEqual(before['state'], now['state'])
        self.assertEqual([(x['record_id'], x['emoji']) for x in now['supers']], [(key, '😂')])
        self.assertEqual(self.call('/v1/chat', 0)['supers'], [])
        # The sender cannot mark it as seen, and neither does an older time.
        for who, at in ((0, now['supers'][0]['at']), (1, '2000-01-01T00:00:00Z')): self.assertFalse(self.call(f'/v1/chat/messages/{key}/super-seen', who, 'POST', {'at': at})['seen'])
        self.assertTrue(self.call(f'/v1/chat/messages/{key}/super-seen', 1, 'POST', {'at': now['supers'][0]['at']})['seen'])
        self.assertEqual(self.call('/v1/chat', 1)['supers'], [])
        self.assertTrue(self.react(0, key, '😂', super=True)[0]['super'])
        self.assertEqual(len(self.call('/v1/chat', 1)['supers']), 1)

    def test_super_notifies_once_and_a_small_one_replaces_it(self):
        key = self.message()
        self.react(0, key, '👍'); self.react(0, key, '👍', super=True); self.react(0, key, '👍', super=True)
        found = self.events('chat_reaction')
        self.assertEqual(len(found), 2); self.assertTrue(found[1]['body'].startswith('💥 Super-Reaktion: 👍 zu'))
        self.assertNotIn('super', self.react(0, key, '👍')[0])
        self.assertEqual(self.call('/v1/chat', 1)['supers'], [])
        self.react(0, key, '🔥', super=True); self.assertEqual(self.react(0, key, None), [])
        self.assertEqual(self.call('/v1/chat', 1)['supers'], [])

    def test_a_deleted_message_plays_nothing(self):
        key = self.message(); self.react(0, key, '🔥', super=True)
        self.call(f'/v1/chat/messages/{key}', 1, 'DELETE')
        self.assertEqual(self.call('/v1/chat', 1)['supers'], [])

    def test_nickname_is_only_for_the_one_who_gave_it(self):
        real, other = self.partner(0)['display_name'], self.partner(1)['display_name']
        self.assertNotIn('real_name', self.partner(0))
        self.assertEqual(self.nick(0, '  Mein   Bestie 🐻 ')['display_name'], 'Mein Bestie 🐻')
        self.assertEqual((self.partner(0)['display_name'], self.partner(0)['real_name']), ('Mein Bestie 🐻', real))
        self.assertEqual((self.partner(1)['display_name'], self.call('/v1/bootstrap', 1)['me']['display_name']), (other, real))
        self.assertEqual(self.error('/v1/nickname', 0, 'POST', {'name': 'x' * 25}), 400)
        self.assertEqual(self.nick(0, '')['display_name'], real); self.assertNotIn('real_name', self.partner(0))

    def test_notifications_use_it_but_never_change_words(self):
        real = self.partner(0)['display_name']; self.nick(0, 'Bärchen')
        self.say(1, f'{real} sagt hallo')
        event = self.events('record_chat')[-1]
        self.assertEqual((event['title'], event['body']), ('Bärchen', f'{real} sagt hallo'))
        a, b = (u['id'] for u in self.app.config['users'][:2])
        self.app.battery_changed(b, {}, {'battery_level': 9, 'battery_state': 'unplugged'})
        event = self.events('battery_low')[-1]
        self.assertIn('Bärchen', event['title']); self.assertNotIn(real, event['title'] + event['body'])
        self.assertEqual(self.app.notes.feed(a)['partner_name'], 'Bärchen')
        self.say(0, 'Und du?'); self.assertNotIn('Bärchen', self.events('record_chat')[-1]['title'])

    def test_ios_version_and_temperature(self):
        self.call('/v1/presence', 1, 'POST', {'ios_version': '27.3', 'thermal': 'fair', 'battery_level': 50})
        seen = self.partner(0)['presence']; self.assertEqual((seen['ios_version'], seen['thermal']), ('27.3', 'fair'))
        self.call('/v1/presence/location', 1, 'POST', {'latitude': 1.0, 'longitude': 2.0, 'thermal': 'serious', 'ios_version': 'böse'})
        seen = self.partner(0)['presence']; self.assertEqual((seen['ios_version'], seen['thermal']), ('27.3', 'serious'))
        self.call('/v1/presence', 1, 'POST', {'ios_version': 7, 'thermal': 'heiß'})
        seen = self.partner(0)['presence']; self.assertNotIn('thermal', seen); self.assertNotIn('ios_version', seen)

    def test_reception(self):
        self.call('/v1/presence', 1, 'POST', {'network_type': 'cellular', 'network_detail': '5G', 'link_quality': 'minimal', 'battery_level': 50})
        self.assertEqual(self.partner(0)['presence']['link_quality'], 'minimal')
        self.call('/v1/presence/location', 1, 'POST', {'latitude': 1.0, 'longitude': 2.0, 'network_type': 'wifi'})
        self.assertNotIn('link_quality', self.partner(0)['presence'])
        self.call('/v1/presence/location', 1, 'POST', {'latitude': 1.0, 'longitude': 2.0, 'network_type': 'wifi', 'link_quality': 'good'})
        self.assertEqual(self.partner(0)['presence']['link_quality'], 'good')
        self.call('/v1/presence', 1, 'POST', {'network_type': 'wifi', 'link_quality': 'super'})
        self.assertNotIn('link_quality', self.partner(0)['presence'])

    def test_a_message_in_its_own_colour(self):
        send = lambda key, color: ('/v1/chat/messages', 0, 'POST', {'id': key, 'text': 'Rot', 'color': color})
        import uuid
        key = str(uuid.uuid4()).upper()
        self.assertEqual(self.call(*send(key, '#FF5A5F,#d7263d'))['message']['payload']['color'], '#ff5a5f,#d7263d')
        self.assertEqual(self.call(f'/v1/chat/messages/{key}/edit', 0, 'POST', {'text': 'Neu'})['message']['payload']['color'], '#ff5a5f,#d7263d')
        for wrong in ('red', '#12345', '#123456,#123456,#123456', 7): self.assertEqual(self.error(*send(str(uuid.uuid4()).upper(), wrong)), 400)
        for flag in ('super_reactions_enabled', 'message_color_enabled', 'nickname_enabled'): self.assertTrue(self.call('/v1/bootstrap', 0)['features'][flag])


if __name__ == '__main__': unittest.main()
