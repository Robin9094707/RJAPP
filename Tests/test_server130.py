"""Release 13.0: everything the two share as small cards in the chat, and one search for all of it."""
import base64
import json
import os
import sqlite3
import unittest
import urllib.parse
import uuid
from unittest.mock import patch
from Tests import test_server120 as base

server = base.server
SOUND = b'\x00\x00\x00\x20ftypM4A ' + b'laut' * 30


def new(): return str(uuid.uuid4()).upper()


class Server130Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server120Tests, name)

    def fart(self, who=0, title='Der leise Klassiker', **more):
        body = {'id': new(), 'title': title, 'caption': '', 'category': 'Ninja', 'duration': 2.0, 'waveform': [0.2, 0.9], 'audio_base64': base64.b64encode(SOUND + os.urandom(4)).decode(), **more}
        return self.call('/v1/farts', who, 'POST', body)['id']
    def record(self, who, kind, **payload):
        return self.call('/v1/records', who, 'POST', {'id': new(), 'kind': kind, 'payload': payload})['id']
    def cards(self, who=1, query=''): return self.call('/v1/chat?events=1' + query, who)['events']
    def find(self, text, who=0, **more): return self.call('/v1/search?' + urllib.parse.urlencode({'q': text, **more}), who)
    def notices(self, kind):
        with self.app.database.connect() as db: return db.execute('SELECT count(*) FROM events WHERE kind=?', (kind,)).fetchone()[0]

    def test_a_new_fart_is_one_card_and_one_notification(self):
        start = self.call('/v1/chat?events=1', 1); clip = self.fart()
        news = self.call(f"/v1/chat?after={start['seq']}&events=1", 1)
        self.assertEqual([(e['kind'], e['refs'], e['details']['clip']['title']) for e in news['events']], [('fart', [clip], 'Der leise Klassiker')])
        self.assertEqual(self.notices('fart_clip'), 1); self.assertEqual(news['unread'], 0); self.assertEqual(news['messages'], [])
        self.call(f'/v1/farts/{clip}/rating', 1, 'POST', {'overall': 5, 'power': 4, 'style': 3, 'comment': 'Wow'})
        again = self.call(f"/v1/chat?after={news['seq']}&events=1", 0)['events']
        self.assertEqual(len(again), 1); self.assertEqual(again[0]['id'], news['events'][0]['id']); self.assertEqual(again[0]['details']['clip']['ratings'][0]['overall'], 5)
        self.call(f'/v1/farts/{clip}', 0, 'DELETE')
        self.assertTrue(self.call(f"/v1/chat?after={again[0]['seq']}&events=1", 1)['events'][0]['deleted']); self.assertEqual(self.cards(), [])

    def test_an_older_app_notices_nothing(self):
        start = self.call('/v1/chat', 1); self.fart(); self.record(0, 'wish', title='Meer')
        page = self.call('/v1/chat', 1); news = self.call(f"/v1/chat?after={start['seq']}", 1)
        for answer in (page, news): self.assertNotIn('events', answer); self.assertEqual(answer['messages'], []); self.assertEqual(answer['unread'], 0)
        self.assertEqual(news['state'], start['state'])

    def test_what_was_there_before_the_update_stays_out_of_the_chat(self):
        self.fart()
        with self.app.database.connect() as db:
            for table in ('chat_events', 'chat_event_refs'): db.execute(f'DELETE FROM {table}')
        server.Database(self.app.database.path)
        self.assertEqual(self.cards(), []); self.assertEqual(len(self.call('/v1/bootstrap', 1)['farts']), 1)

    def test_hearts_gather_until_somebody_writes(self):
        def heart(who): self.call('/v1/thoughts', who, 'POST', {'id': new()})
        for _ in range(3): heart(0)
        self.assertEqual([(e['kind'], e['count']) for e in self.cards()], [('heart', 3)])
        heart(1); self.say(0, 'Hallo'); heart(1)
        self.assertEqual([(e['owner_id'] == self.cards()[0]['owner_id'], e['count']) for e in self.cards()], [(True, 3), (False, 1), (False, 1)])

    def test_the_same_thing_twice_is_one_card(self):
        body = {'id': new(), 'kind': 'wish', 'payload': {'title': 'Ans Meer'}}
        self.call('/v1/records', 0, 'POST', body); body['payload']['title'] = 'Ans Mittelmeer'; self.call('/v1/records', 0, 'POST', body)
        cards = self.cards(); self.assertEqual([(c['count'], c['details']['title']) for c in cards], [(1, 'Ans Mittelmeer')])
        self.call('/v1/records/' + body['id'], 1, 'DELETE'); self.assertEqual(self.cards(), [])

    def test_private_things_stay_covered(self):
        day = self.app.local_day()
        self.call('/v1/daily-question', 0, 'POST', {'day': day, 'question': 'Was war schön?', 'answer': 'GEHEIMEANTWORT'})
        self.record(0, 'diary', title='Ein Tag', text='GEHEIMESEITE', day=day)
        self.record(0, 'poop', title='Thron', text='', location='GEHEIMERORT', latitude=1.0, longitude=2.0, captured_at=server.iso_now(), duration=3, rating=4, emoji='💩')
        shown = json.dumps(self.cards())
        for word in ('GEHEIMEANTWORT', 'GEHEIMESEITE', 'GEHEIMERORT', 'latitude'): self.assertNotIn(word, shown)
        card = next(c for c in self.cards() if c['kind'] == 'question'); self.assertFalse(card['details']['answered'])
        self.assertEqual(self.find('geheimeantwort', 1)['results'], []); self.assertEqual(len(self.find('geheimeantwort', 0)['results']), 1)
        self.call('/v1/daily-question', 1, 'POST', {'day': day, 'question': 'Was war schön?', 'answer': 'Du'})
        self.assertTrue(all(c['details']['both'] for c in self.cards() if c['kind'] == 'question')); self.assertEqual(len(self.find('geheimeantwort', 1)['results']), 1)

    def test_a_card_can_be_answered(self):
        self.fart(); card = self.cards()[0]['id']
        message = self.say(1, 'Respekt', reply_event=card)
        self.assertEqual(message['payload']['reply_event'], card)
        for n in range(3): self.say(0, str(n))
        page = self.call('/v1/chat?events=1&limit=2', 0); self.assertEqual(page['events'], [])
        page = self.call(f"/v1/chat?events=1&limit=2&before={page['messages'][0]['id']}", 0); self.assertEqual([e['id'] for e in page['events']], [card])

    def test_cards_belong_to_their_page(self):
        first = self.say(0, 'a'); self.fart(title='Alt'); [self.say(0, str(n)) for n in range(3)]; self.fart(title='Neu')
        titles = lambda page: [e['details']['clip']['title'] for e in page['events']]
        page = self.call('/v1/chat?events=1&limit=2', 1); self.assertEqual(titles(page), ['Neu'])
        self.assertEqual(titles(self.call(f"/v1/chat?events=1&limit=2&before={page['messages'][0]['id']}", 1)), ['Alt'])
        self.assertEqual(titles(self.call(f"/v1/chat?events=1&limit=1&newer={first['id']}", 1)), ['Alt'])

    def test_a_painted_picture_and_a_document(self):
        note = new(); self.call('/v1/love-notes', 0, 'POST', {'id': note, 'kind': 'drawing', 'caption': 'Für dich', 'image': base64.b64encode(b'\x89PNG\r\n\x1a\n' + b'0' * 40).decode()})
        asset = self.upload(0, b'%PDF-1.4 text', 'application/pdf', 'Mietvertrag.pdf')
        self.call('/v1/documents/files', 0, 'POST', {'folder_id': None, 'asset_id': asset})
        cards = {c['kind']: c for c in self.cards()}
        self.assertTrue(cards['lovenote']['details']['picture']); self.assertEqual(cards['document']['details']['title'], 'Mietvertrag.pdf')
        self.call('/v1/documents/files/' + cards['document']['refs'][0], 0, 'DELETE'); self.call('/v1/love-notes/' + note, 1, 'DELETE'); self.assertEqual(self.cards(), [])

    def test_search_finds_everything_and_forgives(self):
        self.say(0, 'Wir fahren nach München zum Weihnachtsmarkt'); self.say(1, 'Schau https://example.com/kaffee')
        photo = self.upload(0, b'\xff\xd8' + os.urandom(50)); self.say(0, 'Sonnenuntergang', attachments=[{'asset_id': photo, 'kind': 'image'}])
        self.fart(title='Donner über München'); self.record(1, 'calendar', title='Zahnarzt', start_at='2027-02-03T10:00:00Z', end_at='2027-02-03T11:00:00Z')
        groups = lambda *a, **k: sorted(r['group'] for r in self.find(*a, **k)['results'])
        self.assertEqual(groups('münchen'), ['fart', 'message']); self.assertEqual(groups('MUENCHEN'), ['fart', 'message']); self.assertEqual(groups('munchen'), ['fart', 'message'])
        self.assertEqual(groups('Weinachtsmarkt'), ['message']); self.assertEqual(groups('Sonenuntergang'), ['photo']); self.assertEqual(groups('zahnartz'), ['date'])
        self.assertEqual(groups('kaffee'), ['link']); self.assertEqual(groups('münchen', kinds='fart'), ['fart']); self.assertEqual(self.find('münchen', kinds='fart')['counts'], {'fart': 1, 'message': 1})
        self.assertEqual(groups('', kinds='date'), ['date']); self.assertEqual(groups('zahnarzt', **{'to': '2027-02-03T00:00:00Z'}), []); self.assertEqual(groups('xylophon'), [])
        self.assertEqual(self.error('/v1/search?q=a&kinds=quatsch', 0), 400)
        with self.assertRaises(Exception): self.request('/v1/search?q=a')

    def test_invisible_ink_is_not_given_away(self):
        self.say(0, 'Ich habe eine Überraschung', effect='ink')
        found = self.find('überraschung', 1)['results']; self.assertEqual(len(found), 1); self.assertNotIn('Überraschung', json.dumps(found, ensure_ascii=False))

    def test_quiet_plan_is_silent_but_lights_the_display(self):
        self.enable_apns(); self.register(1); hub = self.app.notification_hub
        plan = {'id': 'a', 'enabled': True, 'label': '', 'start': '00:00', 'end': '00:00', 'days': list(range(7)), 'timezone': 'Europe/Berlin'}
        event = {'id': new(), 'kind': 'record_chat', 'title': 'a', 'body': 'b', 'payload': {}}
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver, patch.object(self.app.apns, 'issues', return_value=[]):
            self.register(1); hub.save(self.other, {'quiet_schedules': [plan]})
            self.assertEqual(hub.send(self.other, event), 'sent'); aps = deliver.call_args.args[3]['aps']
            self.assertEqual(aps['interruption-level'], 'active'); self.assertNotIn('sound', aps)
            hub.save(self.other, {'quiet_wakes_screen': False}); hub.send(self.other, event)
            self.assertEqual(deliver.call_args.args[3]['aps']['interruption-level'], 'passive')

    def test_everybody_chooses_sound_vibration_or_silence(self):
        self.enable_apns(); self.register(1); hub = self.app.notification_hub; sounds = {}
        chat, wake = ({'id': new(), 'kind': kind, 'title': 'a', 'body': 'b', 'payload': {}} for kind in ('record_chat', 'wake_request'))
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver, patch.object(self.app.apns, 'issues', return_value=[]):
            self.register(1)
            for style in ('sound', 'vibrate', 'silent'):
                hub.save(self.other, {'message_alert': style}); hub.send(self.other, chat); sounds[style] = deliver.call_args.args[3]['aps'].get('sound')
                hub.send(self.other, wake); self.assertEqual(deliver.call_args.args[3]['aps']['sound'], 'rj-alarm.caf')
            self.assertEqual(sounds, {'sound': 'default', 'vibrate': 'rj-silent.caf', 'silent': None})
            with self.assertRaises(server.APIError): hub.save(self.other, {'message_alert': 'laut'})
            level = lambda: (hub.send(self.other, chat), deliver.call_args.args[3]['aps']['interruption-level'])[1]
            self.assertEqual(level(), 'active'); hub.save(self.other, {'break_focus': True}); self.assertEqual(level(), 'time-sensitive')
            self.assertFalse(hub.settings(self.user)['break_focus'])  # everybody decides for their own phone

    def test_a_broken_card_never_stops_the_original(self):
        with sqlite3.connect(self.app.database.path) as db: db.execute('DROP TABLE chat_event_refs')
        self.app.logger.disabled = True
        self.assertTrue(self.fart()); self.assertEqual(len(self.call('/v1/bootstrap', 1)['farts']), 1)


if __name__ == '__main__': unittest.main()
