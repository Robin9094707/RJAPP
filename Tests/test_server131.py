"""Release 13.1: who is really offline, what is around both iPhones, and the screen time."""
import datetime as dt
import time
import unittest
import urllib.request
from unittest.mock import patch
from Tests import test_server130 as base

server = base.server


class Server131Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server130Tests, name)

    def later(self, seconds):
        """The clock of the life signs only; everybody stays as silent as they are."""
        self.clock = getattr(self, 'clock', server.utc_now()) + dt.timedelta(seconds=seconds)
        self.app.life.now = lambda: self.clock

    def begin(self):
        self.enable_apns(); self.register(1)
        self.app.life.started -= dt.timedelta(days=1)
        self.a, self.b = (u['id'] for u in self.app.config['users'][:2])
        self.sent = []
        def deliver(user, token, environment, payload, **more): self.sent.append((user, payload)); return self.status, ''
        self.status = '200'
        change = patch.object(self.app.apns, 'deliver', deliver); change.start(); self.addCleanup(change.stop)
        self.later(0); self.app.life.seen(self.b, confirmed=True, answered=True); self.app.life.seen(self.a)
        self.later(1300); self.app.life.seen(self.b); self.app.life.seen(self.a)
    def unheard(self): self.app.life.pushed(self.b); self.later(70); self.app.life.pushed(self.b)
    def away(self): return self.app.life.offline(self.b)
    def look(self):
        self.app.life.seen(self.a)
        with patch('threading.Thread', Now): self.app.life.tick()
    def probes(self): return [p for u, p in self.sent if p.get('rj_event_kind') == 'heartbeat']

    def test_silence_alone_is_not_offline(self):
        self.begin(); self.later(7 * 3600)
        self.assertIsNone(self.away())
        self.assertNotIn('offline', self.call('/v1/bootstrap', 0)['partners'][0]['presence'] or {})
        self.assertTrue(self.call('/v1/bootstrap', 0)['features']['offline_enabled'])

    def test_unconfirmed_message_proves_it_quickly_and_any_sign_ends_it(self):
        self.begin(); self.later(200); self.app.life.pushed(self.b)
        self.later(30); self.look(); self.assertEqual(len(self.probes()), 1); self.assertIsNone(self.away())
        self.later(65); self.assertFalse(self.away()['sure'])
        self.app.life.pushed(self.b); self.later(95); found = self.away(); self.assertTrue(found['sure'])
        self.assertEqual(found['since'], server.iso(self.app.life.states[self.b]['seen']))
        state = self.call('/v1/chat', 0); self.assertTrue(state['offline']['sure'])
        self.assertTrue(self.call('/v1/bootstrap', 0)['partners'][0]['presence']['offline']['sure'])
        self.assertTrue(self.call('/v1/presence/partner', 0)['presence']['offline']['sure'])
        self.call('/v1/activity', 1, 'POST', {'mode': 'background'})
        self.assertIsNone(self.away()); self.assertIsNone(self.call('/v1/chat', 0)['offline'])
        self.assertNotEqual(state['state'], self.call('/v1/chat', 0)['state'])

    def test_a_real_message_goes_through_the_notification(self):
        self.begin(); self.say(0, 'Bist du da?')
        for _ in range(100):
            if self.app.life.states[self.b]['message']: break
            time.sleep(0.05)
        payload = next(p for u, p in self.sent if 'rj_delivered' in p); path = '/widget/' + payload['rj_delivered'].split('/widget/')[1]
        self.assertIsNotNone(self.app.life.states[self.b]['message'])
        self.later(100); self.app.life.pushed(self.b); self.later(600); self.assertTrue(self.away()['sure'])
        urllib.request.urlopen(urllib.request.Request(self.base + path, b'{}', {'Content-Type': 'application/json'}), timeout=10).close()
        self.assertIsNone(self.away())

    def test_without_notifications_or_older_app_a_message_proves_nothing(self):
        self.begin(); self.app.life.states[self.b]['confirmed'] = None
        self.unheard(); self.later(3600); self.assertIsNone(self.away())
        self.app.life.states[self.b]['confirmed'] = self.clock; self.assertTrue(self.away())
        with self.app.database.connect() as db: db.execute("INSERT OR REPLACE INTO presence(user_id,payload,updated_at) VALUES(?,?,?)", (self.b, '{"permissions":{"notifications":false}}', server.iso_now()))
        self.assertIsNone(self.away())

    def test_quiet_questions(self):
        self.begin(); self.later(400); self.look(); self.assertEqual(self.probes(), [])
        self.later(100); self.look(); self.assertEqual(len(self.probes()), 1)
        self.look(); self.assertEqual(len(self.probes()), 1)
        self.later(220); self.look(); self.assertEqual(len(self.probes()), 2); self.assertIsNone(self.away())
        # iOS does not even pass them on to an app that was swiped away: they prove nothing.
        self.later(200); self.assertIsNone(self.away())
        # An answer clears everything and gives iOS a rest.
        self.assertIn('/alive', self.probes()[0]['rj_alive'])
        self.app.life.seen(self.b, answered=True); self.assertIsNone(self.away())
        self.later(700); self.look(); self.assertEqual(len(self.probes()), 2)
        self.later(700); self.look(); self.assertEqual(len(self.probes()), 3)

    def test_questions_only_count_when_apple_took_them_and_low_power_waits(self):
        self.begin(); self.status = '0'
        for _ in range(5): self.later(500); self.look()
        self.assertEqual(self.app.life.states[self.b]['probes'], []); self.assertIsNone(self.away())
        self.status = '200'
        for _ in range(3): self.later(500); self.look()
        self.app.life.pushed(self.b); self.later(100); self.assertFalse(self.away()['sure'])
        with self.app.database.connect() as db: db.execute("INSERT OR REPLACE INTO presence(user_id,payload,updated_at) VALUES(?,?,?)", (self.b, '{"low_power_mode":true}', server.iso_now()))
        self.assertIsNone(self.away())

    def test_last_words_of_a_battery_and_the_reason_afterwards(self):
        self.begin()
        for level in (40, 5, 3, 2, 1): self.call('/v1/presence', 1, 'POST', {'battery_level': level, 'battery_state': 'unplugged'})
        with self.app.database.connect() as db: told = [r[0] for r in db.execute("SELECT title FROM events WHERE kind='battery_low' ORDER BY rowid")]
        self.assertEqual(len(told), 2); self.assertIn('gleich weg', told[0]); self.assertIn(self.app.user_by_id(self.b)['display_name'], told[1])
        self.later(400); self.app.life.pushed(self.b); self.later(400); self.assertEqual(self.away()['reason'], 'battery')
        with self.app.database.connect() as db: db.execute("UPDATE presence SET payload=json_set(payload,'$.battery_state','charging') WHERE user_id=?", (self.b,))
        self.assertIsNone(self.away()); self.app.life.pushed(self.b); self.later(100); self.assertNotIn('reason', self.away())

    def test_nobody_watching_means_no_questions_and_a_restart_is_not_their_fault(self):
        self.begin(); self.later(5000); self.app.life.tick(); self.assertEqual(self.probes(), [])
        self.unheard(); self.app.life.started = self.clock; self.later(30); self.assertIsNone(self.away())
        self.later(400); self.assertTrue(self.away()['sure'])

    def test_signs_survive_a_restart(self):
        self.begin(); again = server.LifeSigns(self.app)
        self.assertIsNotNone(again.states[self.b]['confirmed']); self.assertIsNotNone(again.states[self.b]['answered'])

    def test_surroundings_are_shared_and_can_be_switched_off(self):
        self.assertEqual(self.call('/v1/surroundings', 0), {'mine': {}, 'partner': {}})
        body = {'bluetooth': {'devices': [{'name': 'Kopfhörer', 'kind': 'headphones', 'strength': -52, 'connected': True, 'address': 'AA:BB'}, {'name': 'Ding', 'kind': 'rakete'}], 'unnamed': 7},
                'network': {'wifi': 'Zuhause', 'type': 'wifi', 'devices': [{'name': 'Drucker', 'kind': 'printer', 'detail': 'Drucken'}]},
                'screen': {'days': [{'day': '2026-12-30', 'seconds': 7260, 'apps': ['geheim']}, {'day': '2026-12-31', 'seconds': 3600.4}]}}
        self.call('/v1/surroundings', 1, 'POST', body)
        seen = self.call('/v1/surroundings', 0); theirs = seen['partner']; self.assertEqual(seen['mine'], {})
        self.assertEqual(theirs['bluetooth']['devices'], [{'name': 'Kopfhörer', 'kind': 'headphones', 'strength': -52, 'connected': True}, {'name': 'Ding', 'kind': 'other'}])
        self.assertEqual(theirs['screen']['days'], [{'day': '2026-12-30', 'seconds': 7260}, {'day': '2026-12-31', 'seconds': 3600}])
        self.assertEqual(theirs['network']['wifi'], 'Zuhause'); self.assertIn('updated_at', theirs['network'])
        self.call('/v1/surroundings', 1, 'POST', {'bluetooth': None, 'screen': None})
        self.assertEqual(set(self.call('/v1/surroundings', 0)['partner']), {'network'})
        for wrong in ({'screen': {'days': [{'day': 'heute', 'seconds': 1}]}}, {'screen': {'days': [{'day': '2026-12-31', 'seconds': -1}]}}, {'network': []}, {'bluetooth': {'devices': 'x'}}):
            self.assertEqual(self.error('/v1/surroundings', 1, 'POST', wrong), 400)
        self.assertEqual(set(self.call('/v1/surroundings', 0)['partner']), {'network'})

    def test_asking_for_a_fresh_look_wakes_once(self):
        with patch.object(self.app.apns, 'background') as wake:
            self.assertTrue(self.call('/v1/surroundings/refresh', 0, 'POST', {})['asked'])
            self.assertFalse(self.call('/v1/surroundings/refresh', 0, 'POST', {})['asked'])
        self.assertEqual(wake.call_count, 1); self.assertEqual(wake.call_args[0][1]['rj_event_kind'], 'surroundings_refresh')


class Now:
    def __init__(self, target=None, args=(), kwargs=None, daemon=None, **_): self.work = lambda: target(*args, **(kwargs or {}))
    def start(self): self.work()
    def join(self, *_): pass


if __name__ == '__main__': unittest.main()
