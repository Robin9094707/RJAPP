"""Release 10.0: own push notifications, live Push-to-Talk, live location and the upgrade from 9.x."""
import base64
import json
import sqlite3
import tempfile
import threading
import time
import unittest
import urllib.error
import uuid
from pathlib import Path
from unittest.mock import patch
from Tests import test_cinema42 as old
from Tests import test_server70 as seven

server = old.server
TOKEN = 'ab' * 32


class Server100Tests(unittest.TestCase):
    setUp = old.Cinema42Tests.setUp
    tearDown = old.Cinema42Tests.tearDown
    request = old.Cinema42Tests.request
    call = seven.Server70Tests.call
    upload_audio = seven.Server70Tests.upload_audio

    def enable_apns(self):
        self.app.config['apns'].update(enabled=True, auto_configure=False, bundle_id='de.rj.love')

    def register(self, who, bundle='de.rj.love', token=TOKEN):
        self.call('/v1/devices', who, 'POST', {'device_token': token, 'environment': 'production', 'bundle_id': bundle, 'device_id': f'device-{who}'})

    def error(self, *args):
        with self.assertRaises(urllib.error.HTTPError) as failure:
            self.call(*args)
        return failure.exception.code

    def test_native_push_replaces_bark_once_and_stays_selectable(self):
        hub = self.app.notification_hub
        self.register(1)
        self.assertEqual(hub.settings(self.other)['provider'], 'bark')  # no Apple key yet: nothing changes
        self.enable_apns()
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver, patch.object(self.app.apns, 'issues', return_value=[]):
            self.register(1)
            self.assertEqual(hub.settings(self.other)['provider'], 'apns')
            event = {'id': str(uuid.uuid4()), 'kind': 'record_chat', 'title': 'Hallo', 'body': 'x' * 5000, 'payload': {'record_id': str(uuid.uuid4())}}
            self.assertEqual(hub.send(self.other, event), 'sent')
            payload = deliver.call_args.args[3]
            self.assertEqual(deliver.call_args.kwargs['topic'], 'de.rj.love')
            self.assertLess(len(server.json_bytes(payload)), 4096)
            self.assertIn('target=chat', payload['rj_url'])
            wake = {'id': str(uuid.uuid4()), 'kind': 'wake_request', 'title': 'Wach', 'body': 'auf', 'payload': {'command_id': 'c'}}
            self.assertEqual(hub.send(self.other, wake, None), 'sent')
            self.assertEqual(deliver.call_args.args[3]['aps']['category'], 'RJ_WAKE')
            self.assertEqual(deliver.call_args.args[3]['aps']['interruption-level'], 'time-sensitive')
            # Choosing Bark again is respected on the next registration.
            hub.save(self.other, {'provider': 'bark'})
            self.register(1)
            self.assertEqual(hub.settings(self.other)['provider'], 'bark')

    def test_quiet_hours_and_invalid_tokens(self):
        self.enable_apns()
        hub = self.app.notification_hub
        self.register(1)
        event = {'id': str(uuid.uuid4()), 'kind': 'wake_request', 'title': 'a', 'body': 'b', 'payload': {}}
        with patch.object(self.app.apns, 'deliver', return_value=('410', 'Unregistered')) as deliver:
            with patch.object(hub, 'quiet', return_value={'active': True, 'label': 'Schlaf', 'until': None}):
                self.assertEqual(hub.send(self.other, event), 'suppressed')
            deliver.assert_not_called()
            self.assertEqual(hub.send(self.other, event), 'failed')
        with self.app.database.connect() as db:
            self.assertIsNone(db.execute('SELECT 1 FROM devices WHERE user_id=?', (self.other,)).fetchone())

    def test_foreign_bundle_is_rejected_and_old_app_still_works(self):
        with self.assertRaises(urllib.error.HTTPError) as failure:
            self.register(0, 'com.example.foreign')
        self.assertEqual(failure.exception.code, 422)
        self.register(0, 'eu.rjuhas.rjlove')
        self.assertIn('me', self.request('/v1/bootstrap', who=0, version='9.0.1'))

    def test_live_radio_streams_while_speaking(self):
        self.enable_apns()
        self.call('/v1/radio/join', 0, 'POST', {'token': 'cd' * 32, 'environment': 'production'})
        self.assertTrue(self.call('/v1/radio/join', 1, 'POST', {'token': TOKEN, 'environment': 'production'})['partner_joined'])
        # A later join without a token keeps the known one.
        self.call('/v1/radio/join', 1, 'POST', {'environment': 'production'})
        talk = str(uuid.uuid4()).upper()
        sent = threading.Event(); pushes = []
        def deliver(*args, **kwargs):
            pushes.append((args, kwargs)); sent.set(); return '200', ''
        with patch.object(self.app.apns, 'deliver', side_effect=deliver):
            self.assertTrue(self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': talk})['live'])
            self.assertTrue(sent.wait(3))
        args, kwargs = pushes[0]
        self.assertEqual((args[0], args[1], kwargs['topic'], kwargs['push_type']), (self.other, TOKEN, 'de.rj.love.voip-ptt', 'pushtotalk'))
        self.assertEqual(args[3]['transmission'], talk)
        self.assertEqual(self.error('/v1/radio/begin', 1, 'POST', {'transmission_id': str(uuid.uuid4())}), 409)
        got = {}
        def listen():
            started = time.monotonic(); got['value'] = self.call('/v1/radio/stream?transmission=' + talk + '&wait=10', 1); got['time'] = time.monotonic() - started
        listener = threading.Thread(target=listen); listener.start(); time.sleep(0.3)
        for index in range(2):
            self.call('/v1/radio/audio', 0, 'POST', {'transmission_id': talk, 'index': index, 'audio': base64.b64encode(b'pcm%d' % index).decode()})
        listener.join(12)
        self.assertLess(got['time'], 3); self.assertFalse(got['value']['ended'])
        self.assertEqual(base64.b64decode(got['value']['chunks'][0]['audio']), b'pcm0')
        self.assertEqual(self.error('/v1/radio/audio', 1, 'POST', {'transmission_id': talk, 'index': 9, 'audio': 'AAAA'}), 403)
        self.assertEqual(self.error('/v1/radio/audio', 0, 'POST', {'transmission_id': talk, 'index': 9, 'audio': '???'}), 400)
        self.call('/v1/radio/end', 0, 'POST', {'transmission_id': talk})
        rest = self.call('/v1/radio/stream?transmission=' + talk + '&after=0&wait=5', 1)
        self.assertEqual([c['index'] for c in rest['chunks']], [1]); self.assertTrue(rest['ended'])
        self.assertIsNone(self.call('/v1/radio/state', 0)['speaker_id'])
        # Heard live: the stored copy stays in the history without a second alert.
        self.call('/v1/radio/heard', 1, 'POST', {'transmission_id': talk})
        stored = self.request('/v1/walkie', {'id': talk, 'asset_id': self.upload_audio(0), 'duration': 2.0}, 0)
        self.assertIsNotNone(stored['played_at'])
        self.assertFalse(any(e['kind'] == 'walkie_message' for e in self.request('/v1/bootstrap', who=1)['events']))

    def test_radio_off_or_vanished_sender(self):
        talk = str(uuid.uuid4()).upper()
        quick = patch.object(server, 'RADIO_MISSED_SECONDS', 2); quick.start(); self.addCleanup(quick.stop)
        with patch.object(self.app, 'push_radio') as push:
            self.assertFalse(self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': talk})['live'])
            push.assert_not_called()
        with self.app.database.connect() as db:
            db.execute("UPDATE radio_floor SET expires_at='2020-01-01T00:00:00Z'")
        self.assertTrue(self.call('/v1/radio/stream?transmission=' + talk + '&wait=5', 1)['ended'])
        # Not heard live: it arrives as a normal walkie message with a notification.
        self.request('/v1/walkie', {'id': talk, 'asset_id': self.upload_audio(0), 'duration': 2.0}, 0); time.sleep(4)
        self.assertTrue(any(e['kind'] == 'walkie_message' for e in self.request('/v1/bootstrap', who=1)['events']))

    def test_live_location_needs_sharing_and_wakes_waiting_watcher(self):
        self.assertEqual(self.error('/v1/live-location', 0, 'POST', {'active': True}), 409)
        self.call('/v1/presence', 1, 'POST', {'location_sharing': True, 'latitude': 50.0, 'longitude': 7.0, 'battery_level': 66, 'steps': 12})
        with patch.object(self.app.apns, 'background') as background:
            until = self.call('/v1/live-location', 0, 'POST', {'active': True})['expires_at']
            self.call('/v1/live-location', 0, 'POST', {'active': True})
            background.assert_called_once()
        first = self.call('/v1/presence/partner', 0)
        self.assertIsNotNone(first['live_until'])
        got = {}
        waiter = threading.Thread(target=lambda: got.update(self.call('/v1/presence/partner?wait=10&after=' + first['cursor'], 0))); waiter.start(); time.sleep(0.3)
        answer = self.call('/v1/presence/location', 1, 'POST', {'latitude': 51.0, 'longitude': 7.0, 'battery_level': 65})
        self.assertGreaterEqual(answer['live_until'], until)
        waiter.join(12)
        self.assertEqual((got['presence']['latitude'], got['presence']['battery_level'], got['presence']['steps']), (51.0, 65, 12))
        self.call('/v1/live-location', 0, 'POST', {'active': False})
        self.assertIsNone(self.call('/v1/presence/partner', 0)['live_until'])

    def test_locate_once_is_short_repeats_wakes_and_keeps_live(self):
        self.call('/v1/presence', 1, 'POST', {'location_sharing': True, 'latitude': 50.0, 'longitude': 7.0, 'location_timestamp': '2025-01-01T00:00:00Z', 'network_type': 'cellular', 'network_detail': '5G'})
        with patch.object(self.app.apns, 'background') as background:
            until = server.parse_iso(self.call('/v1/live-location', 0, 'POST', {'active': True, 'once': True})['expires_at'])
            self.assertLess((until - server.utc_now()).total_seconds(), 61)
            self.call('/v1/live-location', 0, 'POST', {'active': True, 'once': True})
            self.assertEqual(background.call_count, 1)
            self.app.last_live_push['locate-' + self.app.config['users'][1]['id']] = -1000
            self.call('/v1/live-location', 0, 'POST', {'active': True, 'once': True})
            self.assertEqual(background.call_count, 2)
            long = self.call('/v1/live-location', 0, 'POST', {'active': True})['expires_at']
            self.assertEqual(self.call('/v1/live-location', 0, 'POST', {'active': True, 'once': True})['expires_at'], long)
        self.call('/v1/presence/location', 1, 'POST', {'latitude': 51.0, 'longitude': 7.0, 'network_type': 'wifi', 'app_state': 'foreground'})
        presence = self.call('/v1/presence/partner', 0)['presence']
        self.assertEqual((presence['network_type'], presence.get('network_detail'), presence['app_state']), ('wifi', None, 'foreground'))

    def test_missed_radio_repeats_wake_and_notifies_once(self):
        a, b = (u['id'] for u in self.app.config['users'][:2])
        def notices():
            with self.app.database.connect() as db: return [r[0] for r in db.execute("SELECT title FROM events WHERE target_id=? AND kind='walkie_message' AND read_at IS NULL", (b,))]
        for who in (0, 1): self.call('/v1/radio/join', who, 'POST', {'token': TOKEN})
        with patch.object(server, 'RADIO_REPEAT_SECONDS', 1), patch.object(server, 'RADIO_MISSED_SECONDS', 2), patch.object(self.app, 'push_radio') as push:
            missed, heard, dropped = (str(uuid.uuid4()).upper() for _ in range(3))
            self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': missed}); time.sleep(3.5)
            self.assertEqual(push.call_count, 3)  # first wake and two repeats
            self.call('/v1/radio/end', 0, 'POST', {'transmission_id': missed}); time.sleep(4.5)
            self.assertEqual(len(notices()), 1); self.assertIn('hat dich angefunkt', notices()[0])
            asset = self.upload_audio(0)
            self.call('/v1/walkie', 0, 'POST', {'id': missed, 'asset_id': asset, 'duration': 3.0})
            self.assertEqual(len(notices()), 1)  # the later copy is not a second notification
            self.call('/v1/radio/heard', 1, 'POST', {'transmission_id': missed}); self.assertEqual(notices(), [])
            self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': heard})
            self.call('/v1/radio/stream?transmission=' + heard + '&wait=0', 1)
            self.call('/v1/radio/end', 0, 'POST', {'transmission_id': heard}); self.call('/v1/radio/heard', 1, 'POST', {'transmission_id': heard})
            self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': dropped})
            self.call('/v1/radio/end', 0, 'POST', {'transmission_id': dropped, 'discarded': True}); time.sleep(4.5)
            self.assertEqual(notices(), [])

    def test_rejected_radio_token_asks_for_new_registration(self):
        a, b = (u['id'] for u in self.app.config['users'][:2])
        for who in (0, 1): self.call('/v1/radio/join', who, 'POST', {'token': TOKEN})
        with self.app.database.connect() as db: db.execute("UPDATE radio_members SET token='' WHERE user_id=?", (b,))
        self.assertFalse(self.call('/v1/radio/state', 1)['joined']); self.assertFalse(self.call('/v1/radio/state', 0)['partner_joined'])
        self.assertTrue(self.call('/v1/radio/join', 1, 'POST', {'token': TOKEN})['joined'])

    def test_permissions_reach_partner_and_survive_background(self):
        self.call('/v1/presence', 1, 'POST', {'location_sharing': True, 'permissions': {'location': 'when_in_use', 'precise': True, 'notifications': False, 'bad': 1, 'radio': 'x'}})
        self.call('/v1/presence/location', 1, 'POST', {'latitude': 50.0, 'longitude': 7.0})
        self.assertEqual(self.call('/v1/presence/partner', 0)['presence']['permissions'], {'location': 'when_in_use', 'precise': True, 'notifications': False})
        self.call('/v1/presence/location', 1, 'POST', {'latitude': 50.0, 'longitude': 7.0, 'permissions': {'location': 'always'}})
        self.assertEqual(self.call('/v1/presence/partner', 0)['presence']['permissions'], {'location': 'always'})
        self.call('/v1/live-location', 0, 'POST', {'nudge': True}); self.assertEqual(self.error('/v1/live-location', 0, 'POST', {'nudge': True}), 429)

    def test_apple_fallbacks_and_self_check(self):
        import subprocess, types
        apns = self.app.apns; self.enable_apns(); self.register(1); calls = []
        self.call('/v1/radio/join', 1, 'POST', {'token': TOKEN, 'environment': 'production'})
        def curl(answer):
            real = subprocess.run
            def run(command, **kwargs):
                if '--http2' not in command: return real(command, **kwargs)
                calls.append(command); return answer(command)
            return patch.object(server.subprocess, 'run', side_effect=run)
        result = lambda code, body='', status='200': types.SimpleNamespace(returncode=code, stdout=(body + '\n' + status).encode(), stderr=b'blocked')
        with patch.object(apns, 'provider_token', return_value='jwt'), patch.object(apns, '_sign', return_value='jwt'):
            # Port 443 blocked: the second port is used and remembered.
            with curl(lambda c: result(0) if ':2197/' in c[-1] else result(28)):
                self.assertEqual(apns.deliver(self.other, TOKEN, 'production', {}, topic='de.rj.love', push_type='alert')[0], '200')
                count = len(calls); apns.deliver(self.other, TOKEN, 'production', {}, topic='de.rj.love', push_type='alert'); self.assertEqual(len(calls), count + 1)
            # Wrong environment: corrected, not forgotten.
            with curl(lambda c: result(0) if 'sandbox' in c[-1] else result(0, '{"reason":"BadDeviceToken"}', '400')):
                self.assertEqual(apns.deliver(self.other, TOKEN, 'production', {}, topic='de.rj.love', push_type='alert')[0], '200')
            with self.app.database.connect() as db:
                self.assertEqual({db.execute('SELECT environment FROM devices').fetchone()[0], db.execute('SELECT environment FROM radio_members').fetchone()[0]}, {'sandbox'})
            with curl(lambda c: result(0, '{"reason":"BadDeviceToken"}', '400')): apns.verify()
            self.assertTrue(self.call('/v1/notifications/settings', 1)['apple']['ok'])
            with curl(lambda c: result(0, '{"reason":"InvalidProviderToken"}', '403')): apns.verify()
            status = self.call('/v1/notifications/settings', 1)
            self.assertFalse(status['ready']); self.assertIn('lehnt den Schlüssel', ' '.join(status['issues']))
            self.assertTrue(self.call('/v1/notifications/settings', 0)['partners'][0]['push']['registered'])

    def test_live_activity_labels(self):
        a, b = (u['id'] for u in self.app.config['users'][:2])
        self.assertIsNone(self.app.radio_label(a, b))
        self.call('/v1/radio/join', 0, 'POST', {'token': TOKEN}); self.assertEqual(self.app.radio_label(a, b), 'alone')
        self.call('/v1/radio/join', 1, 'POST', {'token': TOKEN}); self.assertEqual(self.app.radio_label(a, b), 'ready')
        self.call('/v1/radio/begin', 0, 'POST', {'transmission_id': str(uuid.uuid4())})
        self.assertEqual((self.app.radio_label(a, b), self.app.radio_label(b, a)), ('talking', 'listening'))
        self.assertEqual([server.network_label(p) for p in ({'network_type': 'cellular', 'network_detail': '4G'}, {'network_type': 'cellular'}, {'network_type': 'wifi'}, {})], ['4G', 'Mobil', 'WLAN', None])

    def test_refused_body_is_never_read_as_next_request(self):
        import http.client
        c = http.client.HTTPConnection('127.0.0.1', self.http.server_port)
        c.request('POST', '/v1/presence', json.dumps({'battery_level': 5}), {'Content-Type': 'application/json', 'Authorization': 'Bearer nope'})
        answer = c.getresponse(); self.assertIn(answer.status, (401, 426)); self.assertEqual(answer.getheader('Connection'), 'close'); c.close()

    def test_phone_hanging_up_is_not_an_error(self):
        import socket, struct
        with self.assertNoLogs(self.app.logger, 'ERROR'):
            for _ in range(20):
                s = socket.create_connection(('127.0.0.1', self.http.server_port))
                s.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack('ii', 1, 0))
                s.sendall(b'GET /health HTTP/1.1\r\nHost: x\r\n\r\n'); s.close()
            time.sleep(0.3)


class UpgradeTests(unittest.TestCase):
    def test_existing_database_and_config_survive(self):
        """A data folder without the 10.0 tables opens with every old row unchanged."""
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder); config = server.default_config()
            config['server'].update(host='127.0.0.1', port=0, data_directory=str(root / 'data'))
            config['apns'].update(bundle_id='eu.rjuhas.rjlove')
            app = server.RJLoveApplication(config, root / 'config.json'); user = config['users'][0]['id']
            app.notification_hub.settings(user); app.close()
            path = root / 'data' / 'rjlove.sqlite3'
            with sqlite3.connect(path) as db:
                for table in ('radio_transmissions', 'live_location', 'push_migrations'):
                    db.execute('DROP TABLE ' + table)
                db.execute("INSERT INTO records(id,kind,owner_id,payload,created_at,updated_at) VALUES('r','note',?,?,'2025-01-01T00:00:00Z','2025-01-01T00:00:00Z')", (user, json.dumps({'title': 'Bleibt'})))
            def dump():
                with sqlite3.connect(path) as db:
                    names = [r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
                    return {n: db.execute(f'SELECT * FROM "{n}"').fetchall() for n in names}
            before = dump()
            app = server.RJLoveApplication(config, root / 'config.json'); app.close()
            after = dump()
            for table, rows in before.items():
                self.assertEqual(rows, after[table], table)
            self.assertIn('radio_transmissions', after)


if __name__ == '__main__':
    unittest.main()
