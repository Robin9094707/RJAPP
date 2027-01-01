"""Release 13.19.0: the shared home. Who is there, what the owner allows, and nothing about the devices themselves."""
import base64
import plistlib
import unittest
import uuid
from Tests import test_server1311 as older
server = older.server

KEY = lambda n: f'{n:032x}'


class HomeTests(unittest.TestCase):
    """`user` (0) is the owner who comes and goes, `other` (1) looks at the edge of the screen."""
    for name, value in vars(older.SharedPlaceTests).items():
        if callable(value) and not name.startswith(('test', '__')): locals()[name] = value

    OFF = older.SharedPlaceTests.OFF

    def home(self, what, who=0, **body): return self.call('/v1/chat/homes/' + what, who, 'POST', body)
    def refused(self, what, who=0, **body): return self.error('/v1/chat/homes/' + what, who, 'POST', body)
    def look(self, who=1): return self.call('/v1/chat/homes', who)
    def device(self, n, mode='control', secure=False, kind=900, **more): return {'key': KEY(n), 'loose': KEY(n + 500), 'kind': KEY(kind), 'secure': secure, 'mode': mode} | more
    def ready(self, *devices, **more):
        self.share(meters=900, minutes=20); self.nest = self.place(place_kind='home', **more); self.come(900, 19)
        self.home('setup', place_id=self.nest); self.home('devices', devices=list(devices) or [self.device(1)])

    def test_the_strip_follows_the_saved_place(self):
        self.assertTrue(self.call('/v1/bootstrap', 1)['features']['home_share_enabled'])
        self.assertEqual(self.look()['theirs'], {'ready': False, 'place_id': None, 'place': None, 'present': False, 'devices': []})
        self.ready(); self.assertFalse(self.look()['theirs']['present'])
        self.come(5, 15); there = self.look()['theirs']; self.assertEqual((there['present'], there['place']), (True, 'Nest')); self.assertTrue(self.look(0)['mine']['present'])
        self.come(900, 9); self.assertFalse(self.look()['theirs']['present'])

    def test_no_place_no_sharing_and_a_moved_place_mean_nobody_is_there(self):
        self.ready(); self.come(5, 15); self.assertTrue(self.look()['theirs']['present'])
        self.place(3000, key=self.nest, place_kind='home'); self.assertFalse(self.look()['theirs']['present'])
        self.place(0, key=self.nest, place_kind='home'); self.come(5, 12); self.home('setup', place_id=None); self.assertFalse(self.look()['theirs']['present'])
        self.home('setup', place_id=self.nest); self.assertEqual(len(self.look()['theirs']['devices']), 1)
        self.home('leave'); self.assertFalse(self.look()['theirs']['ready']); self.assertFalse(self.look()['theirs']['present'])

    def test_hidden_devices_are_not_even_told(self):
        self.ready(self.device(1), self.device(2, 'view'), self.device(3, 'hidden'))
        self.assertEqual([d['key'] for d in self.look()['theirs']['devices']], [KEY(1), KEY(2)]); self.assertEqual(len(self.look(0)['mine']['devices']), 3)
        self.home('mode', key=KEY(1), mode='hidden'); self.assertEqual([d['key'] for d in self.look()['theirs']['devices']], [KEY(2)])

    def test_locks_open_only_by_hand(self):
        self.ready(self.device(1, secure=True)); self.assertEqual(self.look()['theirs']['devices'], [])
        self.home('mode', key=KEY(1), mode='view'); self.home('devices', devices=[self.device(1, 'control', True)]); self.assertEqual(self.look()['theirs']['devices'], [])
        self.home('mode', key=KEY(1), mode='control')
        self.home('devices', devices=[self.device(1, 'control', True)]); self.assertEqual(self.look()['theirs']['devices'][0]['mode'], 'control')
        # Renamed in Apple Home: the owner's iPhone knows that it is the same one.
        self.home('devices', devices=[self.device(2, 'control', True, was=KEY(1))]); self.assertEqual(self.look()['theirs']['devices'][0]['mode'], 'control')
        self.home('devices', devices=[self.device(3, 'control', True)]); self.assertEqual(self.look()['theirs']['devices'], [])
        # What was a lamp a moment ago and is a lock now has never been allowed.
        self.home('devices', devices=[self.device(4)]); self.home('devices', devices=[self.device(4, secure=True)]); self.assertEqual(self.look()['theirs']['devices'], [])

    def test_everybody_hides_for_themselves(self):
        self.ready(); self.home('hide', 1, key=KEY(1), hidden=True); self.home('hide', 1, key=KEY(1), hidden=True)
        self.assertEqual((self.look(1)['hidden'], self.look(0)['hidden']), ([KEY(1)], [])); self.assertEqual(len(self.look(1)['theirs']['devices']), 1)
        self.home('hide', 1, key=KEY(1), hidden=False); self.assertEqual(self.look(1)['hidden'], [])

    def test_only_the_owner_decides(self):
        self.ready(); self.assertEqual(self.refused('mode', 1, key=KEY(1), mode='control'), 404); self.assertEqual(self.refused('devices', 1, devices=[]), 409)
        self.assertEqual(self.look()['theirs']['devices'][0]['mode'], 'control')

    def test_another_home_starts_from_nothing(self):
        self.ready(); self.home('setup', place_id=self.nest); self.assertEqual(len(self.look()['theirs']['devices']), 1)
        self.home('setup', place_id=self.nest, fresh=True); self.assertEqual(self.look()['theirs']['devices'], [])

    def test_wrong_things_are_refused(self):
        self.ready()
        for body in ({'devices': 'alle'}, {'devices': [1]}, {'devices': [self.device(1, 'offen')]}, {'devices': [self.device(1) | {'secure': 1}]}, {'devices': [self.device(1) | {'key': 'Haustür'}]}, {'devices': [self.device(n) for n in range(401)]}):
            self.assertEqual(self.refused('devices', **body), 400)
        self.assertEqual(self.refused('mode', key=KEY(1), mode='alles'), 400); self.assertEqual(self.refused('hide', key=KEY(1), hidden='ja'), 400)
        self.assertEqual(self.refused('setup', place_id=str(uuid.uuid4())), 404); self.assertEqual(self.refused('nix'), 404)
        self.assertEqual(len(self.look()['theirs']['devices']), 1)

    def test_suggests_the_right_place(self):
        self.assertIsNone(self.look()['suggested']); one = self.place(place_kind='home', who=0); self.assertEqual(self.look(1)['suggested'], one)
        two = self.place(4000, who=1, place_kind='home'); self.place(8000, who=1, place_kind='work'); self.assertEqual((self.look(0)['suggested'], self.look(1)['suggested']), (one, two))
        three = self.place(9000, who=1, place_kind='home'); self.assertIsNone(self.look(1)['suggested']); self.home('setup', 1, place_id=three); self.assertIn(self.look(0)['suggested'], (one, None))

    def test_the_chat_tells_at_once_and_older_apps_hear_nothing(self):
        self.ready(); first = self.call('/v1/chat?after=0&live=x.y', 1); marks = ','.join(f'{k}.{v}' for k, v in first['live_marks'].items())
        again = lambda: self.call(f'/v1/chat?after={first["seq"]}&live={marks}', 1)['live']
        self.assertNotIn('homes', again()); self.come(5, 15); self.assertTrue(again()['homes']['theirs']['present'])
        self.assertNotIn('live', self.call('/v1/chat?after=0', 1))

    def test_the_backup_takes_the_new_settings(self):
        packed = lambda value: base64.b64encode(plistlib.dumps({'value': value}, fmt=plistlib.FMT_BINARY)).decode()
        values = {'rjlove.home.strip': packed(False), 'rjlove.home.side': packed('left'), 'rjlove.home.height': packed(0.4), 'rjlove.app-icon': packed('Icon-Premium')}
        saved = self.call('/v1/settings', 0, 'POST', {'values': values, 'revision': 0}); self.assertEqual(saved['values'], values)
        self.assertEqual(self.call('/v1/settings', 1)['values'], {})      # the other one keeps their own


if __name__ == '__main__': unittest.main()
