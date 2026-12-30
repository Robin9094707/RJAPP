"""Release 12.0: the messenger, resumable uploads, safe clean-up and the upgrade from 11.0."""
import contextlib
import datetime as dt
import hashlib
import json
import os
import sqlite3
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
import uuid
from pathlib import Path
from unittest.mock import patch
from Tests import test_server100 as base

server = base.server
JPEG = b'\xff\xd8\xff\xe0' + b'preview' * 20


def ago(seconds):
    return (server.utc_now() - dt.timedelta(seconds=seconds)).isoformat().replace('+00:00', 'Z')


class Server120Tests(unittest.TestCase):
    setUp = base.Server100Tests.setUp
    tearDown = base.Server100Tests.tearDown
    request = base.Server100Tests.request
    call = base.Server100Tests.call
    enable_apns = base.Server100Tests.enable_apns
    register = base.Server100Tests.register
    error = base.Server100Tests.error

    def raw(self, path, who, data=None, method=None, version=server.APP_VERSION, headers=None):
        h = {'X-RJ-App-Version': version, 'X-RJ-Protocol': '5', 'Authorization': 'Bearer ' + self.tokens[who], **(headers or {})}
        with urllib.request.urlopen(urllib.request.Request(self.base + path, data=data, headers=h, method=method), timeout=20) as answer:
            return answer.status, answer.read()

    def upload(self, who, data, mime='image/jpeg', name='bild.jpg', piece=None):
        asset = self.call('/v1/assets', who, 'POST', {'mime_type': mime, 'size_bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'filename': name, 'chunked': True})['id']
        piece = piece or len(data)
        for start in range(0, len(data), piece): self.raw(f'/v1/assets/{asset}/chunk?offset={start}', who, data[start:start + piece], 'POST')
        return asset

    def say(self, who, text='', **more):
        return self.call('/v1/chat/messages', who, 'POST', {'id': str(uuid.uuid4()).upper(), 'text': text, **more})['message']

    def age(self, record_id, seconds):
        with self.app.database.connect() as db: db.execute('UPDATE records SET created_at=? WHERE id=?', (ago(seconds), record_id))

    def test_a_message_arrives_once_and_reports_delivered_and_read(self):
        start = self.call('/v1/chat', 1)
        body = {'id': str(uuid.uuid4()).upper(), 'text': 'Hallo du', 'effect': 'hearts'}
        first = self.call('/v1/chat/messages', 0, 'POST', body)['message']
        self.assertEqual(self.call('/v1/chat/messages', 0, 'POST', body)['message']['seq'], first['seq'])  # answer lost, sent again
        with self.app.database.connect() as db:
            self.assertEqual(db.execute("SELECT count(*) FROM events WHERE kind='record_chat'").fetchone()[0], 1)
        self.assertNotIn('delivered_at', first)
        news = self.call(f"/v1/chat?after={start['seq']}", 1)
        self.assertEqual([m['payload']['effect'] for m in news['messages']], ['hearts'])
        self.assertEqual(news['unread'], 1)
        mine = self.call(f"/v1/chat?after={first['seq']}", 0)['messages'][0]
        self.assertIn('delivered_at', mine); self.assertNotIn('read_at', mine)
        self.assertEqual(self.call('/v1/chat/read', 1, 'POST', {'through': body['id']})['read'], 1)
        self.assertEqual(self.call('/v1/chat/read', 1, 'POST', {'through': body['id']})['read'], 0)
        self.assertIn('read_at', self.call('/v1/chat', 0)['messages'][-1])
        self.assertEqual(self.call('/v1/chat', 1)['unread'], 0)
        self.assertIn(body['id'], [r['record_id'] for r in self.call('/v1/bootstrap', 0)['opened_records']])  # older apps see it as well

    def test_one_hour_is_checked_by_the_server(self):
        for action in ('edit', 'delete', 'old-delete', 'old-edit'):
            def act(record):
                if action == 'edit': self.call(f'/v1/chat/messages/{record}/edit', 0, 'POST', {'text': 'neu'})
                elif action == 'delete': self.call(f'/v1/chat/messages/{record}', 0, 'DELETE')
                elif action == 'old-delete': self.raw(f'/v1/records/{record}', 0, method='DELETE', version='11.0.0')
                else: self.call('/v1/records', 0, 'POST', {'id': record, 'kind': 'chat', 'payload': {'text': 'neu'}})
            within, late = self.say(0, 'a')['id'], self.say(0, 'b')['id']
            self.age(within, 3595); self.age(late, 3601)
            act(within)
            with self.assertRaises(urllib.error.HTTPError) as failure: act(late)
            self.assertEqual(failure.exception.code, 403); self.assertEqual(json.load(failure.exception)['error'], 'too_late')
            shown = {m['id']: m for m in self.call('/v1/chat', 1)['messages']}
            self.assertEqual(shown[late]['payload']['text'], 'b')
            if 'edit' in action: self.assertEqual(shown[within]['payload']['text'], 'neu'); self.assertIn('edited_at', shown[within]['payload'])
            else: self.assertTrue(shown[within]['deleted']); self.assertEqual(shown[within]['payload'], {})
        foreign = self.say(1, 'fremd')['id']
        self.assertEqual(self.error(f'/v1/chat/messages/{foreign}', 0, 'DELETE'), 403)
        self.assertEqual(self.error(f'/v1/chat/messages/{foreign}/edit', 0, 'POST', {'text': 'x'}), 403)

    def test_exact_boundary(self):
        moment = server.utc_now(); record = self.say(0, 'genau')['id']
        with self.app.database.connect() as db:
            db.execute('UPDATE records SET created_at=? WHERE id=?', (moment.isoformat().replace('+00:00', 'Z'), record))
            for seconds, allowed in ((3600, True), (3600.001, False)):
                with patch.object(server, 'utc_now', return_value=moment + dt.timedelta(seconds=seconds)):
                    with contextlib.nullcontext() if allowed else self.assertRaises(server.APIError): self.app.chat.own_recent(db, self.user, record, 'bearbeiten')

    def test_deleting_removes_words_and_files_everywhere(self):
        self.enable_apns()
        data = b'\xff\xd8' + os.urandom(5000); asset = self.upload(0, data)
        self.raw(f'/v1/assets/{asset}/thumbnail', 0, JPEG, 'POST')
        folder = next(self.app.data_directory.glob(f'media/assets/*/*/*/{asset}'))
        message = self.say(0, 'SEHRGEHEIM', attachments=[{'asset_id': asset, 'kind': 'image', 'width': 10, 'height': 10}])['id']
        self.call(f'/v1/chat/messages/{message}/react', 1, 'POST', {'emoji': '🦦'})
        self.call(f'/v1/chat/messages/{message}/pin', 1, 'POST', {})
        self.assertEqual(self.raw(f'/v1/assets/{asset}', 1)[1], data)
        self.assertEqual(self.raw(f'/v1/assets/{asset}/thumbnail', 1)[1], JPEG)
        before = self.call('/v1/chat', 1)['seq']
        self.call(f'/v1/chat/messages/{message}', 0, 'DELETE')
        self.assertFalse(folder.exists())
        self.assertEqual(self.error(f'/v1/assets/{asset}', 1), 404)
        self.assertTrue(self.call(f'/v1/chat?after={before}', 1)['messages'][0]['deleted'])
        with self.app.database.connect() as db:
            db.execute('PRAGMA wal_checkpoint(TRUNCATE)')
            for table in ('records', 'events', 'push_jobs'):
                self.assertFalse([r for r in db.execute(f'SELECT * FROM {table}') if 'SEHRGEHEIM' in str(tuple(r))], table)
            self.assertEqual(db.execute('SELECT count(*) FROM chat_reactions').fetchone()[0] + db.execute('SELECT count(*) FROM chat_pins').fetchone()[0], 0)
            # The visible trace survives the monthly clean-up.
            db.execute('UPDATE records SET deleted_at=? WHERE id=?', (ago(40 * 86400), message))
        self.assertNotIn(b'SEHRGEHEIM', self.app.database.path.read_bytes())
        self.app.cleanup()
        self.assertTrue(self.call('/v1/chat', 1)['messages'][-1]['deleted'])
        self.assertIn(message, self.call('/v1/bootstrap', 1)['deleted_record_ids'])
        self.assertEqual(self.error('/v1/records', 0, 'POST', {'id': message, 'kind': 'chat', 'payload': {'text': 'wieder da'}}), 410)

    def test_forwarded_media_survives_deleting_the_original(self):
        asset = self.upload(0, JPEG * 50)
        first = self.say(0, attachments=[{'asset_id': asset, 'kind': 'image'}])['id']
        self.assertEqual(self.error('/v1/chat/messages', 1, 'POST', {'id': str(uuid.uuid4()), 'attachments': [{'asset_id': str(uuid.uuid4()), 'kind': 'image'}], 'forwarded': True}), 409)
        second = self.say(1, attachments=[{'asset_id': asset, 'kind': 'image'}], forwarded=True)['id']
        self.call(f'/v1/chat/messages/{first}', 0, 'DELETE')
        self.assertEqual(self.raw(f'/v1/assets/{asset}', 0)[0], 200)
        self.assertFalse(self.call('/v1/chat', 0)['messages'][-1].get('deleted'), second)

    def test_stickers_are_collected_and_used_by_both(self):
        asset = self.upload(0, JPEG * 60, name='sticker.png'); item = [{'asset_id': asset, 'kind': 'sticker'}]
        # Nobody can send a file the other one has not shared yet.
        self.assertEqual(self.error('/v1/chat/messages', 1, 'POST', {'id': str(uuid.uuid4()), 'attachments': item}), 409)
        first = self.say(0, attachments=item)['id']
        self.assertEqual([m['id'] for m in self.call('/v1/chat/shared?kind=stickers', 1)['messages']], [first])
        self.assertEqual(self.call('/v1/chat/shared?kind=media', 1)['messages'], [])
        self.say(1, attachments=item)
        self.call(f'/v1/chat/messages/{first}', 0, 'DELETE')
        self.assertEqual(self.raw(f'/v1/assets/{asset}', 0)[0], 200)

    def test_reactions_replies_pins_search_and_typing(self):
        question = self.say(0, 'Kommst du über Köln?')['id']; answer = self.say(1, 'Ja', reply_to=question)
        self.assertEqual(answer['payload']['reply_to'], question)
        for emoji in ('❤️', '🏳️‍🌈', '👩‍❤️‍👨', '1️⃣', '‼️', '🇩🇪'):
            self.assertEqual(self.call(f'/v1/chat/messages/{question}/react', 1, 'POST', {'emoji': emoji})['message']['reactions'][0]['emoji'], emoji)
        for wrong in ('hallo', '1', ' ', 'a❤️'): self.assertEqual(self.error(f'/v1/chat/messages/{question}/react', 1, 'POST', {'emoji': wrong}), 400)
        with self.app.database.connect() as db: self.assertEqual(db.execute("SELECT count(*) FROM events WHERE kind='chat_reaction'").fetchone()[0], 1)
        self.assertEqual(self.call(f'/v1/chat/messages/{question}/react', 1, 'POST', {'emoji': None})['message']['reactions'], [])
        self.call(f'/v1/chat/messages/{question}/pin', 1, 'POST', {})
        self.assertEqual(self.call('/v1/chat', 0)['pinned'], [question])
        self.assertEqual([m['id'] for m in self.call('/v1/chat/search?q=K%C3%96LN', 0)['messages']], [question])
        self.assertEqual(self.call('/v1/chat/search?q=%25', 0)['messages'], [])
        state = self.call('/v1/chat', 0); answers = []
        waiting = threading.Thread(target=lambda: answers.append((self.call(f"/v1/chat?after={state['seq']}&state={state['state']}&wait=4", 0), time.monotonic())))
        waiting.start(); time.sleep(0.4); begun = time.monotonic()
        self.call('/v1/chat/typing', 1, 'POST', {'active': True}); waiting.join()
        self.assertEqual(answers[0][0]['typing'], 'text'); self.assertLess(answers[0][1] - begun, 1)
        self.call('/v1/chat/typing', 1, 'POST', {'active': False}); self.assertIsNone(self.call('/v1/chat', 0)['typing'])

    def test_the_look_changes_for_both_and_keeps_its_picture(self):
        picture = self.upload(0, JPEG * 9)
        self.call('/v1/chat/theme', 0, 'POST', {'theme': 'custom', 'bubble': '#FF3366', 'backdrop': 'photo', 'asset_id': picture, 'dim': 0.2})
        theme = self.call('/v1/chat', 1)['theme']
        self.assertEqual((theme['bubble'], theme['asset_id'], theme['changed_by']), ('#ff3366', picture, self.user))
        self.assertEqual(self.raw(f'/v1/assets/{picture}', 1)[0], 200)
        self.call('/v1/chat/theme', 1, 'POST', {'theme': 'rose', 'backdrop': 'photo', 'asset_id': picture})  # the other one keeps the picture
        with self.app.database.connect() as db: db.execute('UPDATE assets SET created_at=?', (ago(90 * 86400),))
        self.app.cleanup_assets(); self.assertEqual(self.raw(f'/v1/assets/{picture}', 0)[0], 200)
        self.call('/v1/chat/theme', 1, 'POST', {'theme': 'ocean', 'backdrop': 'ocean'})
        self.app.cleanup_assets(); self.assertEqual(self.error(f'/v1/assets/{picture}', 0), 404)
        self.assertEqual(self.error('/v1/chat/theme', 0, 'POST', {'theme': 'custom', 'bubble': 'red'}), 400)

    def test_history_pages_have_no_gaps_and_find_their_place(self):
        stamp = ago(500)
        with self.app.database.connect() as db:
            for i in range(95):  # many share one timestamp
                db.execute("INSERT INTO records VALUES(?,'chat',?,?,20,?,?,NULL)", (str(uuid.uuid4()), self.user if i % 2 else self.other, json.dumps({'text': f'n{i}'}), stamp if i < 60 else ago(400 - i), stamp))
        page = self.call('/v1/chat?limit=30', 0); seen = [m['id'] for m in page['messages']]
        while page['has_older']:
            page = self.call('/v1/chat?limit=30&before=' + seen[0], 0); seen = [m['id'] for m in page['messages']] + seen
        self.assertEqual((len(seen), len(set(seen))), (95, 95))
        middle = self.call(f'/v1/chat?limit=10&around={seen[40]}', 0)
        self.assertEqual([m['id'] for m in middle['messages']], seen[31:51]); self.assertTrue(middle['has_newer'] and middle['has_older'])
        self.assertEqual([m['id'] for m in self.call(f'/v1/chat?limit=10&newer={seen[50]}', 0)['messages']], seen[51:61])

    def test_no_change_is_missed_while_both_write(self):
        def write(who):
            for i in range(12): self.say(who, f'{who}-{i}')
        got, seq = set(), self.call('/v1/chat', 0)['seq']
        writers = [threading.Thread(target=write, args=(w,)) for w in (0, 1)]
        for w in writers: w.start()
        limit = time.monotonic() + 15
        while len(got) < 24 and time.monotonic() < limit:
            news = self.call(f'/v1/chat?after={seq}&wait=2', 0); seq = news['seq']; got |= {m['id'] for m in news['messages']}
        for w in writers: w.join()
        self.assertEqual(len(got), 24)
        self.assertTrue(self.call('/v1/chat?after=999999', 0)['reset'])

    def test_upload_goes_on_after_a_broken_connection(self):
        data = os.urandom(3_000_000); size = 1_000_000
        asset = self.call('/v1/assets', 0, 'POST', {'mime_type': 'video/mp4', 'size_bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest(), 'filename': 'film.mp4', 'chunked': True})['id']
        send = lambda start, part: json.loads(self.raw(f'/v1/assets/{asset}/chunk?offset={start}', 0, part, 'POST')[1])
        self.assertEqual(send(0, data[:size])['received'], size)
        self.assertEqual(send(0, data[:size])['received'], size)  # answer lost: the same piece again
        self.assertEqual(self.error('/v1/chat/messages', 0, 'POST', {'id': str(uuid.uuid4()), 'attachments': [{'asset_id': asset, 'kind': 'video'}]}), 409)
        with self.assertRaises(urllib.error.HTTPError) as gap: send(2 * size, data[2 * size:])
        self.assertEqual((gap.exception.code, json.load(gap.exception)['received']), (409, size))
        # The connection dies in the middle of a piece: nothing of it may stay.
        import http.client
        with contextlib.suppress(Exception):
            link = http.client.HTTPConnection('127.0.0.1', self.http.server_address[1], timeout=5)
            link.putrequest('POST', f'/v1/assets/{asset}/chunk?offset={size}')
            for k, v in {'X-RJ-App-Version': server.APP_VERSION, 'X-RJ-Protocol': '5', 'Authorization': 'Bearer ' + self.tokens[0], 'Content-Length': str(size)}.items(): link.putheader(k, v)
            link.endheaders(); link.send(data[size:size + 70_000]); link.sock.shutdown(2); link.close()
        time.sleep(0.3)
        with self.app.database.connect() as db: db.execute('UPDATE assets SET created_at=?', (ago(3 * 86400),))
        self.app.cleanup_assets()  # slow, but still moving: kept
        state = self.call(f'/v1/assets/{asset}/upload', 0); self.assertEqual((state['received'], state['ready']), (size, False))
        send(size, data[size:2 * size]); self.assertTrue(send(2 * size, data[2 * size:])['ready'])
        message = self.say(0, attachments=[{'asset_id': asset, 'kind': 'video', 'duration': 12.5, 'name': 'film.mp4'}])
        self.assertEqual(message['payload']['media_kind'], 'video')
        grant = self.call(f'/v1/assets/{asset}/playback', 1, 'POST', {})
        with urllib.request.urlopen(urllib.request.Request(f"{self.base}{grant['path']}?ticket={grant['ticket']}", headers={'Range': 'bytes=2999990-'})) as part:
            self.assertEqual((part.status, part.read()), (206, data[-10:]))
        self.assertEqual(self.error(f'/v1/assets/{asset}/upload', 1), 404)

    def test_damaged_and_abandoned_uploads(self):
        data = b'x' * 1000
        asset = self.call('/v1/assets', 0, 'POST', {'mime_type': 'text/html', 'size_bytes': 1000, 'sha256': hashlib.sha256(b'other').hexdigest(), 'filename': 'a.html', 'chunked': True})['id']
        with self.assertRaises(urllib.error.HTTPError) as failure: self.raw(f'/v1/assets/{asset}/chunk?offset=0', 0, data, 'POST')
        self.assertEqual(failure.exception.code, 422); self.assertEqual(self.call(f'/v1/assets/{asset}/upload', 0)['received'], 0)
        self.raw(f'/v1/assets/{asset}/chunk?offset=0', 0, data[:500], 'POST')
        part = next(self.app.data_directory.glob(f'media/assets/*/*/*/{asset}/upload.part'))
        used = self.upload(0, JPEG); self.say(0, attachments=[{'asset_id': used, 'kind': 'file', 'name': 'plan.pdf'}])
        spare = self.upload(0, JPEG + b'1')
        with self.app.database.connect() as db: db.execute('UPDATE assets SET created_at=?', (ago(3 * 86400),)); self.assertEqual(db.execute('SELECT mime_type FROM assets WHERE id=?', (asset,)).fetchone()[0], 'application/octet-stream')
        old = time.time() - 2 * 86400; os.utime(part, (old, old))
        stray = self.app.data_directory / 'media/assets/x/2026/01' / str(uuid.uuid4()); stray.mkdir(parents=True); (stray / 'original.jpg').write_bytes(b'photo'); os.utime(stray, (old, old))
        self.app.last_media_sweep = 0; self.app.cleanup_assets()
        self.assertEqual([self.call(f'/v1/assets/{used}/upload', 0)['ready'], self.error(f'/v1/assets/{asset}/upload', 0), self.error(f'/v1/assets/{spare}/upload', 0)], [True, 404, 404])
        self.assertEqual((self.app.data_directory / 'aussortiert' / stray.name / 'original.jpg').read_bytes(), b'photo')  # set aside, not destroyed
        self.assertFalse(stray.exists())

    def test_older_app_keeps_working(self):
        place = self.say(0, place={'latitude': 51.2, 'longitude': 6.7, 'name': 'Am Rhein'})
        document = self.upload(0, b'%PDF', 'application/pdf', 'Plan.pdf')
        self.say(0, attachments=[{'asset_id': document, 'kind': 'file', 'name': 'Plan.pdf'}])
        photo = self.upload(0, JPEG); self.say(0, 'Schau', attachments=[{'asset_id': photo, 'kind': 'image'}])
        old = json.loads(self.raw('/v1/bootstrap', 1, version='11.0.0')[1])['records']
        words = {r['payload'].get('text') for r in old if r['kind'] == 'chat'}
        self.assertEqual(words, {'📍 Am Rhein', '📎 Plan.pdf', 'Schau'})
        self.assertEqual(next(r for r in old if r['payload'].get('text') == 'Schau')['payload']['asset_ids'], [photo])
        self.assertEqual({r['payload'].get('text') for r in json.loads(self.raw('/v1/records/archive?kind=chat', 1, version='11.0.0')[1])['records']}, words)
        identifier = str(uuid.uuid4()); body = json.dumps({'id': identifier, 'kind': 'chat', 'payload': {'text': 'von der alten App'}}).encode()
        seq = self.call('/v1/chat', 0)['seq']
        for _ in range(2): self.raw('/v1/records', 1, body, 'POST', version='11.0.0', headers={'Content-Type': 'application/json'})
        self.assertEqual([m['id'] for m in self.call(f'/v1/chat?after={seq}', 0)['messages']], [identifier])
        self.assertIn('delivered_at', next(m for m in self.call('/v1/chat', 0)['messages'] if m['id'] == place['id']))

    def test_headphones_and_music_are_shared_and_checked(self):
        self.call('/v1/presence', 0, 'POST', {'audio': {'kind': 'airpods_pro', 'name': 'AirPods Pro', 'volume': 0.456, 'playing': True, 'limit': 0.4, 'limit_on': True, 'secret': 1}, 'music': {'title': 'Lied', 'artist': 'Band', 'x': 'y'}})
        seen = self.call('/v1/bootstrap', 1)['partners'][0]['presence']
        self.assertEqual(seen['audio'], {'kind': 'airpods_pro', 'name': 'AirPods Pro', 'playing': True, 'limit_on': True, 'volume': 0.46, 'limit': 0.4}); self.assertEqual(seen['music'], {'title': 'Lied', 'artist': 'Band'})
        self.call('/v1/presence', 0, 'POST', {'audio': {'kind': 'toaster'}, 'music': {'title': ''}})
        seen = self.call('/v1/bootstrap', 1)['partners'][0]['presence']; self.assertNotIn('audio', seen); self.assertNotIn('music', seen)

    def test_push_reports_delivery_and_keeps_ink_secret(self):
        self.enable_apns()
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver, patch.object(self.app.apns, 'issues', return_value=[]):
            self.register(1); asset = self.upload(0, JPEG)
            message = self.say(0, 'Psst', effect='ink', attachments=[{'asset_id': asset, 'kind': 'image'}])
            with self.app.database.connect() as db: event = dict(db.execute("SELECT * FROM events WHERE kind='record_chat'").fetchone())
            event['payload'] = json.loads(event['payload']); self.app.notification_hub.send(self.other, event)
            payload = deliver.call_args.args[3]
        self.assertNotIn('Psst', json.dumps(payload)); self.assertNotIn('rj_image', payload)
        address = self.base + urllib.parse.urlparse(payload['rj_delivered']).path
        urllib.request.urlopen(urllib.request.Request(address, data=b'{}', method='POST')).close()
        self.assertIn('delivered_at', next(m for m in self.call('/v1/chat', 0)['messages'] if m['id'] == message['id']))


class UpgradeTests(unittest.TestCase):
    """A database exactly as 11.0.0 left it."""
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); self.root = Path(self.tmp.name); self.file = self.root / 'rjlove.sqlite3'
        with contextlib.closing(sqlite3.connect(self.file)) as db:
            db.executescript((Path(__file__).parent / 'fixtures/schema-11.0.0.sql').read_text())
            for i in range(300):
                gone = i % 50 == 0
                db.execute("INSERT INTO records VALUES(?,?,?,?,?,?,?,?)", (f'r{i}', ('chat', 'group', 'moment')[i % 3], 'a' if i % 2 else 'b', json.dumps({'text': f'Text {i} äöü 💗'}), 20, ago(9000 + i), ago(9000 + i), ago(5) if gone else None))
            db.execute("INSERT INTO opened_records VALUES('r3','a',?)", (ago(8000),)); db.commit()
        self.before = self.dump(self.file)

    def tearDown(self): self.tmp.cleanup()

    @staticmethod
    def dump(file):
        with contextlib.closing(sqlite3.connect(file)) as db:
            return {name: sorted(map(repr, db.execute(f'SELECT * FROM "{name}"'))) for (name,) in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'").fetchall()}

    def copies(self): return list((self.root / 'backups').glob('*'))

    def test_upgrade_keeps_everything_and_backs_up_once(self):
        for _ in range(3): server.Database(self.file)
        after = self.dump(self.file)
        for table, rows in self.before.items(): self.assertEqual(rows, after[table], table)
        self.assertEqual(len(self.copies()), 1); self.assertEqual(self.dump(self.copies()[0]), self.before)

    def test_interrupted_upgrade_starts_again(self):
        original = server.Database.upgrade_chat
        class Broken:
            def __init__(self, db): self.db, self.count = db, 0
            def execute(self, sql, *args):
                self.count += 1
                if self.count == 5: raise KeyboardInterrupt()
                return self.db.execute(sql, *args)
        with patch.object(server.Database, 'upgrade_chat', lambda self, db: original(self, Broken(db))):
            with self.assertRaises(KeyboardInterrupt): server.Database(self.file)
        now = self.dump(self.file); self.assertNotIn('chat_counter', now); self.assertEqual({k: now[k] for k in self.before}, self.before)
        server.Database(self.file); self.assertIn('chat_counter', self.dump(self.file)); self.assertEqual(len(self.copies()), 1)

    def test_without_a_backup_nothing_is_touched(self):
        (self.root / 'backups').write_text('im Weg')
        with self.assertRaises(Exception): server.Database(self.file)
        self.assertEqual(self.dump(self.file), self.before)


if __name__ == '__main__': unittest.main()
