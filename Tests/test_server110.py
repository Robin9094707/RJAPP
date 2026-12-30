"""Release 11.0: timeline and trips, drawings and signals, bundled hearts, battery, radio breaks and volume."""
import base64
import datetime as dt
import json
import unittest
import urllib.request
import uuid
from unittest.mock import patch
from Tests import test_server100 as ten

server = ten.server
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')


class Server110Tests(unittest.TestCase):
    setUp = ten.Server100Tests.setUp
    tearDown = ten.Server100Tests.tearDown
    request = ten.Server100Tests.request
    call = ten.Server100Tests.call
    enable_apns = ten.Server100Tests.enable_apns
    register = ten.Server100Tests.register
    error = ten.Server100Tests.error

    def events(self, target, kind):
        with self.app.database.connect() as db:
            return [dict(r) | {'payload': json.loads(r['payload'])} for r in db.execute('SELECT * FROM events WHERE target_id=? AND kind=? ORDER BY created_at', (target, kind))]

    def point(self, minutes, north, motion='Stationär', speed=0.0, accuracy=15):
        """`north` meters away from home, `minutes` ago."""
        at = server.utc_now() - dt.timedelta(minutes=minutes)
        return {'latitude': 50 + north / 111195, 'longitude': 10, 'horizontal_accuracy': accuracy, 'speed': speed, 'motion': motion, 'location_timestamp': at.isoformat()}

    def drive(self, start=60, minutes=12, meters_per_minute=900):
        home = [self.point(start + 30 - i * 5, 10 * (i % 2)) for i in range(7)]
        ride = [self.point(start - i, i * meters_per_minute, 'Auto', 15) for i in range(1, minutes + 1)]
        there = [self.point(start - minutes - i * 2, minutes * meters_per_minute + 8 * (i % 3)) for i in range(1, 6)]
        return home + ride + there

    def test_drive_becomes_trip_between_two_places(self):
        journeys = self.app.journeys
        self.assertEqual(journeys.add(self.user, self.drive()), 24)
        value = self.call(f'/v1/journey?user={self.user}', 1)
        self.assertEqual([len(value['visits']), len(value['trips'])], [2, 1])
        trip = value['trips'][0]
        self.assertEqual(trip['mode'], 'car')
        self.assertAlmostEqual(trip['distance_m'], 10800, delta=250)
        self.assertAlmostEqual(trip['max_speed'], 15, delta=0.5)
        self.assertGreaterEqual(len(trip['track']), 11)
        self.assertFalse(value['visits'][0]['open']); self.assertTrue(value['visits'][1]['open'])
        self.assertLessEqual(value['visits'][0]['departed_at'], trip['started_at'])
        self.assertLessEqual(trip['ended_at'], value['visits'][1]['arrived_at'])
        # Old positions uploaded later never announce a drive that is long over.
        self.assertEqual(self.events(self.other, 'drive_started'), [])

    def test_live_drive_announces_start_and_arrival(self):
        journeys = self.app.journeys
        journeys.add(self.user, [self.point(30, 0), self.point(22, 5)])
        for minute in range(1, 6): journeys.add(self.user, [self.point(9 - minute, minute * 900, 'Auto', 15)])
        self.assertEqual(len(self.events(self.other, 'drive_started')), 1)
        self.assertEqual(self.events(self.other, 'drive_ended'), [])
        with patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=8)): journeys.tick()
        ended = self.events(self.other, 'drive_ended')
        self.assertEqual(len(ended), 1); self.assertIn('km', ended[0]['body'])
        journeys.tick(); self.assertEqual(len(self.events(self.other, 'drive_ended')), 1)

    def test_noise_and_red_lights_stay_quiet(self):
        journeys = self.app.journeys
        journeys.add(self.user, [self.point(60 - i * 3, (i % 4) * 30, accuracy=60) for i in range(12)] + [self.point(20, 9000, accuracy=30)] + [self.point(18, 20)])
        value = self.call('/v1/journey', 0)
        self.assertEqual([len(value['visits']), len(value['trips'])], [1, 0])
        journeys.delete(self.user)
        ride = [self.point(50, 0), self.point(44, 0)] + [self.point(40 - i, i * 800, 'Auto', 14) for i in range(1, 6)]
        ride += [self.point(34 - i, 4000) for i in range(3)] + [self.point(30 - i, 4000 + i * 800, 'Auto', 14) for i in range(1, 6)] + [self.point(25 - i * 2, 8000) for i in range(1, 6)]
        journeys.add(self.user, ride)
        self.assertEqual(len(self.call('/v1/journey', 0)['trips']), 1)

    def test_timeline_switches_names_and_deletion(self):
        self.app.journeys.add(self.user, self.drive())
        visit = self.call('/v1/journey', 0)['visits'][0]
        self.call('/v1/journey/name', 1, 'POST', {'id': visit['id'], 'name': 'Zuhause', 'automatic': True})
        value = self.call('/v1/journey', 0)
        self.assertEqual(value['visits'][0]['name'], 'Zuhause'); self.assertEqual(value['trips'][0]['start_name'], 'Zuhause')
        self.assertFalse(self.call('/v1/journey/settings', 0, 'POST', {'enabled': False})['enabled'])
        hidden = self.call(f'/v1/journey?user={self.user}', 1)
        self.assertFalse(hidden['shared']); self.assertEqual(hidden['visits'], [])
        self.assertEqual(self.app.journeys.add(self.user, [self.point(0, 0)]), 0)
        self.call('/v1/journey/delete', 0, 'POST', {'all': True})
        self.assertEqual(self.call('/v1/journey', 0)['visits'], [])
        self.assertEqual(self.error('/v1/journey/delete', 0, 'POST', {}), 400)
        self.assertEqual(self.error('/v1/journey/settings', 0, 'POST', {'retention_days': 5}), 400)

    def test_background_report_feeds_timeline(self):
        self.call('/v1/presence', 0, 'POST', {'location_sharing': True})
        body = self.point(0, 0) | {'points': [self.point(12, 0), self.point(6, 4), {'latitude': 'x'}, 5], 'app_version': '11.0.0', 'focused': True, 'battery_level': 80}
        self.call('/v1/presence/location', 0, 'POST', body)
        self.assertEqual(self.call('/v1/journey', 0)['visits'][0]['open'], True)
        with self.app.database.connect() as db: self.assertEqual(db.execute('SELECT COUNT(*) FROM journey_points').fetchone()[0], 3)
        self.assertTrue(self.call('/v1/presence/partner', 1)['presence']['focused'])
        self.call('/v1/presence', 0, 'POST', {'location_sharing': False})
        self.call('/v1/presence/location', 0, 'POST', body)
        with self.app.database.connect() as db: self.assertEqual(db.execute('SELECT COUNT(*) FROM journey_points').fetchone()[0], 3)

    def test_hearts_in_a_row_are_one_notification(self):
        for _ in range(5): self.call('/v1/thoughts', 0, 'POST', {})
        hearts = self.events(self.other, 'thought')
        self.assertEqual(len(hearts), 1); self.assertIn('5 Herzen', hearts[0]['body'])
        with self.app.database.connect() as db:
            job = db.execute('SELECT * FROM push_jobs WHERE id=?', (hearts[0]['id'],)).fetchone()
        self.assertGreater(job['next_at'], server.utc_now().isoformat())
        hub = self.app.notification_hub
        with patch.object(hub, 'send', return_value='sent') as send:
            hub.tick(server.utc_now() + dt.timedelta(seconds=40)); self.assertEqual(send.call_count, 1)
            self.assertIn('5 Herzen', send.call_args.args[1]['body'])
        self.call('/v1/thoughts', 0, 'POST', {})
        self.assertEqual(len(self.events(self.other, 'thought')), 2)
        self.call('/v1/events/' + self.events(self.other, 'thought')[1]['id'] + '/ack', 1, 'POST', {})
        with patch.object(hub, 'send', return_value='sent') as send:
            hub.tick(server.utc_now() + dt.timedelta(seconds=40)); send.assert_not_called()

    def test_battery_reminds_once_per_step(self):
        self.call('/v1/presence', 0, 'POST', {'location_sharing': True, 'battery_level': 40, 'battery_state': 'unplugged'})
        for level in (15, 14, 10, 9, 4, 3): self.call('/v1/presence/location', 0, 'POST', self.point(0, 0) | {'battery_level': level, 'battery_state': 'unplugged'})
        alerts = self.events(self.other, 'battery_low')
        self.assertEqual([a['payload']['battery_level'] for a in alerts], [15, 10, 4])
        name = self.app.user_by_id(self.user)['display_name']
        self.assertTrue(all(name in a['title'] for a in alerts)); self.assertIn('gleich weg', alerts[2]['title'])
        self.call('/v1/presence', 0, 'POST', {'battery_level': 4, 'battery_state': 'charging'})
        self.call('/v1/presence', 0, 'POST', {'battery_level': 4, 'battery_state': 'unplugged'})
        self.assertEqual(len(self.events(self.other, 'battery_low')), 4)

    def test_newer_app_tells_the_other_person_once(self):
        self.call('/v1/presence', 1, 'POST', {'app_version': '10.2.0'})
        for _ in range(2): self.call('/v1/presence', 0, 'POST', {'app_version': '11.0.0'})
        notices = self.events(self.other, 'app_update')
        self.assertEqual(len(notices), 1); self.assertIn('TestFlight', notices[0]['body'])
        self.assertEqual(self.events(self.user, 'app_update'), [])
        self.assertEqual(self.call('/v1/bootstrap', 1)['features']['latest_app_version'], '11.0.0')

    def test_drawing_reaches_widget_without_sign_in(self):
        identifier = str(uuid.uuid4())
        note = self.call('/v1/love-notes', 0, 'POST', {'id': identifier, 'kind': 'drawing', 'image': base64.b64encode(PNG).decode(), 'caption': 'Für dich'})
        self.call('/v1/love-notes', 0, 'POST', {'id': identifier, 'kind': 'drawing', 'image': base64.b64encode(PNG).decode()})
        self.assertEqual(len(self.events(self.other, 'love_note')), 1)
        path = self.app.widget_path(self.other).split('//', 1)[1].split('/', 1)[1]
        base = f'http://127.0.0.1:{self.http.server_port}/' if hasattr(self, 'http') else self.base.rstrip('/') + '/'
        feed = json.load(urllib.request.urlopen(base + path + '/feed'))
        self.assertEqual(feed['note']['id'], note['id'])
        self.assertEqual(urllib.request.urlopen(base + path + '/image/' + note['id']).read(), PNG)
        with self.assertRaises(urllib.error.HTTPError): urllib.request.urlopen(base + path[:-4] + 'aaaa/feed')
        self.assertIn('/image/' + note['id'], self.app.notification_hub.image_url({'payload': {'note_id': note['id']}}, self.other))
        self.assertEqual(self.error('/v1/love-notes', 0, 'POST', {'kind': 'photo', 'image': base64.b64encode(b'x' * 50).decode()}), 400)
        self.call('/v1/love-notes', 1, 'POST', {'kind': 'signal', 'signal': '🥰'})
        self.assertEqual(self.app.notes.latest(self.user)['signal'], '🥰')
        self.call('/v1/love-notes/seen', 1, 'POST', {})
        self.assertIsNotNone(self.app.notes.latest(self.other)['seen_at'])

    def test_radio_break_and_mutual_volume(self):
        self.enable_apns()
        until = (server.utc_now() + dt.timedelta(hours=2)).isoformat()
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver:
            for who in (0, 1): self.call('/v1/radio/join', who, 'POST', {'token': 'ab' * 32, 'environment': 'production'})
            self.assertEqual(self.call('/v1/radio/volume', 0, 'POST', {'level': 0.9})['partner_volume'], 0.9)
            self.assertEqual(self.call('/v1/radio/state', 1)['volume'], 0.9)
            first = str(uuid.uuid4())
            self.assertTrue(self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': first})['live'])
            for _ in range(50):
                pushed = [c for c in deliver.call_args_list if c.kwargs.get('push_type') == 'pushtotalk']
                if pushed: break
                ten.time.sleep(0.02)
            self.assertEqual(pushed[0].args[3]['volume'], 0.9)
            self.call('/v1/radio/end', 0, 'POST', {'transmission_id': first, 'discarded': True})
            self.call('/v1/status', 1, 'POST', {'status_message': '', 'dnd_until': until, 'radio_pause_until': until, 'radio_pause_message': 'Bin im Meeting'})
            state = self.call('/v1/radio/state', 0)
            self.assertEqual(state['partner_pause_message'], 'Bin im Meeting'); self.assertTrue(state['partner_quiet'])
            self.assertEqual(len(self.events(self.user, 'radio_pause')), 1)
            second = str(uuid.uuid4())
            answer = self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': second})
            self.assertFalse(answer['live']); self.assertTrue(answer['pause_until'])
            self.call('/v1/radio/end', 0, 'POST', {'transmission_id': second, 'discarded': True})
            # An older app that changes its status keeps the running break.
            self.call('/v1/status', 1, 'POST', {'status_message': 'Hi'})
            self.assertTrue(self.call('/v1/radio/state', 0)['partner_pause_until'])
            self.call('/v1/status', 1, 'POST', {'status_message': 'Hi', 'radio_pause_until': ''})
            self.assertIsNone(self.call('/v1/radio/state', 0)['partner_pause_until'])
            self.assertEqual(self.error('/v1/status', 1, 'POST', {'radio_pause_until': (server.utc_now() + dt.timedelta(hours=9)).isoformat()}), 400)
            self.call('/v1/radio/volume', 1, 'POST', {'own': 0.5, 'locked': True})
            self.assertEqual(self.error('/v1/radio/volume', 0, 'POST', {'level': 1}), 409)

    def test_only_important_messages_pass_quiet_time(self):
        self.enable_apns(); self.register(1); hub = self.app.notification_hub
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver, patch.object(self.app.apns, 'issues', return_value=[]):
            self.register(1)
            self.call('/v1/status', 1, 'POST', {'status_message': '', 'dnd_until': (server.utc_now() + dt.timedelta(hours=1)).isoformat()})
            event = {'id': str(uuid.uuid4()), 'kind': 'record_chat', 'title': 'a', 'body': 'b', 'payload': {}}
            self.assertEqual(hub.send(self.other, event), 'suppressed')
            event['payload'] = {'notification_priority': 'urgent'}
            self.assertEqual(hub.send(self.other, event), 'sent')
            aps = deliver.call_args.args[3]
            self.assertEqual(aps['aps']['interruption-level'], 'time-sensitive'); self.assertEqual(aps['rj_sender']['id'], self.user)
            hub.save(self.other, {'urgent_breaks_quiet': False})
            self.assertEqual(hub.send(self.other, event), 'suppressed')

    def test_wake_prepares_alarm_and_repeats_until_confirmed(self):
        self.enable_apns(); hub = self.app.notification_hub; hub.settings(self.other); hub.save(self.other, {'provider': 'apns'})
        with patch.object(self.app.apns, 'background') as background, patch.object(hub, 'send', return_value='sent') as send:
            command = self.call('/v1/commands', 0, 'POST', {'target_id': self.other, 'kind': 'wake', 'message': 'Hopp'})
            self.assertEqual(background.call_args.args[1]['rj_command_id'], command['id'])
            hub.tick(server.utc_now() + dt.timedelta(seconds=25)); self.assertEqual(send.call_count, 2)
            self.call(f"/v1/commands/{command['id']}/receipt", 1, 'POST', {'status': 'scheduled'})
            hub.tick(server.utc_now() + dt.timedelta(seconds=70)); self.assertEqual(send.call_count, 2)

    def test_profile_refresh_wakes_partner_at_most_every_few_seconds(self):
        with patch.object(self.app.apns, 'background') as background:
            self.assertTrue(self.call('/v1/presence/refresh', 0, 'POST', {})['asked'])
            self.assertFalse(self.call('/v1/presence/refresh', 0, 'POST', {})['asked'])
        background.assert_called_once_with(self.other, {'rj_event_kind': 'profile_refresh'})

    def test_unread_bodies_do_not_spoil_the_connection(self):
        import http.client
        host, port = "127.0.0.1", self.http.server_port
        connection = http.client.HTTPConnection(host, port, timeout=5)
        for path in ("/v1/love-notes/seen", "/v1/presence", "/v1/nowhere"):
            connection.request("POST", path, b"{}", {"Content-Type": "application/json"}); answer = connection.getresponse(); answer.read()
            self.assertIn(answer.status, (401, 404, 426), path)
        connection.request("GET", "/health"); answer = connection.getresponse(); answer.read(); self.assertEqual(answer.status, 200); connection.close()


if __name__ == '__main__':
    unittest.main()
