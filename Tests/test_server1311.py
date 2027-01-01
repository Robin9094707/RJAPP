"""Release 13.11.0: shared places with rules for days and hours, the name of a place instead of its street, floor and height."""
import datetime as dt, unittest, uuid
from Tests import test_server137 as older
server = older.server


class SharedPlaceTests(unittest.TestCase):
    """`user` (0) moves, `other` (1) wants to know."""
    for name, value in vars(older.CareTests).items():
        if callable(value) and not name.startswith(('test', '__')): locals()[name] = value
    OFF = {'notify_on_enter': False, 'notify_on_exit': False}

    def place(self, meters=0, who=1, key=None, **more):
        return self.call('/v1/records', who, 'POST', {'id': key or str(uuid.uuid4()), 'kind': 'geofence', 'payload': {'name': 'Nest', 'radius': 100, **self.OFF, **self.spot(meters), **more}})['id']
    def come(self, meters, start): self.go(self.point(start, meters), self.point(start - 0.2, meters))
    def heard(self): return [(e['kind'], e['title']) for e in self.events(self.other, 'geofence_enter') + self.events(self.other, 'geofence_exit')]
    def seen(self): return self.app.presences(self.app.database.connect()).get(self.user) or {}

    def test_a_new_place_stays_silent_but_names_the_place(self):
        self.share(meters=900, minutes=9); self.place(place_kind='home', location='Testweg 1')
        self.come(900, 8); self.assertNotIn('place', self.seen())
        self.come(5, 3); found = self.seen()['place']; self.assertEqual((found['name'], found['kind']), ('Nest', 'home')); self.assertIn('since', found)
        self.assertEqual(self.heard(), [])
        entry = self.call('/v1/care', 0)['places'][0]; self.assertEqual((entry['address'], entry['radius'], entry['kind']), ('Testweg 1', 100, 'home'))
        self.assertFalse(any(entry['rules'][p][k] for p in (self.user, self.other) for k in ('enter', 'exit')))

    def test_rules_tell_coming_and_going_every_time(self):
        self.share(meters=900, minutes=20); key = self.place(place_kind='home')
        self.care('place', id=key, enter=True, exit=True); self.come(900, 19)
        self.come(5, 15); self.assertEqual(len(self.heard()), 1); self.assertIn('zu Hause', self.heard()[0][1])
        self.come(4, 14); self.come(900, 9); self.assertEqual(sorted(k for k, _ in self.heard()), ['geofence_enter', 'geofence_exit'])
        self.assertEqual(self.events(self.user, 'geofence_enter'), [])

    def test_being_there_already_moving_the_place_and_driving_past_are_no_news(self):
        self.share(minutes=20); key = self.place(); self.care('place', id=key, enter=True, exit=True); self.come(0, 19)
        self.place(900, key=key); self.come(0, 17); self.assertEqual(self.heard(), [])
        self.go(*(self.point(16 - i * 0.1, 800 + i * 50) | {'speed': 14} for i in range(5))); self.come(3000, 14); self.assertEqual(self.heard(), [])

    def test_days_hours_and_breaks(self):
        rule, at = server.CareService.PLACE_RULE, lambda text: dt.datetime.fromisoformat(text).replace(tzinfo=self.app.timezone)
        wanted = lambda when, **more: self.app.care.wanted(rule | more, at(when))
        monday, friday, saturday = '2027-01-04T', '2027-01-08T', '2027-01-09T'; week = [1, 2, 3, 4, 5]
        self.assertTrue(wanted(monday + '12:00', days=week)); self.assertFalse(wanted(saturday + '12:00', days=week))
        self.assertTrue(wanted(monday + '08:00', **{'from': '08:00', 'to': '18:00'})); self.assertFalse(wanted(monday + '18:00', **{'from': '08:00', 'to': '18:00'}))
        night = {'from': '22:00', 'to': '06:00', 'days': [5]}
        self.assertTrue(wanted(friday + '23:00', **night)); self.assertTrue(wanted(saturday + '05:00', **night)); self.assertFalse(wanted(saturday + '23:00', **night)); self.assertFalse(wanted(friday + '05:00', **night))
        pause = server.iso(at('2027-01-10T00:00')); self.assertFalse(wanted(friday + '12:00', pause_until=pause)); self.assertTrue(wanted('2027-01-11T12:00', pause_until=pause))

    def test_a_break_keeps_quiet_and_both_may_change_rules(self):
        self.share(meters=900, minutes=20); key = self.place(); self.come(900, 19)
        self.care('place', who=0, id=key, person='them', enter=True, pause_until=server.iso(server.utc_now() + dt.timedelta(days=3)))
        self.come(0, 15); self.assertEqual(self.heard(), [])
        self.care('place', id=key, pause_until=None, exit=True); self.come(900, 9); self.assertEqual(len(self.heard()), 1)
        for body in ({'days': []}, {'days': [8]}, {'from': '08:00'}, {'from': '25:00', 'to': '08:00'}, {'enter': 1}, {'pause_until': 'bald'}): self.assertEqual(self.error('/v1/care/place', 1, 'POST', {'id': key, **body}), 400)
        self.assertEqual(self.error('/v1/care/place', 1, 'POST', {'id': str(uuid.uuid4()), 'enter': True}), 404)

    def test_places_of_older_apps_keep_telling(self):
        self.share(meters=900, minutes=20); self.place(target_id=self.user, notify_on_enter=True, notify_on_exit=False); self.come(900, 19)
        rules = self.call('/v1/care', 1)['places'][0]['rules']; self.assertEqual((rules[self.other]['enter'], rules[self.other]['exit'], rules[self.user]['enter']), (True, False, False))
        self.come(0, 15); self.come(900, 9); self.assertEqual([k for k, _ in self.heard()], ['geofence_enter'])

    def border(self, key, event='enter'): self.call('/v1/geofence-events', 0, 'POST', {'geofence_id': key, 'name': 'Nest', 'event': event})
    def test_the_border_seen_by_ios_counts_once(self):
        key = self.place(notify_on_enter=True, notify_on_exit=True)   # no positions at all: only the border
        self.border(key); self.border(key); self.assertEqual(len(self.heard()), 1); self.border(key, 'exit'); self.assertEqual(len(self.heard()), 2)
        quiet = self.place(); self.border(quiet); self.assertEqual(len(self.heard()), 2)
        self.border(str(uuid.uuid4())); self.assertEqual(len(self.heard()), 3)   # unknown here: as before

    def test_ios_is_too_early_and_the_position_has_the_last_word(self):
        self.share(meters=900, minutes=3); key = self.place(); self.care('place', id=key, enter=True); self.go(self.point(1, 400)); self.border(key); self.assertEqual(self.heard(), [])
        self.come(0, 0.5); self.assertEqual(len(self.heard()), 1); self.border(key); self.assertEqual(len(self.heard()), 1)

    def test_one_position_settles_by_itself(self):
        self.share(meters=900, minutes=9); key = self.place(); self.care('place', id=key, enter=True); self.go(self.point(8, 900), self.point(4, 0)); self.assertEqual(self.heard(), [])
        self.app.care.pulse(); self.assertEqual(len(self.heard()), 1); self.app.care.pulse(); self.assertEqual(len(self.heard()), 1)

    def test_floor_and_height_travel_with_the_position(self):
        room = {'level': 3, 'height': 9, 'inside': True, 'sure': True, 'source': 'sensors'}
        self.share(); self.go(self.point(0.5, 0) | {'altitude': 52.5, 'vertical_accuracy': 3.5, 'building': room | {'fun': 1}})
        seen = self.seen(); self.assertEqual((seen['building'], seen['altitude'], seen['vertical_accuracy']), (room, 52.5, 3.5))
        self.go(self.point(0.3, 50)); self.assertNotIn('building', self.seen()); self.assertNotIn('vertical_accuracy', self.seen())
        for bad in ('x', {'level': True}, {'level': 999}, {'height': float(10 ** 9)}, {'inside': False}): self.go(self.point(0.2, 50) | {'building': bad, 'vertical_accuracy': -1}); self.assertNotIn('building', self.seen())
        self.call('/v1/presence', 0, 'POST', {'location_sharing': True, 'building': room, **self.point(0.1, 0)}); self.assertEqual(self.seen()['building'], room)
        self.place(); self.assertEqual(self.seen()['place']['name'], 'Nest')
        self.call('/v1/presence', 0, 'POST', {'location_sharing': False, 'building': room}); self.assertNotIn('building', self.seen()); self.assertNotIn('place', self.seen())

    def test_moving_a_place_does_not_call_anybody(self):
        key = self.place(); count = lambda: len(self.events(self.user, 'record_geofence')); self.assertEqual(count(), 1); self.place(50, key=key, radius=200); self.assertEqual(count(), 1)
        self.call('/v1/records/' + key, 0, 'DELETE'); self.care('place', id=self.place(), enter=True); self.app.care.tick(); self.assertEqual(len(self.call('/v1/care', 0)['places']), 1)


if __name__ == '__main__': unittest.main()
