"""Release 13.3: messages for later, silent ones, surprises, what became of a fart, clearing out, videos and one live stream."""
import base64
import datetime as dt
import json
import os
import struct
import threading
import time
import unittest
import urllib.request
import uuid
from unittest.mock import patch
from Tests import test_server130 as base

server = base.server
new = base.new
UTC = dt.timezone.utc
at = lambda *parts: dt.datetime(*parts, tzinfo=UTC)
PNG = b'\x89PNG\r\n\x1a\n' + b'bild' * 50
NEW = {'X-RJ-App-Version': '13.3.0'}


class Base133(unittest.TestCase):
    for name in ('request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say', 'fart', 'record', 'cards'): locals()[name] = getattr(base.Server130Tests, name)
    def setUp(self): base.Server130Tests.setUp(self); self.plans = self.app.plans
    def tearDown(self): base.Server130Tests.tearDown(self)
    def chat(self, who=1): return [m for m in self.call('/v1/chat', who)['messages']]
    def texts(self, who=1): return [m['payload'].get('text') for m in self.chat(who)]
    def uid(self, who): return self.app.config['users'][who]['id']
    def rows(self, sql, *args):
        with self.app.database.connect() as db: return [dict(r) for r in db.execute(sql, args)]
    def do(self, sql, *args):
        with self.app.database.connect() as db: db.execute(sql, args)
    def until(self, check, seconds=5):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            if value := check(): return value
            time.sleep(0.02)
        self.fail('Kam nicht an')
    def live(self, who, marks='', wait=0, more=''):
        after = '&after=999999' if marks and not more else ''
        return self.call(f'/v1/chat?events=1&live={marks or 1}&wait={wait}{more}{after}', who)
    @staticmethod
    def marks(answer): return ','.join(f'{k}.{v}' for k, v in answer['live_marks'].items())


class PlanTests(Base133):
    def setUp(self):
        super().setUp()
        # The clock of the plans belongs to the test; its own thread sleeps, so nothing happens by itself.
        self.plans.close(); self.plans.stop.clear(); self.clock = at(2027, 1, 10, 12, 0); self.plans.now = lambda: self.clock
    def plan(self, who=0, text='Später', start='2027-01-10T20:00', repeat='none', message=None, **more):
        return self.call('/v1/chat/scheduled', who, 'POST', {'id': new(), 'message': message or {'text': text}, 'start_local': start, 'timezone': 'Europe/Berlin', 'repeat': repeat, **more})['item']
    def list(self, who=0): return self.call('/v1/chat/scheduled', who)['items']
    def go(self, *moment): self.clock = at(*moment); return self.plans.tick()

    def test_it_is_sent_once_at_its_time_and_nobody_knows_before(self):
        before = self.live(1); item = self.plan()
        self.assertEqual(item['next_at'], '2027-01-10T19:00:00.000Z')
        self.assertEqual((self.list(1), self.texts()), ([], []))
        self.assertEqual(self.live(1, self.marks(before))['live'], {})
        self.assertNotIn('Später', json.dumps(self.call('/v1/bootstrap', 1)))
        self.assertEqual(self.go(2027, 1, 10, 18, 59, 59), 0)
        self.assertEqual(self.go(2027, 1, 10, 19, 0), 1); self.assertEqual(self.go(2027, 1, 10, 19, 1), 0)
        self.assertEqual((self.texts(), self.list()), (['Später'], []))
        self.assertEqual(len(self.rows("SELECT 1 FROM events WHERE kind='record_chat'")), 1)

    def test_a_crash_in_the_middle_neither_loses_nor_doubles(self):
        self.plan(); original = self.app.chat.notify
        with patch.object(self.app.chat, 'notify', side_effect=RuntimeError('Stromausfall')): self.assertEqual(self.go(2027, 1, 10, 19, 0), 0)
        self.assertEqual(self.texts(), [])
        self.assertEqual(self.go(2027, 1, 10, 19, 0, 5), 1); self.assertEqual(self.texts(), ['Später'])
        # Even if the plan itself were set back, its message has the same ID and exists only once.
        self.do("UPDATE scheduled_messages SET state='waiting'"); self.go(2027, 1, 10, 19, 0, 9)
        self.assertEqual(self.texts(), ['Später'])

    def test_many_senders_at_once_send_once(self):
        self.plan(repeat='daily'); self.clock = at(2027, 1, 10, 19, 0)
        threads = [threading.Thread(target=self.plans.tick) for _ in range(8)]
        for t in threads: t.start()
        for t in threads: t.join()
        self.assertEqual(self.texts(), ['Später'])

    def test_a_new_server_process_sends_what_was_due_once(self):
        self.plan(text='Einmal'); self.plan(text='Täglich', repeat='daily', start='2027-01-10T21:00')
        again = server.PlanService(self.app); again.now = lambda: at(2027, 1, 15, 12, 0); again.start()
        try: self.until(lambda: len(self.texts()) >= 2); time.sleep(0.3)
        finally: again.close()
        self.assertEqual(sorted(self.texts()), ['Einmal', 'Täglich'])  # five days off: not five messages
        self.assertEqual([i['next_at'] for i in self.list()], ['2027-01-15T20:00:00.000Z'])

    def test_taking_it_back_in_the_last_second(self):
        for i in range(12):
            item = self.plan(text=f'Knapp {i}'); self.clock = at(2027, 1, 10, 19, 0); answer = {}
            def withdraw():
                try: answer.update(self.call(f"/v1/chat/scheduled/{item['id']}", 0, 'DELETE'))
                except urllib.error.HTTPError as e: answer.update(code=e.code)
            sender = threading.Thread(target=self.plans.tick); back = threading.Thread(target=withdraw)
            for t in ((sender, back) if i % 2 else (back, sender)): t.start()
            sender.join(); back.join(); self.plans.tick()
            self.assertEqual(answer == {'removed': True}, f'Knapp {i}' not in self.texts(), answer)
            self.assertIn(answer, ({'removed': True}, {'code': 409})); self.clock = at(2027, 1, 10, 12, 0)

    def test_summer_time_keeps_the_time_on_the_clock(self):
        self.clock = at(2027, 3, 26, 12, 0); item = self.plan(start='2027-03-27T08:00', repeat='daily'); times = [item['next_at']]
        for _ in range(2): self.clock = server.parse_iso(times[-1]); self.plans.tick(); times.append(self.list()[0]['next_at'])
        self.assertEqual([t[:16] for t in times], ['2027-03-27T07:00', '2027-03-28T06:00', '2027-03-29T06:00'])

    def test_a_time_that_does_not_exist_or_exists_twice(self):
        row = lambda start, repeat='daily': {'start_local': start, 'timezone': 'Europe/Berlin', 'repeat': repeat, 'days': '[]', 'until': None}
        follow = self.plans.following
        # 28 March 2027, 02:30 is skipped by the clocks: once, at the next real time.
        self.assertEqual(follow(row('2027-03-20T02:30'), at(2027, 3, 27, 12)), at(2027, 3, 28, 1, 30))
        self.assertEqual(follow(row('2027-03-20T02:30'), at(2027, 3, 28, 1, 30)), at(2027, 3, 29, 0, 30))
        # 31 October 2027, 02:30 comes twice: only the first one counts.
        self.assertEqual(follow(row('2027-10-20T02:30'), at(2027, 10, 30, 12)), at(2027, 10, 31, 0, 30))
        self.assertEqual(follow(row('2027-10-20T02:30'), at(2027, 10, 31, 0, 30)), at(2027, 11, 1, 1, 30))

    def test_the_31st_the_29th_of_february_and_weekdays(self):
        def run(start, repeat, count, **more):
            row = {'start_local': start, 'timezone': 'UTC', 'repeat': repeat, 'days': json.dumps(more.get('days', [])), 'until': more.get('until')}
            found, moment = [], dt.datetime.fromisoformat(start).replace(tzinfo=UTC) - dt.timedelta(seconds=1)
            for _ in range(count):
                moment = self.plans.following(row, moment)
                if not moment: break
                found.append(moment.date().isoformat())
            return found
        self.assertEqual(run('2027-01-31T09:00', 'monthly', 5), ['2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30', '2027-05-31'])
        self.assertEqual(run('2028-02-29T09:00', 'yearly', 5), ['2028-02-29', '2029-02-28', '2030-02-28', '2031-02-28', '2032-02-29'])
        self.assertEqual(run('2027-01-10T09:00', 'weekly', 3), ['2027-01-10', '2027-01-17', '2027-01-24'])
        self.assertEqual(run('2027-01-10T09:00', 'weekdays', 4, days=[0, 4]), ['2027-01-11', '2027-01-15', '2027-01-18', '2027-01-22'])
        self.assertEqual(run('2027-01-10T09:00', 'daily', 9, until='2027-01-12'), ['2027-01-10', '2027-01-11', '2027-01-12'])

    def test_pause_skip_change_and_send_now(self):
        item = self.plan(repeat='daily'); path = '/v1/chat/scheduled/' + item['id']
        self.assertEqual(self.call(path + '/skip', 0, 'POST', {})['item']['next_at'][:10], '2027-01-11')
        self.assertEqual(self.go(2027, 1, 10, 19, 0), 0)
        self.assertTrue(self.call(path + '/pause', 0, 'POST', {'paused': True})['item']['paused'])
        self.assertEqual(self.go(2027, 1, 13, 12, 0), 0)
        self.assertEqual(self.call(path + '/pause', 0, 'POST', {'paused': False})['item']['next_at'][:16], '2027-01-13T19:00')
        changed = self.call(path + '/edit', 0, 'POST', {'message': {'text': 'Neu', 'color': '#ff0000'}, 'start_local': '2027-01-14T07:15'})['item']
        self.assertEqual((changed['message']['text'], changed['next_at'][:16]), ('Neu', '2027-01-14T06:15'))
        key = new()
        for _ in range(2): self.assertEqual(self.call(path + '/send', 0, 'POST', {'message_id': key})['message']['id'], key)
        self.assertEqual(self.texts(), ['Neu']); self.assertEqual(self.list()[0]['next_at'][:16], '2027-01-14T06:15')
        self.assertEqual(self.error(path + '/edit', 0, 'POST', {'message': {'text': 'x'}, 'revision': 1}), 409)
        for action in ('edit', 'pause', 'skip', 'send'): self.assertEqual(self.error(path + '/' + action, 1, 'POST', {'message_id': new(), 'paused': True}), 404)
        self.assertEqual(self.error(path, 1, 'DELETE'), 404)
        once = '/v1/chat/scheduled/' + self.plan(start='2027-01-20T10:00')['id']
        self.assertEqual(self.error(once + '/skip', 0, 'POST', {}), 400)

    def test_lost_answers_and_wrong_input(self):
        body = {'id': new(), 'message': {'text': 'Einmal'}, 'start_local': '2027-01-10T20:00', 'timezone': 'Europe/Berlin'}
        for _ in range(3): self.call('/v1/chat/scheduled', 0, 'POST', body)
        self.assertEqual(len(self.list()), 1)
        self.call('/v1/chat/scheduled/' + body['id'], 0, 'DELETE'); self.assertTrue(self.call('/v1/chat/scheduled/' + body['id'], 0, 'DELETE')['removed'])
        self.call('/v1/chat/scheduled', 0, 'POST', body); self.assertEqual(self.list(), [])
        for wrong in ({'start_local': '2027-01-10T08:00'}, {'start_local': '2027-02-30T08:00'}, {'timezone': 'Mond/Krater'}, {'repeat': 'stündlich'}, {'repeat': 'weekdays'}, {'repeat': 'daily', 'until': '2026-01-01'}, {'message': {}}, {'message': None}):
            self.assertEqual(self.error('/v1/chat/scheduled', 0, 'POST', body | {'id': new()} | wrong), 400, wrong)

    def test_pictures_wait_with_it_and_survive_the_cleanup(self):
        asset = self.upload(0, PNG, 'image/png', 'bild.png')
        item = self.plan(message={'attachments': [{'asset_id': asset, 'kind': 'image', 'mime': 'image/png'}], 'effect': 'hearts', 'silent': True})
        before = self.call('/v1/storage', 1)['users'][self.uid(0)]['photos']; self.assertEqual(before, 0)
        self.assertEqual(self.call('/v1/storage', 0)['users'][self.uid(0)]['photos'], len(PNG))
        self.assertEqual(self.call('/v1/bootstrap', 1)['storage_by_user'][self.uid(0)] + len(PNG), self.call('/v1/bootstrap', 0)['storage_by_user'][self.uid(0)])
        self.do("UPDATE assets SET created_at='2020-01-01T00:00:00Z'"); self.app.cleanup_assets()
        self.assertEqual(len(self.rows('SELECT 1 FROM assets')), 1)
        self.go(2027, 1, 10, 19, 0); sent = self.chat()[0]['payload']
        self.assertEqual((sent['attachments'][0]['asset_id'], sent['effect'], sent['silent']), (asset, 'hearts', True))
        self.assertEqual(self.raw(f'/v1/assets/{asset}', 1)[1], PNG)

    def test_a_missing_attachment_is_told_and_not_sent_empty(self):
        asset = self.upload(0, PNG, 'image/png', 'bild.png'); self.plan(message={'text': 'Mit Bild', 'attachments': [{'asset_id': asset, 'kind': 'image', 'mime': 'image/png'}]})
        self.do('DELETE FROM assets'); self.assertEqual(self.go(2027, 1, 10, 19, 0), 0)
        self.assertEqual(self.texts(), []); self.assertEqual(self.list()[0]['state'], 'failed'); self.assertIn('Anhang', self.list()[0]['problem'])


class SilentTests(Base133):
    def test_silent_beats_every_setting_on_every_way(self):
        self.enable_apns(); hub = self.app.notification_hub
        event = lambda silent: {'id': new(), 'kind': 'record_chat', 'title': 'A', 'body': 'Hallo', 'payload': {'record_id': new(), 'notification_priority': 'urgent', **({'silent': True} if silent else {})}}
        with patch.object(self.app.apns, 'deliver', return_value=('200', '')) as deliver, patch.object(self.app.apns, 'issues', return_value=[]):
            self.register(1)
            for silent in (True, False):
                self.assertEqual(hub.send(self.uid(1), event(silent)), 'sent'); aps = deliver.call_args.args[3]['aps']
                self.assertEqual('sound' in aps, not silent); self.assertEqual(aps.get('interruption-level') == 'passive', silent)
                self.assertEqual(deliver.call_args.args[3].get('rj_silent', False), silent)
    def test_it_is_marked_and_stays_marked_after_an_edit(self):
        sent = self.say(0, 'Psst', silent=True); self.assertTrue(self.chat()[0]['payload']['silent'])
        self.assertEqual(json.loads(self.rows("SELECT payload FROM events WHERE kind='record_chat'")[0]['payload'])['silent'], True)
        self.call(f"/v1/chat/messages/{sent['id']}/edit", 0, 'POST', {'text': 'Pssst'}); self.assertTrue(self.chat()[0]['payload']['silent'])
        self.say(0, 'Laut'); self.assertNotIn('silent', self.chat()[-1]['payload'])


class SurpriseTests(Base133):
    def make(self, who=0, **more): return self.call('/v1/chat/surprises', who, 'POST', {'id': new(), 'effect': 'lanterns', 'text': 'Ich denk an dich', **more})['item']
    def waiting(self, who=1): return self.live(who)['live']['surprises']['waiting']
    def mine(self, who=0): return self.call('/v1/chat/surprises', who)['items']

    def test_it_waits_silently_and_plays_exactly_once(self):
        item = self.make()
        self.assertEqual([s['id'] for s in self.waiting()], [item['id']]); self.assertEqual(self.waiting(0), [])
        self.assertEqual(self.mine(1), []); self.assertEqual(self.rows('SELECT 1 FROM events') + self.rows('SELECT 1 FROM push_jobs'), [])
        self.assertFalse(self.call(f"/v1/chat/surprises/{item['id']}/seen", 0, 'POST', {})['seen'])
        self.assertTrue(self.call(f"/v1/chat/surprises/{item['id']}/seen", 1, 'POST', {})['seen'])
        self.assertFalse(self.call(f"/v1/chat/surprises/{item['id']}/seen", 1, 'POST', {})['seen'])
        self.assertEqual(self.waiting(), []); self.assertTrue(self.mine()[0]['seen_at'])
        self.assertEqual(self.error(f"/v1/chat/surprises/{item['id']}/edit", 0, 'POST', {'text': 'Zu spät'}), 409)

    def test_an_old_app_gets_nothing_and_the_surprise_waits(self):
        self.make(); old = json.dumps([self.call('/v1/bootstrap', 1), self.call('/v1/chat?events=1', 1)])
        self.assertNotIn('Ich denk an dich', old); self.assertIsNone(self.mine()[0]['seen_at'])

    def test_change_and_take_back(self):
        item = self.make(); path = '/v1/chat/surprises/' + item['id']
        self.assertEqual(self.call(path + '/edit', 0, 'POST', {'text': 'Neu', 'effect': 'galaxy'})['item']['effect'], 'galaxy')
        self.assertEqual(self.waiting()[0]['text'], 'Neu')
        self.assertEqual(self.error(path, 1, 'DELETE'), 404)
        self.assertIsNone(self.call(path, 0, 'DELETE')['seen_at']); self.assertEqual((self.waiting(), self.mine()), ([], []))
        self.assertFalse(self.call(path + '/seen', 1, 'POST', {})['seen'])
        self.assertEqual(self.error('/v1/chat/surprises', 0, 'POST', {'id': new(), 'effect': 'erdbeben'}), 400)
        late = server.iso(server.utc_now() + dt.timedelta(days=2)); self.make(not_before=late); self.assertEqual(self.waiting(), [])


class FartTests(Base133):
    def clip(self, key, who=0): return next(e['details']['clip'] for e in self.cards(who) if e['refs'] == [key])
    def test_sent_delivered_heard(self):
        key = self.fart(); own = self.clip(key)
        self.assertTrue(own['tracked']); self.assertNotIn('delivered_at', own)  # looking at it oneself delivers nothing
        self.cards(1); self.assertTrue(self.clip(key)['delivered_at']); self.assertNotIn('heard_at', self.clip(key))
        self.call(f'/v1/farts/{key}/heard', 0, 'POST', {}); self.assertNotIn('heard_at', self.clip(key))
        first = self.call(f'/v1/farts/{key}/heard', 1, 'POST', {})['heard_at']; time.sleep(0.01)
        self.assertEqual(self.call(f'/v1/farts/{key}/heard', 1, 'POST', {})['heard_at'], first)
        self.assertEqual(self.clip(key)['heard_at'], first)
    def test_delivered_by_the_notification(self):
        key = self.fart(); url = self.call('/v1/bootstrap', 1)['features']['widget_url']; self.do('DELETE FROM fart_receipts')
        self.raw(url[url.index('/widget/'):] + '/delivered/' + key, 1, b'{}', 'POST'); self.assertTrue(self.clip(key)['delivered_at'])
    def test_nothing_is_invented_for_old_ones(self):
        key = self.fart(); self.do("UPDATE fart_clips SET created_at='2025-01-01T00:00:00.000Z'"); self.cards(1); old = self.clip(key)
        self.assertFalse({'tracked', 'delivered_at', 'heard_at'} & set(old))
        self.call(f'/v1/farts/{key}/heard', 1, 'POST', {}); self.assertTrue(self.clip(key)['heard_at']); self.assertNotIn('tracked', self.clip(key))
    def test_a_removed_comment_changes_the_card(self):
        key = self.fart(); comment = self.call(f'/v1/farts/{key}/comments', 1, 'POST', {'id': new(), 'text': 'Wow'}); start = self.live(0)
        self.assertEqual(self.clip(key)['comment_count'], 1)
        self.call(f"/v1/farts/{key}/comments/{comment['id']}", 1, 'DELETE')
        news = self.live(0, self.marks(start), more=f"&after={start['seq']}"); self.assertEqual(news['events'][0]['details']['clip']['comment_count'], 0)


class StorageTests(Base133):
    def picture(self, who=0, size=1000, text='', kind='image', mime='image/png', name='bild.png'):
        asset = self.upload(who, PNG[:16] + os.urandom(size), mime, name); return asset, self.say(who, text, attachments=[{'asset_id': asset, 'kind': kind, 'mime': mime, 'name': name}])
    def delete(self, who, *ids, **more): return self.call('/v1/storage/delete', who, 'POST', {'asset_ids': list(ids), 'confirmed': True, **more})

    def test_the_parts_add_up_to_the_limit(self):
        self.picture(0); self.picture(1, 500); self.fart(0); self.record(0, 'wish', title='Meer')
        answer = self.call('/v1/storage', 0); self.assertGreater(answer['free_bytes'], 0)
        for who in (0, 1):
            parts = answer['users'][self.uid(who)]; self.assertEqual(parts['total'], self.app.storage_usage(self.uid(who)))
            self.assertEqual(parts['total'], sum(v for k, v in parts.items() if k != 'total'))
        self.assertEqual(answer['users'][self.uid(0)]['photos'], 1016)

    def test_sorting_filter_and_pages(self):
        small, _ = self.picture(0, 100); big, _ = self.picture(1, 3000); video, _ = self.picture(0, 2000, kind='video', mime='video/mp4', name='v.mp4')
        ids = lambda query: [i['asset_id'] for i in self.call('/v1/storage/media?' + query, 0)['items']]
        self.assertEqual(ids(''), [big, video, small]); self.assertEqual(ids('sort=date'), [video, big, small]); self.assertEqual(ids('kind=video'), [video])
        self.assertEqual(ids('owner=' + self.uid(0)), [video, small]); self.assertEqual(ids('limit=1&offset=1'), [video])
        self.assertEqual(self.error('/v1/storage/media?kind=quatsch', 0), 400)

    def test_deleted_for_both_and_the_message_stays(self):
        asset, sent = self.picture(1, text='Schau mal'); other, alone = self.picture(1)
        self.assertEqual(self.error('/v1/storage/delete', 0, 'POST', {'asset_ids': [asset]}), 400)
        path = self.app.media_path(self.rows('SELECT path FROM assets WHERE id=?', asset)[0]['path'])
        answer = self.delete(0, asset, other); self.assertEqual((answer['removed'], answer['freed_bytes'], answer['kept']), (2, 2032, [])); self.assertFalse(path.exists())
        for who in (0, 1):
            found = {m['id']: m['payload'] for m in json.loads(self.raw('/v1/chat', who, version='13.2.1')[1])['messages']}
            self.assertEqual(found[sent['id']]['text'], 'Schau mal'); self.assertEqual(found[sent['id']]['removed'][0]['kind'], 'image'); self.assertNotIn('attachments', found[sent['id']])
            self.assertIn('nicht mehr auf dem Server', found[alone['id']]['text'])  # older apps get words instead of an empty bubble
        self.assertEqual(self.error(f'/v1/assets/{asset}', 0), 404); self.assertEqual(self.delete(0, asset)['removed'], 0)
        status, raw = self.raw('/v1/chat', 0, headers=NEW); self.assertFalse({m['id']: m['payload'] for m in json.loads(raw)['messages']}[alone['id']].get('text'))

    def test_one_of_several_goes_and_the_others_stay(self):
        ids = [self.upload(0, PNG + os.urandom(9), 'image/png', f'{i}.png') for i in range(3)]
        sent = self.say(0, '', attachments=[{'asset_id': i, 'kind': 'image', 'mime': 'image/png'} for i in ids]); self.delete(1, ids[1])
        payload = self.chat(0)[-1]['payload']; self.assertEqual([a['asset_id'] for a in payload['attachments']], [ids[0], ids[2]]); self.assertEqual(payload['asset_ids'], [ids[0], ids[2]])

    def test_a_moment_a_background_and_a_plan_keep_their_picture(self):
        moment, _ = self.picture(0); back, _ = self.picture(0); planned, _ = self.picture(0)
        self.record(0, 'moment', caption='Meer', asset_ids=[moment], media_kind='image', latitude=1.0, longitude=2.0)
        self.do('INSERT OR REPLACE INTO chat_theme(id,payload,user_id,updated_at) VALUES(1,?,?,?)', json.dumps({'asset_id': back}), self.uid(0), server.iso_now())
        self.call('/v1/chat/scheduled', 0, 'POST', {'id': new(), 'message': {'attachments': [{'asset_id': planned, 'kind': 'image', 'mime': 'image/png'}]}, 'start_local': '2030-01-01T10:00'})
        used = lambda who: {i['asset_id']: i['used_in'] for i in self.call('/v1/storage/media', who)['items']}
        self.assertEqual((used(0)[moment], used(0)[back], used(0)[planned]), (['moment'], ['background'], ['planned'])); self.assertEqual(used(1)[planned], [])
        answer = self.delete(0, moment, back, planned); self.assertEqual((sorted(answer['kept']), answer['freed_bytes']), (sorted([moment, back, planned]), 0))
        self.assertEqual(self.raw(f'/v1/assets/{moment}', 1)[0], 200)


def box(kind, *parts): body = b''.join(parts); return struct.pack('>I', len(body) + 8) + kind + body
def movie(front=False, wide=False, frames=400):
    """A file built like the ones an iPhone writes: pictures first, index last."""
    head = box(b'ftyp', b'qt  ' + bytes(4)); chunks = [os.urandom(700 + i) for i in range(frames)]; data = b''.join(chunks)
    def index(base):
        places, out = base + 8, []
        for c in chunks: out.append(places); places += len(c)
        table = box(b'co64', bytes(4), struct.pack('>I', frames), *(struct.pack('>Q', p) for p in out)) if wide else box(b'stco', bytes(4), struct.pack('>I', frames), *(struct.pack('>I', p) for p in out))
        return box(b'moov', box(b'mvhd', bytes(100)), box(b'trak', box(b'tkhd', bytes(84)), box(b'mdia', box(b'minf', box(b'stbl', box(b'stsd', bytes(8)), table)))))
    size = len(index(0)); mdat = box(b'mdat', data)
    return (head + index(len(head) + size) + mdat if front else head + mdat + index(len(head))), chunks


class VideoTests(Base133):
    def stream(self, who, asset, **headers):
        link = self.call(f'/v1/assets/{asset}/playback', who, 'POST', {})
        return self.raw(link['path'] + '?ticket=' + link['ticket'], who, headers=headers)
    def check(self, raw, chunks, wide):
        self.assertLess(raw.index(b'moov'), raw.index(b'mdat')); at = raw.index(b'co64' if wide else b'stco') + 12; step = 8 if wide else 4
        for i in (0, 1, len(chunks) // 2, len(chunks) - 1):
            place = int.from_bytes(raw[at + i * step:at + (i + 1) * step], 'big'); self.assertEqual(raw[place:place + len(chunks[i])], chunks[i])
    def test_the_index_comes_first_and_the_original_stays(self):
        for wide in (False, True):
            data, chunks = movie(wide=wide); asset = self.upload(0, data, 'video/quicktime', 'v.mov')
            raw = self.stream(0, asset)[1]; self.assertEqual(len(raw), len(data)); self.check(raw, chunks, wide)
            for start, end in ((0, 1), (100, 5000), (len(data) - 50, len(data) - 1), (len(data) // 2, len(data) // 2 + 90000)): self.assertEqual(self.stream(0, asset, Range=f'bytes={start}-{end}')[1], raw[start:end + 1])
            self.assertEqual(self.raw(f'/v1/assets/{asset}', 0)[1], data)
    def test_unusual_files_stay_as_they_are(self):
        good, _ = movie(front=True)
        for data in (good, movie()[0][:-9], b'\x00\x00\x00\x18ftypmp42' + b'kaputt' * 99, movie()[0].replace(b'stco', b'cmov')):
            asset = self.upload(0, data, 'video/mp4', 'v.mp4'); self.assertEqual(self.stream(0, asset)[1], data)


class LiveTests(Base133):
    def news(self, who, change):
        """What one change brings to somebody who is waiting, and after how long."""
        start = self.live(who); result = {}
        def wait(): result['answer'] = self.live(who, self.marks(start), 20, f"&after={start['seq']}&state={start['state']}"); result['at'] = time.monotonic()
        thread = threading.Thread(target=wait); thread.start(); time.sleep(0.25); began = time.monotonic(); change(); thread.join(25)
        self.assertLess(result['at'] - began, 1.0); return result['answer']
    def test_everything_arrives_within_a_second(self):
        clip = self.fart(0); self.cards(1); post = lambda path, body, who=1: (lambda: self.call(path, who, 'POST', body))
        for part, change in (('presence', post('/v1/presence', {'battery_level': 41, 'network_type': 'cellular', 'thermal': 'fair'})), ('presence', post('/v1/status', {'status_message': 'Kino'})),
                             ('people', post('/v1/nickname', {'name': 'Bär'}, 0)), ('presence', post('/v1/presence/location', {'latitude': 48.2, 'longitude': 16.3})), ('farts', post(f'/v1/farts/{clip}/heard', {})),
                             ('rest', lambda: self.record(1, 'wish', title='Meer')), ('storage', lambda: self.upload(1, PNG, 'image/png', 'b.png')),
                             ('plans', post('/v1/chat/scheduled', {'id': new(), 'message': {'text': 'x'}, 'start_local': '2030-01-01T10:00'}, 0)), ('surprises', post('/v1/chat/surprises', {'id': new(), 'effect': 'tide', 'text': 'x'}, 0))):
            self.assertIn(part, self.news(0, change)['live'], part)
        self.assertEqual(self.news(0, post(f'/v1/farts/{clip}/rating', {'overall': 5, 'power': 5, 'style': 5, 'comment': ''}))['events'][0]['details']['clip']['ratings'][0]['overall'], 5)
        self.assertEqual(self.news(0, post('/v1/quiet', {'until': server.iso(server.utc_now() + dt.timedelta(minutes=30))}))['live']['presence']['quiet']['until'] != '', True)
    def test_every_card_follows_its_original_at_once(self):
        clip = self.fart(0); self.cards(1); title = lambda answer: answer['events'][0]['details']['clip']
        self.assertEqual(title(self.news(1, lambda: self.call(f'/v1/farts/{clip}/edit', 0, 'POST', {'id': clip, 'title': 'Neuer Name', 'caption': '', 'category': 'Ninja', 'duration': 2.0, 'waveform': [0.2], 'base_revision': 1, 'edit_id': new(), 'audio_base64': base64.b64encode(base.SOUND).decode()})))['title'], 'Neuer Name')
        self.assertTrue(title(self.news(0, lambda: self.call(f'/v1/farts/{clip}/reaction', 1, 'POST', {'emoji': '😂'})))['reactions'])
        self.assertTrue(self.news(0, lambda: self.call(f'/v1/farts/{clip}/comments', 1, 'POST', {'id': new(), 'text': 'Stark'}))['events'])
        self.assertTrue(self.news(1, lambda: self.call(f'/v1/farts/{clip}', 0, 'DELETE'))['events'][0].get('deleted') is not False)
        asset = self.upload(0, PNG, 'image/png', 'Plan.png'); file = self.call('/v1/documents/files', 0, 'POST', {'folder_id': None, 'asset_id': asset})['files'][0]['id']
        self.assertIn('Urlaub', json.dumps(self.news(1, lambda: self.call('/v1/documents/rename', 0, 'POST', {'kind': 'files', 'id': file, 'name': 'Urlaub.png'}))['events']))
        self.assertTrue(self.news(1, lambda: self.call('/v1/avatar', 0, 'POST', {'image_base64': base64.b64encode(b'\xff\xd8\xff\xe0' + os.urandom(900)).decode()}))['live']['people']['partners'][0]['avatar'])
        self.assertIn('activity', self.news(1, lambda: self.call('/v1/activity', 0, 'POST', {'mode': 'foreground'}))['live'])
    def test_only_what_changed_and_nothing_private(self):
        start = self.live(0); same = self.live(0, self.marks(start)); self.assertEqual(same['live'], {})
        self.call('/v1/presence', 1, 'POST', {'battery_level': 30}); self.assertEqual(set(self.live(0, self.marks(start))['live']), {'presence'})
        partner = self.live(1)
        self.call('/v1/chat/scheduled', 0, 'POST', {'id': new(), 'message': {'text': 'Geheim'}, 'start_local': '2030-01-01T10:00'}); self.assertEqual(self.live(1, self.marks(partner))['live'], {})
    def test_several_changes_are_one_answer(self):
        def many():
            for i in range(4): self.call('/v1/presence', 1, 'POST', {'battery_level': 60 - i}); self.call('/v1/nickname', 0, 'POST', {'name': f'B{i}'})
        answer = self.news(0, many); self.assertEqual((answer['live']['people']['partners'][0]['display_name'], answer['live']['presence']['battery_level']), ('B3', 57))
    def test_older_apps_see_no_new_fields(self): self.assertFalse({'live', 'live_marks'} & set(self.call('/v1/chat?events=1', 0)))


class SpeechAndSettingsTests(Base133):
    def test_automatic_goes_off_once_and_then_belongs_to_you(self):
        self.do('INSERT OR REPLACE INTO speech_settings(id,automatic,user_id,updated_at) VALUES(1,1,?,?)', self.uid(0), server.iso_now())
        path = self.app.database.path; self.do("DELETE FROM milestones_1330 WHERE name='speech_automatic_off'")
        server.Database(path); self.assertFalse(self.call('/v1/speech', 0)['automatic'])
        self.call('/v1/speech', 0, 'POST', {'automatic': True}); server.Database(path); self.assertTrue(self.call('/v1/speech', 0)['automatic'])
    def test_the_app_only_saves_settings_this_server_knows(self):
        import re; from pathlib import Path
        source = (Path(__file__).resolve().parents[1] / 'App/SettingsBackup.swift').read_text()
        wanted = {k for line in source.splitlines() if re.search(r'static let (keys|\w+Keys)=', line) for k in re.findall(r'"(rjlove\.[\w.-]+)"', line)}
        self.assertGreater(len(wanted), 60); self.assertEqual(wanted - server.BACKUP_KEYS, set())
    def test_words_from_the_iphone(self):
        asset = self.upload(0, base.SOUND, 'audio/mp4', 'a.m4a'); sent = self.say(0, '', attachments=[{'asset_id': asset, 'kind': 'audio', 'mime': 'audio/mp4', 'duration': 2.0}]); path = f"/v1/chat/messages/{sent['id']}/transcript"
        answer = self.call(path, 1, 'POST', {'text': 'Ich hab dich lieb'})['message']['payload']; self.assertEqual((answer['transcript'], answer['transcript_source']), ('Ich hab dich lieb', 'device'))
        self.assertEqual(self.call(path, 0, 'POST', {'text': 'Anders'})['message']['payload']['transcript'], 'Ich hab dich lieb')
        self.assertEqual(self.error(f"/v1/chat/messages/{self.say(0, 'Hallo')['id']}/transcript", 1, 'POST', {'text': 'x'}), 400)


del Base133
if __name__ == '__main__': unittest.main()
