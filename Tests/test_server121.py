"""Release 12.1: spoken words as text and the chat on the Home Screen. OpenAI is always a stand-in here."""
import io
import json
import os
import sqlite3
import time
import unittest
import urllib.error
import urllib.request
from unittest.mock import patch
from Tests import test_server120 as base

server = base.server
KEY = 'sk-' + 'test-only-not-a-real-key-1234'
SOUND = b'\x00\x00\x00\x20ftypM4A ' + b'laut' * 300
WAVE = [{'asset_id': '', 'kind': 'audio', 'mime': 'audio/mp4', 'duration': 3.0}]


class OpenAI:
    """Answers instead of the real service and remembers what it was asked."""
    def __init__(self): self.calls, self.fail, self.before = [], None, None; self.real = urllib.request.urlopen
    def __call__(self, request, *args, **more):
        url = request if isinstance(request, str) else request.full_url
        if 'api.openai.com' not in url: return self.real(request, *args, **more)
        self.calls.append(request)
        if self.before: self.before()
        if self.fail: raise urllib.error.HTTPError(url, self.fail, 'x', {}, io.BytesIO(b'{"error":"' + KEY.encode() + b'"}'))
        return io.BytesIO(json.dumps({'data': [], 'text': 'Ich hab dich lieb', 'languages': []}).encode())


class Server121Tests(unittest.TestCase):
    for name in ('request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server120Tests, name)

    def setUp(self):
        base.Server120Tests.setUp(self)
        self.openai = OpenAI(); self.patch = patch('urllib.request.urlopen', self.openai); self.patch.start()
    def tearDown(self): self.patch.stop(); base.Server120Tests.tearDown(self)

    def voice(self, who=0):
        asset = self.upload(who, SOUND + os.urandom(8), 'audio/mp4', 'ton.m4a')
        return self.say(who, attachments=[WAVE[0] | {'asset_id': asset}])
    def message(self, record_id, who=0): return next(m for m in self.call('/v1/chat', who)['messages'] if m['id'] == record_id)
    def until(self, check):
        for _ in range(100):
            if value := check(): return value
            time.sleep(0.05)
        self.fail('Kam nicht an')

    def test_one_key_for_both_and_nobody_gets_it_back(self):
        self.assertFalse(self.call('/v1/speech', 0)['ready'])
        self.assertFalse(self.call('/v1/bootstrap', 0)['features']['speech_ready'])
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY})
        for who in (0, 1):
            status = self.call('/v1/speech', who)
            self.assertTrue(status['ready']); self.assertFalse(status['automatic']); self.assertEqual(status['hint'], KEY[-4:])
            self.assertNotIn(KEY, json.dumps(status)); boot = self.call('/v1/bootstrap', who)
            self.assertTrue(boot['features']['speech_ready']); self.assertNotIn(KEY, json.dumps(boot))
        self.assertEqual(self.app.speech.file.stat().st_mode & 0o777, 0o600)
        with sqlite3.connect(self.app.database.path) as db: self.assertNotIn(KEY, '\n'.join(db.iterdump()))
        self.call('/v1/speech', 1, 'POST', {'api_key': ''})
        self.assertFalse(self.call('/v1/speech', 0)['ready'])

    def test_a_key_for_something_else_sends_nothing_by_itself(self):
        self.app.config.setdefault('openai', {})['api_key'] = KEY
        status = self.call('/v1/speech', 0); self.assertTrue(status['ready']); self.assertFalse(status['automatic'])
        self.voice(); time.sleep(0.3); self.assertEqual(self.openai.calls, [])
        self.call('/v1/speech', 0, 'POST', {'automatic': True}); self.assertTrue(self.call('/v1/speech', 1)['automatic'])

    def test_a_wrong_key_changes_nothing(self):
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY})
        self.assertEqual(self.error('/v1/speech', 0, 'POST', {'api_key': 'falsch'}), 400)
        self.openai.fail = 401
        self.assertEqual(self.error('/v1/speech', 0, 'POST', {'api_key': KEY + 'x'}), 400)
        self.assertEqual(self.app.speech.key(), KEY)

    def test_voice_messages_get_their_words_for_both(self):
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY, 'automatic': True})
        sent = self.voice()
        words = self.until(lambda: self.message(sent['id'], 1)['payload'].get('transcript'))
        self.assertEqual(words, 'Ich hab dich lieb')
        body = self.openai.calls[-1].data
        self.assertIn(b'gpt-transcribe', body); self.assertIn(b'filename="aufnahme.m4a"', body); self.assertIn(SOUND, body)
        self.assertEqual(self.call('/v1/chat/search?q=lieb', 1)['messages'][0]['id'], sent['id'])
        self.assertIn('Ich hab dich lieb', self.app.chat.feed(self.app.partner_ids(sent['owner_id'])[0])['messages'][-1]['text'])
        asked = len(self.openai.calls)
        self.call(f'/v1/chat/messages/{sent["id"]}/transcribe', 1, 'POST', {})
        self.assertEqual(len(self.openai.calls), asked)  # paid for only once

    def test_only_on_request_when_automatic_is_off(self):
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY, 'automatic': False})
        sent = self.voice(); time.sleep(0.3)
        self.assertNotIn('transcript', self.message(sent['id'])['payload'])
        self.assertEqual(self.call(f'/v1/chat/messages/{sent["id"]}/transcribe', 1, 'POST', {})['message']['payload']['transcript'], 'Ich hab dich lieb')
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY})
        self.assertFalse(self.call('/v1/speech', 0)['automatic'])

    def test_without_key_or_with_trouble_the_message_stays(self):
        sent = self.voice()
        self.assertEqual(self.error(f'/v1/chat/messages/{sent["id"]}/transcribe', 1, 'POST', {}), 409)
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY}); self.openai.fail = 429
        with self.assertRaises(urllib.error.HTTPError) as caught: self.raw(f'/v1/chat/messages/{sent["id"]}/transcribe', 1, b'{}', 'POST')
        with caught.exception as answer: self.assertEqual(answer.code, 502); self.assertNotIn(KEY.encode(), answer.read())
        self.assertIn(sent['id'], [m['id'] for m in self.call('/v1/chat', 1)['messages']])

    def test_deleted_while_being_written_down(self):
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY, 'automatic': False})
        sent = self.voice()
        def gone(): self.openai.before = None; self.app.chat.delete(sent['owner_id'], sent['id'])
        self.openai.before = gone
        self.assertEqual(self.error(f'/v1/chat/messages/{sent["id"]}/transcribe', 0, 'POST', {}), 404)
        self.assertEqual(self.message(sent['id'])['payload'], {})

    def test_dictation_is_not_stored(self):
        self.call('/v1/speech', 0, 'POST', {'api_key': KEY})
        with self.app.database.connect() as db: before = db.execute('SELECT count(*) FROM assets').fetchone()[0], db.execute('SELECT count(*) FROM records').fetchone()[0]
        status, answer = self.raw('/v1/speech/dictate', 1, SOUND, 'POST', headers={'Content-Type': 'audio/mp4'})
        self.assertEqual(json.loads(answer)['text'], 'Ich hab dich lieb')
        with self.app.database.connect() as db: self.assertEqual(before, (db.execute('SELECT count(*) FROM assets').fetchone()[0], db.execute('SELECT count(*) FROM records').fetchone()[0]))

    def test_the_widget_sees_the_end_of_the_chat(self):
        self.say(0, 'Hallo du'); self.say(0, 'Geheim', effect='ink'); gone = self.say(0, 'Weg damit')
        self.call(f'/v1/chat/messages/{gone["id"]}', 0, 'DELETE')
        path = self.call('/v1/bootstrap', 1)['features']['widget_url']; path = path[path.index('/widget/'):]
        chat = json.loads(self.raw(path + '/feed', 1)[1])['chat']
        self.assertEqual(chat['unread'], 2); self.assertEqual([m['mine'] for m in chat['messages']], [False, False])
        text = json.dumps(chat, ensure_ascii=False); self.assertIn('Hallo du', text); self.assertNotIn('"Geheim"', text); self.assertNotIn('Weg damit', text)


if __name__ == '__main__': unittest.main()
