"""Release 13.10: voice calls, protected photos and videos, and "diktiert einen Text"."""
import datetime as dt
import json
import tarfile
import threading
import time
import unittest
import urllib.error
import urllib.request
import uuid
from unittest.mock import patch
from Tests import test_server131 as base

server = base.server
JPEG = b'\xff\xd8' + b'bild' * 90
MOVIE = b'\0\0\0\x18ftypqt  ' + b'film' * 90
OLD = '13.9.0'
new = lambda: str(uuid.uuid4()).upper()


class Server1310Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)

    def refused(self, path, who, data=None, method=None, **more):
        try: self.raw(path, who, data, method, **more)
        except urllib.error.HTTPError as error: return error.code
        self.fail('nicht abgelehnt')

    # Protected media

    def guarded(self, who=0, mode='once', kind='image', **more):
        data = (JPEG if kind == 'image' else MOVIE) + uuid.uuid4().bytes
        asset = self.upload(who, data, 'image/jpeg' if kind == 'image' else 'video/quicktime', 'bild.jpg')
        message = self.say(who, guarded={'mode': mode, 'kind': kind, 'asset_id': asset, **({'duration': 9.0} if kind == 'video' else {}), **more})
        return asset, message, data
    def open(self, who, message): return self.call(f"/v1/chat/messages/{message['id']}/guard", who, 'POST', {'action': 'open'})['grant']
    def look(self, who, message, grant=None): return self.raw(f"/v1/chat/messages/{message['id']}/guarded", who, headers={'X-RJ-Guard': grant or self.open(who, message)})[1]
    def folder(self, asset): return self.app.data_directory / 'media'
    def files(self): return [p for p in (self.app.data_directory / 'media').rglob('*') if p.is_file() and p.name not in ('metadata.json',)]
    def told(self, who, message): return next(m for m in self.call('/v1/chat', who)['messages'] if m['id'] == message['id'])

    def test_once_is_shown_once_and_then_gone_from_the_disk(self):
        before = len(self.files()); asset, message, data = self.guarded(); self.assertEqual(len(self.files()), before + 1)
        self.assertEqual(self.look(1, message), data)
        self.assertIsNotNone(self.told(0, message)['guard']['opened_at'])
        self.assertEqual(self.error(f"/v1/chat/messages/{message['id']}/guard", 1, 'POST', {'action': 'open'}), 410)
        self.call(f"/v1/chat/messages/{message['id']}/guard", 1, 'POST', {'action': 'close'})
        self.assertEqual(len(self.files()), before); self.assertIsNotNone(self.told(0, message)['guard']['gone_at'])
        with self.app.database.connect() as db: self.assertIsNone(db.execute('SELECT 1 FROM assets WHERE id=?', (asset,)).fetchone())

    def test_once_goes_even_if_the_app_never_says_goodbye(self):
        before = len(self.files()); _, message, _ = self.guarded(); self.look(1, message); self.app.guard.sweep(); self.assertEqual(len(self.files()), before + 1)
        with self.app.database.connect() as db: db.execute("UPDATE guarded_media SET delete_at='2020-01-01T00:00:00Z'")
        self.app.guard.sweep(); self.assertEqual(len(self.files()), before)

    def test_unseen_stays_and_a_permission_alone_costs_nothing(self):
        _, message, data = self.guarded(); self.open(1, message); self.open(1, message)
        self.call(f"/v1/chat/messages/{message['id']}/guard", 1, 'POST', {'action': 'close'})
        self.app.guard.sweep(); self.app.cleanup(); self.assertEqual(self.look(1, message), data)

    def test_always_stays_for_both_and_goes_with_the_message(self):
        before = len(self.files()); asset, message, data = self.guarded(mode='always', kind='video')
        for who in (1, 1, 0): self.assertEqual(self.look(who, message), data)
        self.call(f"/v1/chat/messages/{message['id']}/guard", 1, 'POST', {'action': 'close'}); self.assertEqual(self.look(1, message), data)
        with self.app.database.connect() as db: db.execute("UPDATE assets SET created_at='2020-01-01T00:00:00Z'")
        self.app.cleanup(); self.assertEqual(self.look(1, message), data)
        self.call(f"/v1/chat/messages/{message['id']}", 0, 'DELETE'); self.assertEqual(len(self.files()), before)

    def test_no_other_way_to_the_bytes(self):
        asset, message, _ = self.guarded(mode='always')
        for who in (0, 1):
            self.assertEqual(self.refused(f'/v1/assets/{asset}', who), 404); self.assertEqual(self.refused(f'/v1/assets/{asset}/thumbnail', who), 404)
            self.assertEqual(self.error(f'/v1/assets/{asset}/playback', who, 'POST', {}), 404)
        path = f"/v1/chat/messages/{message['id']}/guard"; body = json.dumps({'action': 'open'}).encode()
        self.assertEqual(self.refused(path, 1, body, 'POST', version=OLD), 426)
        self.assertEqual(self.refused(path, 1, body, 'POST', headers={'X-RJ-Device': 'watch'}), 403)
        grant = self.open(1, message); there = f"/v1/chat/messages/{message['id']}/guarded"
        self.assertEqual(self.refused(there, 1, headers={'X-RJ-Guard': grant, 'X-RJ-Device': 'watch'}), 403)
        self.assertEqual(self.refused(there, 1, version=OLD, headers={'X-RJ-Guard': grant}), 426)
        self.assertEqual(self.refused(there, 0, headers={'X-RJ-Guard': grant}), 403); self.assertEqual(self.refused(there, 1), 403)
        everything = json.dumps([self.call('/v1/chat', 1), self.call('/v1/bootstrap', 1), self.call('/v1/chat/shared', 1), self.call('/v1/storage/media', 1), self.app.chat.feed(self.app.config['users'][1]['id'])])
        self.assertNotIn(asset, everything)

    def test_words_for_notifications_and_older_apps_but_no_picture(self):
        _, message, _ = self.guarded()
        with self.app.database.connect() as db: event = db.execute("SELECT * FROM events WHERE kind='record_chat' ORDER BY rowid DESC LIMIT 1").fetchone()
        self.assertEqual(event['body'], '🔒 Geschütztes Foto · einmal ansehen')
        self.assertIsNone(self.app.notification_hub.image_url({'payload': json.loads(event['payload'])}, self.app.config['users'][1]['id']))
        old = json.loads(self.raw('/v1/chat', 1, version=OLD)[1])['messages'][-1]; self.assertIn('Geschütztes Foto', old['payload']['text'])

    def test_the_protection_cannot_be_talked_away(self):
        asset, message, _ = self.guarded(mode='always')
        self.assertEqual(self.error(f"/v1/chat/messages/{message['id']}/edit", 0, 'POST', {'text': 'x'}), 400)
        self.assertEqual(self.error(f"/v1/chat/messages/{message['id']}/guard", 1, 'POST', {'action': 'copy'}), 400)
        send = lambda who, **m: self.error('/v1/chat/messages', who, 'POST', {'id': new(), **m})
        self.assertEqual(send(1, attachments=[{'asset_id': asset, 'kind': 'image'}]), 409)
        self.assertEqual(send(0, guarded={'mode': 'once', 'kind': 'image', 'asset_id': asset}), 409)
        plain = self.upload(0, JPEG + b'offen'); self.say(0, attachments=[{'asset_id': plain, 'kind': 'image'}])
        self.assertEqual(send(0, guarded={'mode': 'once', 'kind': 'image', 'asset_id': plain}), 409)
        film = self.upload(0, MOVIE, 'video/quicktime', 'f.mov')
        for wrong in ({'mode': 'nie'}, {'kind': 'audio'}, {'duration': 90}, {'duration': None}): self.assertEqual(send(0, guarded={'mode': 'once', 'kind': 'video', 'asset_id': film, 'duration': 5, **wrong}), 400)
        self.assertEqual(send(1, guarded={'mode': 'once', 'kind': 'video', 'asset_id': film, 'duration': 5}), 409)

    def test_the_sender_cannot_use_up_once_and_hears_of_screenshots(self):
        _, message, data = self.guarded()
        self.assertEqual(self.error(f"/v1/chat/messages/{message['id']}/guard", 0, 'POST', {'action': 'open'}), 403)
        self.call(f"/v1/chat/messages/{message['id']}/guard", 1, 'POST', {'action': 'captured'}); self.call(f"/v1/chat/messages/{message['id']}/guard", 0, 'POST', {'action': 'captured'})
        self.assertEqual(self.told(0, message)['guard']['captures'], 1); self.assertEqual(self.look(1, message), data)

    def test_a_backup_holds_no_copy_of_what_is_seen_once(self):
        once, message, _ = self.guarded(); always, _, _ = self.guarded(mode='always')
        with tarfile.open(self.app.backup()) as archive: names = '\n'.join(archive.getnames())
        with self.app.database.connect() as db: folder = lambda a: str(self.app.media_path(db.execute('SELECT path FROM assets WHERE id=?', (a,)).fetchone()[0]).parent.name); self.assertNotIn(folder(once), names); self.assertIn(folder(always), names)

    # Dictating

    def test_dictating_is_not_a_voice_message(self):
        self.call('/v1/chat/typing', 0, 'POST', {'kind': 'dictate'})
        self.assertEqual(self.call('/v1/chat', 1)['typing'], 'dictate')
        self.assertEqual(json.loads(self.raw('/v1/chat', 1, version=OLD)[1])['typing'], 'text')

    # Calls

    def ready(self, *who):
        for w in who or (0, 1): self.call('/v1/call/token', w, 'POST', {'token': '', 'environment': 'production'})
    def dial(self, who=0, **more): return self.call('/v1/call/start', who, 'POST', {'id': new(), **more})
    def act(self, what, who, call, **more): return self.call('/v1/call/' + what, who, 'POST', {'id': call['id'], **more})
    def state(self, who, call, **query): return self.call(f"/v1/call/state?id={call['id']}" + ''.join(f'&{k}={v}' for k, v in query.items()), who)
    def speak(self, who, call, data): return self.raw(f"/v1/call/audio?id={call['id']}", who, data, 'POST', headers={'X-RJ-Call': call['key']})[0]
    def hear(self, who, call, after=0, wait=0):
        with urllib.request.urlopen(urllib.request.Request(f"{self.base}/v1/call/audio?id={call['id']}&after={after}&wait={wait}", headers={'X-RJ-App-Version': server.APP_VERSION, 'X-RJ-Protocol': '5', 'X-RJ-Call': call['key']}), timeout=20) as answer: return int(answer.headers['X-RJ-Next']), answer.read()

    def test_a_call_from_ringing_to_the_card_in_the_chat(self):
        self.ready(); mine = self.dial(); self.assertEqual((mine['state'], mine['partner_ringing']), ('ringing', False))
        self.assertEqual(self.call('/v1/chat', 1)['call']['id'], mine['id'])
        self.assertNotIn('key', self.state(1, mine)); self.assertTrue(self.state(0, mine)['partner_ringing'])
        theirs = self.act('answer', 1, mine); self.assertEqual(theirs['state'], 'active'); self.assertNotEqual(theirs['key'], mine['key'])
        self.speak(0, mine, b'eins'); self.speak(0, mine, b'zwei'); self.assertEqual(self.hear(1, theirs), (2, b'einszwei')); self.assertEqual(self.hear(1, theirs, 2), (2, b''))
        self.speak(1, theirs, b'ja'); self.assertEqual(self.hear(0, mine), (1, b'ja'))
        self.act('signal', 0, mine, effect='heart', muted=True); seen = self.state(1, mine); self.assertEqual((seen['effects'], seen['partner_muted']), ([{'number': 1, 'effect': 'heart'}], True)); self.assertEqual(self.state(1, mine, effect=1)['effects'], [])
        self.assertEqual(self.act('end', 1, mine)['reason'], 'ended'); self.assertEqual(self.refused(f"/v1/call/audio?id={mine['id']}", 0, b'x', 'POST', headers={'X-RJ-Call': mine['key']}), 410)
        card = self.call('/v1/chat?events=1', 0)['events'][-1]; self.assertEqual((card['kind'], card['details']['reason']), ('call', 'ended'))
        self.assertEqual([e for e in json.loads(self.raw('/v1/chat?events=1', 0, version=OLD)[1])['events'] if e['kind'] == 'call'], [])
        self.assertEqual(self.call('/v1/call/history', 1)['calls'][0]['id'], mine['id']); self.assertIsNone(self.call('/v1/chat', 1)['call'])
        with self.app.database.connect() as db: self.assertIsNone(db.execute("SELECT 1 FROM events WHERE kind='missed_call'").fetchone())

    def test_the_voice_arrives_at_once(self):
        self.ready(); mine = self.dial(); theirs = self.act('answer', 1, mine); got = []
        thread = threading.Thread(target=lambda: got.append((self.hear(1, theirs, 0, 5), time.monotonic()))); thread.start(); time.sleep(0.3)
        begun = time.monotonic(); self.speak(0, mine, b'hallo'); thread.join(); self.assertEqual(got[0][0][1], b'hallo'); self.assertLess(got[0][1] - begun, 0.15)

    def test_old_sound_is_dropped_and_foreign_keys_hear_nothing(self):
        self.ready(); mine = self.dial(); self.speak(0, mine, b'zu frueh'); theirs = self.act('answer', 1, mine); self.assertEqual(self.hear(1, theirs)[1], b'')
        self.speak(0, mine, b'alt'); real = time.monotonic
        with patch.object(server.time, 'monotonic', lambda: real() + 4): self.speak(0, mine, b'neu')
        self.assertEqual(self.hear(1, theirs)[1], b'neu')
        self.assertEqual(self.refused(f"/v1/call/audio?id={mine['id']}", 1, b'x', 'POST', headers={'X-RJ-Call': 'geraten'}), 403)

    def test_missed_declined_and_cancelled(self):
        self.ready(); count = lambda: self.app.database.connect().execute("SELECT count(*) FROM events WHERE kind='missed_call'").fetchone()[0]
        call = self.dial(); self.assertEqual(self.act('end', 1, call)['reason'], 'declined'); self.assertEqual(count(), 0)
        call = self.dial(); self.assertEqual(self.act('end', 0, call)['reason'], 'cancelled'); self.assertEqual(count(), 1)
        with patch.object(server.CallService, 'RING_SECONDS', 0.5): call = self.dial(); time.sleep(2.5); self.assertEqual(self.state(0, call)['reason'], 'missed'); self.assertEqual(count(), 2)

    def test_a_silent_side_ends_the_call(self):
        self.ready(); call = self.dial(); self.act('answer', 1, call)
        with patch.object(server.CallService, 'LOST_SECONDS', 0.5): time.sleep(2.5)
        self.assertEqual(self.state(0, call)['reason'], 'lost')

    def test_quiet_time_and_an_older_app_over_there(self):
        self.assertEqual(self.error('/v1/call/start', 0, 'POST', {'id': new()}), 409); self.ready()
        with patch.object(self.app.notification_hub, 'quiet', return_value={'active': True, 'label': 'Schläft', 'until': None}):
            self.assertEqual(self.error('/v1/call/start', 0, 'POST', {'id': new()}), 409); self.assertEqual(self.dial(force=True)['state'], 'ringing')
        self.assertEqual(self.error('/v1/call/start', 1, 'POST', {'id': new()}), 409)

    def test_one_device_talks_the_other_stops_ringing(self):
        self.ready(); call = self.dial(); watch = {'X-RJ-Device': 'watch'}
        post = lambda what: json.loads(self.raw('/v1/call/' + what, 1, json.dumps({'id': call['id']}).encode(), 'POST', headers=watch)[1])
        self.assertIn('key', post('answer')); self.assertEqual(self.error('/v1/call/answer', 1, 'POST', {'id': call['id']}), 409)
        phone = self.state(1, call); self.assertEqual(phone['device'], 'watch'); self.assertNotIn('key', phone)
        self.assertEqual(self.act('end', 1, call)['state'], 'active'); self.assertEqual(post('end')['reason'], 'ended')

    def test_apple_wakes_the_right_device(self):
        self.enable_apns(); sent = []
        self.call('/v1/call/token', 1, 'POST', {'token': 'ab' * 32, 'environment': 'production'})
        self.register(1, 'de.rj.love.watchkitapp', 'cd' * 32); self.raw('/v1/call/token', 1, json.dumps({'token': 'cd' * 32}).encode(), 'POST', headers={'X-RJ-Device': 'watch'})
        def deliver(user, token, environment, payload, **more): sent.append((token[:2], more.get('topic'), more.get('push_type'), payload)); return '200', ''
        with patch.object(self.app.apns, 'deliver', deliver), patch.object(server.CallService, 'WATCH_AFTER', 0.5):
            call = self.dial(); time.sleep(2.6); rung = [s for s in sent if 'rj_call' in s[3]]; self.act('end', 0, call)
        self.assertEqual([s[:3] for s in rung], [('ab', 'de.rj.love.voip', 'voip'), ('cd', 'de.rj.love.watchkitapp', 'alert')]); self.assertEqual({s[3]['rj_call'] for s in rung}, {call['id']}); self.assertEqual(rung[1][3]['aps']['category'], 'RJ_CALL')


if __name__ == '__main__': unittest.main()
