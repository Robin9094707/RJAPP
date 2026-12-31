"""Release 13.9: songs in the chat, who is playing which, and the collection of stickers."""
import datetime as dt
import threading
import time
import unittest
import uuid
from unittest.mock import patch
from Tests import test_server131 as base

server = base.server
MUSIC = b'ID3' + b'ton' * 90
PNG = b'\x89PNG' + b'bild' * 60


class Server139Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)

    def song(self, who=0, name='Unser Lied.mp3', kind='audio', **more):
        asset = self.upload(who, MUSIC + uuid.uuid4().bytes, 'audio/mpeg', name)
        return asset, self.say(who, attachments=[{'asset_id': asset, 'kind': kind, 'name': name, 'mime': 'audio/mpeg', 'duration': 200, **more}])['id']
    def hear(self, who, message, asset, position=0, **more): return self.call('/v1/chat/hearing', who, 'POST', {'id': message, 'asset_id': asset, 'title': 'Unser Lied', 'position': position, 'duration': 200, 'playing': True, **more})
    def now(self, who): return self.call('/v1/chat', who)['hearing']

    # Playing

    def test_the_other_one_sees_the_song_and_how_far_it_is(self):
        asset, message = self.song(); self.assertIsNone(self.now(0))
        self.hear(1, message, asset, 12.34, artist='Die Band')
        seen = self.now(0); self.assertEqual((seen['record_id'], seen['asset_id'], seen['title'], seen['artist'], seen['position'], seen['playing']), (message, asset, 'Unser Lied', 'Die Band', 12.3, True))
        self.assertIsNone(self.now(1))
        self.hear(1, message, asset, 30, playing=False); self.assertFalse(self.now(0)['playing'])
        self.call('/v1/chat/hearing', 1, 'POST', {'active': False}); self.assertIsNone(self.now(0))

    def test_a_waiting_chat_learns_of_it_at_once_but_not_of_every_sign_of_life(self):
        asset, message = self.song(); state = self.call('/v1/chat', 0); answers = []
        wait = lambda: answers.append((self.call(f"/v1/chat?after={state['seq']}&state={state['state']}&wait=4", 0), time.monotonic()))
        thread = threading.Thread(target=wait); thread.start(); time.sleep(0.4); begun = time.monotonic()
        self.hear(1, message, asset); thread.join()
        self.assertEqual(answers[0][0]['hearing']['asset_id'], asset); self.assertLess(answers[0][1] - begun, 1)
        first = self.app.chat.version; time.sleep(0.3); self.hear(1, message, asset, 0.4)
        self.assertEqual((self.app.chat.version, self.now(0)['position']), (first, 0.0))
        self.hear(1, message, asset, 90); self.assertEqual(self.now(0)['position'], 90.0)

    def test_it_ends_by_itself(self):
        asset, message = self.song(); self.hear(1, message, asset)
        with patch.object(self.app.chat, 'HEARING_SECONDS', 40):
            real = time.monotonic
            with patch.object(server.time, 'monotonic', lambda: real() + 41): self.assertIsNone(self.app.chat.heard_now(self.other))
            self.hear(1, message, asset, 198)
            with patch.object(server.time, 'monotonic', lambda: real() + 8): self.assertIsNone(self.app.chat.heard_now(self.other))

    def test_only_a_song_from_the_chat_with_sensible_numbers(self):
        asset, message = self.song()
        send = lambda **m: self.error('/v1/chat/hearing', 1, 'POST', {'id': message, 'asset_id': asset, 'position': 1, 'duration': 200, **m})
        self.assertEqual(send(asset_id='fremd'), 404); self.assertEqual(send(id=str(uuid.uuid4())), 404)
        for wrong in (-1, True, '5', None): self.assertEqual(send(position=wrong), 400)
        self.assertIsNone(self.now(0))

    def test_songs_have_their_name_and_voices_stay_voices(self):
        summary = self.app.chat.summary
        item = lambda **m: {'attachments': [{'asset_id': 'x', 'kind': 'audio', **m}]}
        self.assertEqual(summary(item(name='Unser Lied.mp3')), '🎵 Unser Lied')
        self.assertEqual(summary(item(name='Unser Lied.flac', kind='file')), '🎵 Unser Lied')
        for voice in (item(name='Sprachnachricht.m4a'), item(), item(name='a.m4a', waveform=[0.2])): self.assertEqual(summary(voice), '🎙️ Sprachnachricht')
        self.assertEqual(summary(item(name='Karte.pdf', kind='file')), '📎 Karte.pdf')

    def test_a_song_is_not_written_down_by_itself(self):
        speech = self.app.speech
        with patch.object(speech, 'key', return_value='x'), patch.object(speech, 'automatic', return_value=True), patch.object(speech.queue, 'put_nowait') as queued:
            speech.arrived('a', {'attachments': [{'asset_id': 'x', 'kind': 'audio', 'name': 'Lied.mp3'}]}); queued.assert_not_called()
            speech.arrived('b', {'attachments': [{'asset_id': 'x', 'kind': 'audio', 'name': 'Sprachnachricht.m4a'}]}); queued.assert_called_once_with('b')
            speech.arrived('c', {'asset_ids': ['x'], 'media_kind': 'audio'}); self.assertEqual(queued.call_count, 2)

    # Stickers

    def sticker(self, who=0):
        asset = self.upload(who, PNG + uuid.uuid4().bytes, 'image/png', 'sticker.png')
        return asset, self.say(who, attachments=[{'asset_id': asset, 'kind': 'sticker', 'width': 100, 'height': 90}])['id']
    def shelf(self, who): return {s['attachment']['asset_id']: s for s in self.call('/v1/chat/stickers', who)['stickers']}
    def mark(self, who, action, *ids): return self.call('/v1/chat/stickers', who, 'POST', {'asset_ids': list(ids), 'action': action})

    def test_a_sticker_can_be_put_away_and_comes_back(self):
        one, message = self.sticker(); two, _ = self.sticker(1)
        self.assertEqual(set(self.shelf(0)), {one, two})
        self.mark(0, 'favorite', one); self.assertTrue(self.shelf(0)[one]['favorite'])
        self.mark(0, 'hide', one, two)
        self.assertTrue(all(s['hidden'] and not s['favorite'] for s in self.shelf(0).values()))
        # Only one's own collection. The message and the picture stay for both.
        self.assertFalse(any(s['hidden'] for s in self.shelf(1).values()))
        self.assertIn(message, [m['id'] for m in self.call('/v1/chat', 1)['messages']]); self.assertEqual(self.raw(f'/v1/assets/{one}', 1)[0], 200)
        self.mark(0, 'show', one); self.assertFalse(self.shelf(0)[one]['hidden']); self.assertTrue(self.shelf(0)[two]['hidden'])

    def test_the_collection_counts_and_sorts_by_last_use(self):
        one, _ = self.sticker(); two, _ = self.sticker(); self.say(1, attachments=[{'asset_id': one, 'kind': 'sticker'}])
        found = self.call('/v1/chat/stickers', 0)['stickers']
        self.assertEqual([(s['attachment']['asset_id'], s['used']) for s in found], [(one, 2), (two, 1)])
        for wrong in ({'asset_ids': [], 'action': 'hide'}, {'asset_ids': [one], 'action': 'weg'}, {'asset_ids': [one], 'action': ['hide']}, {'action': 'hide'}): self.assertEqual(self.error('/v1/chat/stickers', 0, 'POST', wrong), 400)
        self.mark(0, 'hide', 'unbekannt'); self.assertEqual(len(self.shelf(0)), 2)

    # Offline needs evidence

    def closed(self):
        self.a, self.b = self.app.life.app.partner_ids(self.user)[0], self.user
        self.now_ = server.utc_now(); life = self.app.life; life.now = lambda: self.now_; life.started -= dt.timedelta(days=1)
        life.seen(self.b, confirmed=True, answered=True); return life
    def later(self, seconds): self.now_ += dt.timedelta(seconds=seconds)

    def test_a_closed_app_without_answers_to_silent_questions_is_not_offline(self):
        life = self.closed()
        for _ in range(12): self.later(600); life.state(self.b)['probes'].append(self.now_); life.state(self.b)['open'] = life.state(self.b)['apart'] = True; self.assertIsNone(life.offline(self.b))

    def test_a_confirmation_faster_than_apples_answer_counts(self):
        life = self.closed(); begun = self.now_; self.later(1); life.seen(self.b, confirmed=True); life.pushed(self.b, begun)
        self.assertIsNone(life.state(self.b)['message']); self.later(1); life.pushed(self.b, self.now_); self.assertIsNotNone(life.state(self.b)['message'])

    def test_one_lost_confirmation_never_tells_the_other_one(self):
        life = self.closed()
        with patch.object(self.app.care, 'rules', return_value={'offline': True, 'battery': True, 'drives': True}), patch.object(server, 'utc_now', lambda: self.now_):
            told = lambda: self.app.care.watch_silence() or [e for e in self.events() if e == 'offline_alert']
            life.pushed(self.b); self.later(60); life.state(self.b)['probes'].append(self.now_); self.later(7200)
            self.assertFalse(life.offline(self.b)['sure']); self.assertEqual(told(), [])
            life.pushed(self.b); self.later(300); self.assertTrue(life.offline(self.b)['sure']); self.assertEqual(len(told()), 1)
    def events(self):
        with self.app.database.connect() as db: return [r[0] for r in db.execute('SELECT kind FROM events')]

    def test_the_app_knows_what_the_server_can(self):
        features = self.call('/v1/bootstrap', 0)['features']
        self.assertTrue(features['hearing_enabled'] and features['stickers_enabled'])


if __name__ == '__main__': unittest.main()
