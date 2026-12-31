"""Release 13.6: smarter drives, bus and train, a Live Activity for the one who drives, and who listened how far."""
import datetime as dt
import json
import time
import unittest
import uuid
from unittest.mock import patch
from Tests import test_server110 as eleven
from Tests import test_server131 as base

server = base.server
TOKEN = 'ab' * 40


class RideTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)
    for name in ('events', 'point'): locals()[name] = getattr(eleven.Server110Tests, name)

    @staticmethod
    def phase(kind, minutes=0.0): return {'phase': kind, 'at': (server.utc_now() - dt.timedelta(minutes=minutes)).isoformat()}
    def go(self, *points, phase=None): self.app.journeys.add(self.user, list(points), phase)
    def live(self, *points, phase=None):
        """Every position arrives while it is fresh, as on the road."""
        for point in points:
            at = server.parse_iso(point['location_timestamp'])
            with patch.object(server, 'utc_now', return_value=at + dt.timedelta(seconds=1)): self.app.journeys.add(self.user, [point], phase and {'phase': phase, 'at': at.isoformat()})
    def trips(self, mode='car'):
        with self.app.database.connect() as db: return [dict(r) for r in db.execute('SELECT * FROM trips WHERE user_id=? AND mode=? ORDER BY started_at', (self.user, mode))]
    def ahead(self, minutes): return patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=minutes))
    def drive(self, start=14, minutes=8):
        """At home, then `minutes` of driving, `start` minutes ago."""
        self.live(self.point(start + 30, 0), self.point(start + 0.5, 5)); self.live(*[self.point(start - i, i * 900, 'Auto', 15) for i in range(1, minutes + 1)], phase='moving')
        return minutes * 900
    def partner(self): return self.call('/v1/bootstrap', 1)['partners'][0]['presence'] or {}

    # Setting off, red lights, getting out

    def test_a_drive_through_the_town_is_noticed_at_thirty(self):
        self.go(self.point(30, 0), self.point(5, 5)); self.go(*[self.point(4.8 - i * 0.25, 90 * i, 'Auto', 7.5) for i in range(1, 7)])
        self.assertEqual(len(self.events(self.other, 'drive_started')), 1)

    def test_with_the_new_app_it_takes_less_than_a_minute(self):
        self.live(self.point(30, 0), self.point(5, 5)); self.live(*[self.point(4.8 - i * 0.14, 65 * i, 'Auto', 7.7) for i in range(1, 6)], phase='moving')
        self.assertEqual(len(self.events(self.other, 'drive_started')), 1)

    def test_a_long_red_light_does_not_end_a_drive(self):
        end = self.drive(start=16); self.go(self.point(7.8, end, 'Auto', 0), self.point(1, end + 5, 'Auto', 0), phase=self.phase('waiting', 1))
        self.assertEqual(self.trips()[0]['open'], 1); ride = self.app.journeys.ride(self.user)
        self.assertTrue(ride['standing']); self.assertEqual(ride['speed'], 0)
        self.go(self.point(0.3, end + 400, 'Auto', 12), phase=self.phase('moving', 0.3)); self.assertFalse(self.app.journeys.ride(self.user)['standing'])
        self.assertEqual((len(self.trips()), self.events(self.other, 'drive_ended'), len(self.events(self.other, 'drive_started'))), (1, [], 1))

    def test_a_jam_that_was_taken_for_the_end_goes_on_as_the_same_drive(self):
        end = self.drive(start=30); self.go(self.point(21.8, end, 'Auto', 0), self.point(11, end + 5, 'Auto', 0), phase=self.phase('waiting', 11))
        self.go(self.point(10, end + 6, 'Auto', 0), phase=self.phase('waiting', 10)); self.assertEqual(self.trips()[0]['open'], 0)
        self.go(self.point(1, end + 900, 'Auto', 14), phase=self.phase('moving', 1)); self.assertEqual([t['open'] for t in self.trips()], [1])

    def test_getting_out_ends_the_drive_at_the_car_and_the_walk_counts_for_itself(self):
        end = self.drive(); self.go(self.point(5.5, end, 'Auto', 0), phase=self.phase('waiting', 5.5))
        self.go(*[self.point(5 - i, end + 80 * i, 'Zu Fuß', 1.4) for i in range(1, 5)], phase=self.phase('left', 5.2))
        ride = self.trips()[0]; self.assertEqual(ride['open'], 0); self.assertAlmostEqual(ride['distance_m'], 7200, delta=150); self.assertAlmostEqual(ride['end_latitude'], 50 + end / 111195, places=4)
        self.go(self.point(0.6, end + 420, 'Zu Fuß', 1.4), self.point(0.1, end + 470, 'Zu Fuß', 1.4), phase=self.phase('left', 5.2))
        self.assertEqual(len(self.trips()), 1); self.assertEqual(len(self.trips('walk')), 1); self.assertIsNone(self.app.journeys.ride(self.user))

    def test_stretching_the_legs_beside_the_car_ends_nothing(self):
        end = self.drive(start=9); self.go(self.point(0.5, end, 'Zu Fuß', 0.5), phase=self.phase('left', 0.4)); self.assertEqual(self.trips()[0]['open'], 1)
        self.go(self.point(0.1, end + 300, 'Auto', 13), phase=self.phase('moving', 0.1)); self.assertEqual(self.trips()[0]['open'], 1)
        with self.ahead(2): self.app.journeys.pulse()
        self.assertEqual(self.trips()[0]['open'], 1)

    def test_a_silent_phone_after_getting_out_still_ends_the_drive(self):
        end = self.drive(start=9); self.go(self.point(0.5, end, 'Zu Fuß', 0.5), phase=self.phase('left', 0.4))
        with self.ahead(2): self.app.journeys.pulse()
        self.assertEqual(self.trips()[0]['open'], 0)

    # The server or the app was away

    def test_a_restart_of_the_server_goes_on_with_the_same_drive(self):
        end = self.drive(start=25, minutes=6); before = self.trips()[0]['id']
        self.app.journeys = server.JourneyService(self.app); self.app.journeys.rest_until = time.monotonic() + 240
        self.app.journeys.tick(); self.assertEqual(self.trips()[0]['open'], 1)   # the iPhones get time to hand in first
        self.go(*[self.point(19 - i, 5400 + i * 900, 'Auto', 15) for i in range(1, 19)], phase=self.phase('moving', 0.5))
        self.assertEqual([t['id'] for t in self.trips()], [before]); self.assertEqual(self.events(self.other, 'drive_ended'), []); self.assertEqual(len(self.events(self.other, 'drive_started')), 1)

    def test_a_closed_app_or_a_tunnel_goes_on_with_the_same_drive(self):
        self.drive(start=30, minutes=6); self.app.journeys.tick(); self.assertEqual(self.trips()[0]['open'], 1); self.assertIsNone(self.app.journeys.ride(self.user))
        self.go(self.point(1, 26000, 'Auto', 15), phase=self.phase('moving', 1)); self.assertEqual(len(self.trips()), 1); self.assertTrue(self.app.journeys.ride(self.user))

    def test_a_lost_phone_is_never_called_arrived(self):
        self.drive()
        with self.ahead(60): self.app.journeys.tick()
        self.assertEqual(self.trips()[0]['open'], 0); self.assertEqual(self.events(self.other, 'drive_ended'), [])

    def test_older_apps_work_as_before(self):
        self.go(self.point(40, 0), self.point(20, 5))
        for i in range(1, 9): self.go(self.point(20 - i, i * 900, 'Auto', 15))
        self.app.journeys.tick(); self.assertEqual(self.trips()[0]['open'], 0); self.assertEqual(len(self.events(self.other, 'drive_ended')), 1)
        self.assertEqual(self.events(self.user, 'trip_check'), [])
        self.app.journeys.add(self.user, [self.point(0, 7200)], {'phase': 'quatsch', 'at': 5}); self.app.journeys.add(self.user, [], 'nichts')

    # Arriving

    def test_a_sweet_message_and_a_question(self):
        self.call('/v1/presence/location', 0, 'POST', {'latitude': 50, 'longitude': 10, 'horizontal_accuracy': 10, 'app_version': '13.6.0'})
        with self.app.database.connect() as db: db.execute('DELETE FROM journey_points'); db.execute('DELETE FROM place_visits'); db.execute('DELETE FROM trips')
        end = self.drive(); self.go(*[self.point(5 - i, end + 80 * i, 'Zu Fuß', 1.4) for i in range(1, 5)], phase=self.phase('left', 5.2))
        self.assertEqual(self.events(self.other, 'drive_ended'), [])   # an unknown place: maybe only a petrol station
        with self.ahead(6): self.app.journeys.pulse()
        told = self.events(self.other, 'drive_ended'); self.assertEqual(len(told), 1); self.assertIn('ist gut angekommen', told[0]['title']); self.assertIn('mit dem Auto', told[0]['body'])
        asked = self.events(self.user, 'trip_check'); self.assertEqual(len(asked), 1); self.assertEqual(asked[0]['payload']['trip_id'], self.trips()[0]['id'])
        with self.ahead(7): self.app.journeys.pulse()
        self.assertEqual(len(self.events(self.other, 'drive_ended')), 1)

    def test_going_on_after_a_stop_is_one_journey(self):
        end = self.drive(start=16); self.go(*[self.point(8 - i, end + 20 * i, 'Zu Fuß', 1) for i in range(1, 4)], phase=self.phase('left', 7.8)); self.assertEqual(self.trips()[0]['open'], 0)
        self.go(*[self.point(4 - i, end + 900 * i, 'Auto', 15) for i in range(1, 4)], phase=self.phase('moving', 1))
        self.assertEqual(len(self.trips()), 2); self.assertEqual(len(self.events(self.other, 'drive_started')), 1); self.assertGreater(self.app.journeys.ride(self.user)['distance_m'], 9000)
        with self.ahead(6): self.app.journeys.pulse()
        self.assertEqual(self.events(self.other, 'drive_ended'), [])

    def test_correcting(self):
        self.drive(); key = self.trips()[0]['id']
        self.assertEqual(self.call('/v1/journey/correct', 0, 'POST', {'trip_id': key, 'vehicle': 'bus'})['vehicle'], 'bus')
        self.assertEqual(self.partner()['ride']['vehicle'], 'bus'); self.assertNotIn('driving', self.partner())
        self.assertEqual(self.error('/v1/journey/correct', 0, 'POST', {'trip_id': key, 'vehicle': 'boot'}), 400)
        self.assertEqual(self.error('/v1/journey/correct', 1, 'POST', {'trip_id': key, 'vehicle': 'car'}), 404)
        found = [t for t in self.call('/v1/journey?user=' + self.user, 0).get('trips', []) if t['id'] == key]
        if found: self.assertEqual(found[0]['vehicle'], 'bus')

    # The timetable

    def timetable(self, late=0, vehicle=5):
        """One line northwards from home with a stop every 500 meters, leaving 10 minutes ago."""
        begin = server.utc_now() - dt.timedelta(minutes=10); z = lambda t: t.strftime('%Y-%m-%dT%H:%M:%SZ')
        stops = [{'id': f's{i}', 'name': f'Halt {i}', 'coord': [50 + i * 500 / 111195, 10], 'parent': {'id': f's{i}', 'name': f'Halt {i}'}, 'arrivalTimeEstimated': z(begin + dt.timedelta(seconds=60 * i - 15)), 'departureTimeEstimated': z(begin + dt.timedelta(seconds=60 * i))} for i in range(12)]
        def ask(name, **query):
            self.asked.append((name, query))
            if name.startswith('XML_COORD'): return {'locations': [{'id': 's0', 'coord': [50, 10]}]}
            if name.startswith('XML_DM'): return {'stopEvents': [{'location': {'id': 's0:1', 'coord': [50, 10], 'parent': {'name': 'Halt 0'}, 'properties': {'platformName': 'Bstg. 3'}}, 'departureTimePlanned': z(begin), 'departureTimeEstimated': z(begin), 'transportation': {'id': 'x', 'number': '146', 'disassembledName': '146', 'product': {'class': vehicle}, 'destination': {'name': 'Zoo'}, 'properties': {'tripCode': 7}}}]}
            return {'leg': {'stopSequence': stops}}
        self.asked = []; change = patch.object(self.app.transit, 'ask', ask); change.start(); self.addCleanup(change.stop); return begin

    def ride_along(self, begin, halt=True, north=500):
        rows = [self.point(30, 0), self.point(10.2, 3)]
        for second in range(0, 540, 15):
            leg, rest = divmod(second, 60); share = min(1, rest / 45) if halt else rest / 60
            at = (server.utc_now() - (begin + dt.timedelta(seconds=second))).total_seconds() / 60
            rows.append(self.point(at, (leg + share) * north, 'Auto', 0 if halt and share == 1 else 11))
        self.go(*rows, phase=self.phase('moving', 1))

    def test_a_bus_is_recognised_by_its_line_times_and_halts(self):
        self.ride_along(self.timetable()); key = self.trips()[0]['id']; best = self.app.transit.look(key); self.assertGreaterEqual(best['score'], server.TransitService.SURE)
        ride = self.partner()['ride']; self.assertEqual((ride['vehicle'], ride['line'], ride['destination'], ride['platform']), ('bus', '146', 'Zoo', '3')); self.assertTrue(ride['next_stop'].startswith('Halt'))
        self.assertNotIn('driving', self.partner())
        place = self.asked[0][1]['coord']; self.assertEqual(place.split(':')[:2], ['10.0', '50.001']); self.assertNotIn(self.user, json.dumps(self.asked))

    def test_a_car_on_the_same_road_stays_a_car(self):
        self.ride_along(self.timetable(), halt=False); self.app.transit.look(self.trips()[0]['id']); ride = self.partner()['ride']; self.assertEqual(ride['vehicle'], 'car'); self.assertIn('driving', self.partner())

    def test_a_timetable_that_fails_disturbs_nothing(self):
        self.timetable(); self.app.transit.live = True
        with patch.object(self.app.transit, 'ask', side_effect=OSError('weg')):
            self.drive()
            for _ in range(100):
                if self.events(self.other, 'drive_started'): break
                time.sleep(0.05)
        self.assertIn('fährt gerade Auto', self.events(self.other, 'drive_started')[0]['title'])

    def test_the_first_words_already_name_the_bus(self):
        begin = self.timetable(); self.app.transit.live = True; self.ride_along(begin)
        for _ in range(100):
            if self.events(self.other, 'drive_started'): break
            time.sleep(0.05)
        self.assertIn('Bus 146', self.events(self.other, 'drive_started')[0]['title']); self.assertIn('Steig 3', self.events(self.other, 'drive_started')[0]['body'])

    def test_switched_off_means_never_asking(self):
        begin = self.timetable(); self.app.transit.live = True; value = self.call('/v1/journey/settings', 0, 'POST', {'transit': False, 'drive_activity': False}); self.assertEqual((value['transit'], value['drive_activity'], value['enabled']), (False, False, True))
        self.ride_along(begin); time.sleep(0.2); self.assertEqual(self.asked, []); self.assertEqual(len(self.events(self.other, 'drive_started')), 1); self.assertFalse(self.app.journeys.own_ride(self.user)['activity'])

    # The Live Activity

    def test_the_live_activity_starts_and_ends_through_apple(self):
        self.enable_apns(); sent = []
        with patch.object(self.app.apns, 'deliver', lambda user, token, environment, payload, **more: (sent.append((user, token, payload['aps'], more)), ('200', ''))[1]):
            self.call('/v1/drive-activity', 0, 'POST', {'kind': 'start', 'token': TOKEN, 'environment': 'production'})
            end = self.drive(); time.sleep(0.2); starts = [s for s in sent if s[2].get('event') == 'start']; self.assertEqual(len(starts), 1); aps = starts[0][2]
            self.assertEqual((starts[0][0], aps['attributes-type'], aps['content-state']['vehicle'], aps['input-push-token']), (self.user, 'DriveActivityAttributes', 'car', 1)); self.assertTrue(aps['alert']['title']); self.assertEqual(starts[0][3]['push_type'], 'liveactivity')
            self.call('/v1/drive-activity', 0, 'POST', {'kind': 'update', 'token': 'cd' * 40, 'environment': 'production', 'trip_id': aps['attributes']['tripID'], 'activity_id': 'x'})
            self.go(*[self.point(5 - i, end + 80 * i, 'Zu Fuß', 1.4) for i in range(1, 5)], phase=self.phase('left', 5.2)); time.sleep(0.2)
            ends = [s for s in sent if s[2].get('event') == 'end']; self.assertEqual(len(ends), 1); self.assertTrue(ends[0][2]['content-state']['arrived']); self.assertEqual(ends[0][1], 'cd' * 40)
        self.assertEqual(self.error('/v1/drive-activity', 0, 'POST', {'kind': 'start', 'token': 'xyz'}), 400)

    def test_the_answer_to_a_position_carries_the_ride(self):
        self.drive(start=9); answer = self.call('/v1/presence/location', 0, 'POST', {'latitude': 50 + 7600 / 111195, 'longitude': 10, 'horizontal_accuracy': 10, 'speed': 14, 'motion': 'Auto', 'ride': self.phase('moving'), 'app_version': '13.6.0'})
        self.assertEqual((answer['ride']['vehicle'], answer['ride']['activity']), ('car', True)); self.assertIn('ride', self.partner())

    # Running

    def test_running_with_the_pulse_of_the_watch(self):
        now = server.utc_now(); body = {'latitude': 50, 'longitude': 10, 'horizontal_accuracy': 10, 'motion': 'Laufen', 'run': {'since': (now - dt.timedelta(minutes=5)).isoformat(), 'shared': True}}
        self.call('/v1/presence/location', 0, 'POST', body); self.assertNotIn('pulse', self.partner()['run'])
        self.call('/v1/presence/watch', 0, 'POST', {'apart': False, 'run': {'running': True, 'shared': True, 'pulse': 158, 'pulse_at': now.isoformat()}}); self.assertEqual(self.partner()['run']['pulse'], 158)
        with self.ahead(13): self.assertNotIn('pulse', self.app.running(self.user, {'run': {}}) or {})
        self.call('/v1/presence/location', 0, 'POST', {k: v for k, v in body.items() if k != 'run'} | {'motion': 'Zu Fuß'}); self.call('/v1/presence/watch', 0, 'POST', {'apart': False, 'run': {'running': False}}); self.assertNotIn('run', self.partner())

    def test_a_pulse_that_is_not_shared_stays_away(self):
        now = server.utc_now().isoformat(); self.call('/v1/presence/watch', 0, 'POST', {'apart': True, 'run': {'running': True, 'shared': False, 'pulse': 170, 'pulse_at': now}}); self.assertNotIn('pulse', self.partner().get('run') or {})
        self.call('/v1/presence/location', 0, 'POST', {'latitude': 50, 'longitude': 10, 'horizontal_accuracy': 10, 'run': {'since': now, 'pulse': 999, 'pulse_at': 7}}); self.assertNotIn('pulse', self.partner()['run'])

    # Voice messages and quick replies

    def test_how_far_somebody_listened(self):
        asset = self.upload(0, b'\0\0\0\x18ftypM4A ' + b'x' * 400, 'audio/mp4', 'a.m4a'); message = self.say(0, attachments=[{'asset_id': asset, 'kind': 'audio', 'mime': 'audio/mp4', 'name': 'a.m4a', 'duration': 9}])
        tell = lambda who, share: self.call('/v1/chat/heard', who, 'POST', {'id': message['id'], 'asset_id': asset, 'share': share}); last = lambda: self.call('/v1/chat', 0)['messages'][-1]
        tell(0, 1); self.assertNotIn('heard', last()); tell(1, 0.4); self.assertEqual(last()['heard'][asset]['share'], 0.4); seq = last()['seq']
        tell(1, 0.2); self.assertEqual((last()['heard'][asset]['share'], last()['seq']), (0.4, seq)); tell(1, 0.96); self.assertEqual(last()['heard'][asset]['share'], 1); self.assertGreater(last()['seq'], seq)
        self.assertEqual(self.error('/v1/chat/heard', 1, 'POST', {'id': message['id'], 'asset_id': 'fremd', 'share': 1}), 404); self.assertEqual(self.error('/v1/chat/heard', 1, 'POST', {'id': message['id'], 'asset_id': asset, 'share': 'x'}), 400)

    def test_a_quick_reply_says_where_it_came_from(self):
        def send(headers, **more):
            body = {'id': str(uuid.uuid4()).upper(), 'text': 'Ja', **more}
            return json.loads(self.raw('/v1/chat/messages', 0, json.dumps(body).encode(), 'POST', headers={'Content-Type': 'application/json', **headers})[1])['message']['payload']
        self.assertEqual(send({'X-RJ-Reply': 'notification'}).get('sent_via'), 'reply'); self.assertNotIn('sent_from', send({'X-RJ-Reply': 'notification'}))
        wrist = send({'X-RJ-Reply': 'wrist'}); self.assertEqual((wrist['sent_from'], wrist['sent_via']), ('watch', 'reply'))
        self.assertNotIn('sent_via', send({'X-RJ-Reply': 'quatsch'}, sent_via='reply')); self.assertNotIn('sent_via', send({}))


if __name__ == '__main__': unittest.main()
