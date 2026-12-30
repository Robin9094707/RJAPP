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

    def test_the_new_effects_are_accepted_and_unknown_ones_are_not(self):
        for effect in ('snow', 'bubbles', 'aurora', 'butterflies', 'sunrise', 'hearts'):
            sent = self.call('/v1/chat/messages', 0, 'POST', {'id': new(), 'text': 'Schau', 'effect': effect})
            self.assertEqual(sent['message']['payload']['effect'], effect)
        self.assertEqual(self.error('/v1/chat/messages', 0, 'POST', {'id': new(), 'text': 'Schau', 'effect': 'erdbeben'}), 400)

    def test_a_running_quiet_plan_is_seen_by_both_and_can_be_changed_for_once(self):
        import datetime as dt
        hub = self.app.notification_hub; now = server.utc_now().replace(microsecond=0)
        clock = lambda hours: (now + dt.timedelta(hours=hours)).strftime('%H:%M')
        plan = {'id': 'a', 'enabled': True, 'label': 'Schlafe', 'start': clock(-2), 'end': clock(3), 'days': list(range(7)), 'timezone': 'UTC'}
        me = lambda: (self.call('/v1/bootstrap', 0).get('my_presence') or {}).get('quiet')
        other = lambda: (self.call('/v1/bootstrap', 1)['partners'][0]['presence'] or {}).get('quiet')
        self.assertIsNone(me()); user = self.call('/v1/bootstrap', 0)['me']['id']
        hub.save(user, {'quiet_schedules': [plan, plan | {'id': 'b', 'end': clock(4)}]})
        self.assertEqual(me()['label'], 'Schlafe'); self.assertEqual(me(), other())
        # Off for this one time, both overlapping plans; tomorrow it counts again and the plan itself is untouched.
        self.assertFalse(self.call('/v1/quiet', 0, 'POST', {'until': ''})['quiet']['active']); self.assertIsNone(other())
        self.assertTrue(hub.quiet(user, now + dt.timedelta(hours=24))['active'])
        self.assertEqual(len(hub.settings(user)['quiet_schedules']), 2)
        # Another end for once, shorter than the plan.
        end = now + dt.timedelta(minutes=30)
        self.assertTrue(self.call('/v1/quiet', 0, 'POST', {'until': end.isoformat()})['quiet']['active'])
        self.assertEqual(server.parse_iso(other()['until']), end); self.assertFalse(hub.quiet(user, end + dt.timedelta(minutes=1))['active'])
        self.assertEqual(self.error('/v1/quiet', 0, 'POST', {'until': (now + dt.timedelta(hours=30)).isoformat()}), 400)
        # "Do not disturb" from the status ends the same way, the words stay.
        self.call('/v1/status', 0, 'POST', {'status_message': 'Kino', 'dnd_until': (now + dt.timedelta(hours=2)).isoformat()}); self.assertEqual(other()['label'], 'Kino')
        self.assertFalse(self.call('/v1/quiet', 0, 'POST', {'until': ''})['quiet']['active'])
        self.assertEqual(self.call('/v1/bootstrap', 0)['my_presence']['status_message'], 'Kino')
        # A changed plan counts at once.
        hub.save(user, {'quiet_schedules': [plan | {'end': clock(2)}]}); self.assertIsNotNone(other())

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
            hub.save(self.other, {'message_alert': 'sound'}); self.assertEqual(level(), 'active'); self.assertEqual(deliver.call_args.args[3]['aps']['sound'], 'default')
            with self.app.database.connect() as db: db.execute("UPDATE notification_settings SET payload=json_set(payload,'$.break_focus',json('true')) WHERE user_id=?", (self.other,))
            self.assertEqual(level(), 'active')  # an "on" stored by an older version was only its default
            urgent = {**chat, 'payload': {'notification_priority': 'urgent'}}; hub.send(self.other, urgent); self.assertEqual(deliver.call_args.args[3]['aps']['interruption-level'], 'time-sensitive')
            hub.save(self.other, {'break_focus': True}); self.assertEqual(level(), 'time-sensitive'); hub.save(self.other, {'volume': 5}); self.assertEqual(level(), 'time-sensitive')
            self.assertFalse(hub.settings(self.user)['break_focus'])  # everybody decides for their own phone
            hub.save(self.other, {'break_focus': False}); self.assertEqual(level(), 'active')

    def test_a_bereal_tells_whether_it_was_seen(self):
        wish = new(); self.call('/v1/photo-requests', 0, 'POST', {'id': wish, 'title': 'Bitte lächeln'})
        photo = self.upload(1, b'\xff\xd8\xff' + os.urandom(60))
        poster = base64.b64encode(b'\xff\xd8\xffklein').decode()
        record = self.call(f'/v1/photo-requests/{wish}/reply', 1, 'POST', {'asset_id': photo, 'caption': 'Unser Jetzt', 'poster_base64': poster})['id']
        card = lambda who: next(c for c in self.cards(who) if c['kind'] == 'instant')
        shown = card(1)['details']['pictures']; self.assertEqual([(p['id'], p['asset_id'], p['caption']) for p in shown], [(record, photo, 'Unser Jetzt')]); self.assertNotIn('seen_at', shown[0])
        self.assertNotIn(poster, json.dumps(card(1)))
        self.call(f'/v1/records/{record}/opened', 1, 'POST', {}); self.assertNotIn('seen_at', card(1)['details']['pictures'][0])  # the own look does not count
        before = self.call('/v1/chat?events=1', 1)['seq']; self.call(f'/v1/records/{record}/opened', 0, 'POST', {})
        news = self.call(f'/v1/chat?after={before}&events=1', 1)['events']; self.assertTrue(news[0]['details']['pictures'][0]['seen_at'])
        self.call(f'/v1/records/{record}/opened', 0, 'POST', {}); self.assertEqual(self.call(f"/v1/chat?after={news[0]['seq']}&events=1", 1)['events'], [])

    def test_a_profile_picture_is_seen_by_the_other(self):
        picture = b'\xff\xd8\xff\xe0' + os.urandom(2000)
        self.assertNotIn('avatar', self.call('/v1/bootstrap', 1)['partners'][0])
        stamp = self.call('/v1/avatar', 0, 'POST', {'image_base64': base64.b64encode(picture).decode()})['avatar']
        self.assertEqual(self.call('/v1/bootstrap', 1)['partners'][0]['avatar'], stamp); self.assertEqual(self.call('/v1/bootstrap', 0)['me']['avatar'], stamp)
        with self.app.database.connect() as db: owner = db.execute('SELECT user_id FROM avatars').fetchone()[0]
        self.assertEqual(self.app.avatar(owner), picture)
        self.assertEqual(self.raw(f'/v1/avatar/{owner}', 1, b'', 'GET')[0], 200)
        for wrong in (base64.b64encode(b'GIF89a').decode(), '%%%'):
            with self.assertRaises(server.APIError): self.app.set_avatar(owner, {'image_base64': wrong})
        self.call('/v1/avatar', 0, 'POST', {}); self.assertNotIn('avatar', self.call('/v1/bootstrap', 1)['partners'][0])

    def test_a_suggested_picture_waits_for_a_yes(self):
        def picture(): return base64.b64encode(b'\xff\xd8\xff\xe0' + os.urandom(500)).decode()
        def events(kind):
            with self.app.database.connect() as db: return db.execute('SELECT count(*) FROM events WHERE kind=?', (kind,)).fetchone()[0]
        first = picture(); stamp = self.call('/v1/avatar/suggest', 0, 'POST', {'image_base64': first})['suggested']
        self.call('/v1/avatar/suggest', 0, 'POST', {'image_base64': first}); self.assertEqual(events('avatar_suggested'), 1)
        me = self.call('/v1/bootstrap', 1)['me']; self.assertEqual(me['avatar_suggestion'], stamp); self.assertNotIn('avatar', me)
        self.assertEqual(self.call('/v1/bootstrap', 0)['partners'][0]['avatar_suggestion'], stamp)
        self.assertEqual(self.raw('/v1/avatar/suggestion', 1, b'', 'GET')[0], 200)
        newer = self.call('/v1/avatar/suggest', 0, 'POST', {'image_base64': picture()})['suggested']
        user = next(u['id'] for u in self.app.config['users'] if u['id'] == me['id'])
        with self.assertRaises(server.APIError): self.app.answer_avatar(user, {'accept': True, 'stamp': stamp})  # not the picture that was shown
        self.assertEqual(self.call('/v1/avatar/suggestion', 1, 'POST', {'accept': True, 'stamp': newer})['avatar'], newer)
        me = self.call('/v1/bootstrap', 1)['me']; self.assertEqual(me['avatar'], newer); self.assertNotIn('avatar_suggestion', me); self.assertEqual(events('avatar_accepted'), 1)
        last = self.call('/v1/avatar/suggest', 0, 'POST', {'image_base64': picture()})['suggested']
        self.call('/v1/avatar/suggestion', 1, 'POST', {'accept': False, 'stamp': last}); self.assertEqual(self.call('/v1/bootstrap', 1)['me']['avatar'], newer); self.assertEqual(events('avatar_accepted'), 1)
        self.call('/v1/avatar/suggest', 0, 'POST', {'image_base64': picture()}); self.call('/v1/avatar/suggest', 0, 'POST', {}); self.assertNotIn('avatar_suggestion', self.call('/v1/bootstrap', 1)['me'])

    def test_a_status_may_last_a_day_but_quiet_time_only_eight_hours(self):
        def later(hours): return (server.utc_now() + server.dt.timedelta(hours=hours)).isoformat().replace('+00:00', 'Z')
        def status(**body):
            try: return self.raw('/v1/status', 0, json.dumps({'status_message': 'Ich schlafe gerade', **body}).encode(), 'POST')[0]
            except server.urllib.error.HTTPError as error: return error.code
        self.assertLess(status(status_expires_at=later(24)), 300)
        self.assertEqual(self.call('/v1/bootstrap', 1)['partners'][0]['presence']['status_message'], 'Ich schlafe gerade')
        self.assertEqual(status(status_expires_at=later(25)), 400); self.assertEqual(status(dnd_until=later(9)), 400); self.assertLess(status(dnd_until=later(8), status_expires_at=later(24)), 300)

    def test_the_other_sees_what_is_being_sent(self):
        for kind, shown in (('send_photo', 'send_photo'), ('send_pdf', 'send_pdf'), ('audio', 'audio'), ('quatsch', 'text')):
            self.call('/v1/chat/typing', 0, 'POST', {'active': True, 'kind': kind}); self.assertEqual(self.call('/v1/chat', 1)['typing'], shown)
        self.say(0, 'da'); self.assertIsNone(self.call('/v1/chat', 1)['typing'])

    def test_topics_are_shared_found_and_never_touch_the_conversation(self):
        first, second = self.say(0, 'Das Hotel am See')['id'], self.say(1, 'Fahrkarten')['id']
        self.call('/v1/chat', 0); self.call('/v1/chat', 1); before = self.call('/v1/chat', 1)  # the first look marks messages as delivered
        self.call(f'/v1/chat/messages/{first}/tags', 0, 'POST', {'tags': ['Urlaub', '#Wichtig']})
        self.call(f'/v1/chat/messages/{second}/tags', 1, 'POST', {'tags': [' urlaub ']})
        after = self.call('/v1/chat', 1); self.assertEqual((before['seq'], before['messages']), (after['seq'], after['messages']))
        tags = {t['name']: (t['count'], t['chosen']) for t in self.call(f'/v1/chat/tags?message={second}', 0)['tags']}
        self.assertEqual(tags, {'Urlaub': (2, True), 'Wichtig': (1, False)})
        self.assertEqual({m['id'] for m in self.call('/v1/chat/shared?kind=tag&tag=Urlaub', 0)['messages']}, {first, second})
        self.assertEqual({r['id'] for r in self.find('urlaub')['results']}, {first, second})
        self.call(f'/v1/chat/messages/{first}/tags', 1, 'POST', {'tags': []}); self.assertEqual([t['name'] for t in self.call('/v1/chat/tags', 0)['tags']], ['Urlaub'])
        with self.assertRaises(server.APIError): self.app.chat.set_tags(self.user, first, {'tags': ['x' * 31]})

    def test_shared_pictures_can_start_at_a_day(self):
        first = self.say(0, 'https://example.com/a')['id']; self.say(0, 'https://example.com/b')
        with self.app.database.connect() as db: db.execute("UPDATE records SET created_at='2026-01-02T10:00:00Z' WHERE id=?", (first,))
        self.assertEqual([m['id'] for m in self.call('/v1/chat/shared?kind=links&until=2026-02-01T00:00:00Z', 1)['messages']], [first])

    def test_a_broken_card_never_stops_the_original(self):
        with sqlite3.connect(self.app.database.path) as db: db.execute('DROP TABLE chat_event_refs')
        self.app.logger.disabled = True
        self.assertTrue(self.fart()); self.assertEqual(len(self.call('/v1/bootstrap', 1)['farts']), 1)


if __name__ == '__main__': unittest.main()
