"""Release 13.4: the Apple Watch gets its own notifications and works without the iPhone."""
import json
import unittest
import uuid
from unittest.mock import patch
from Tests import test_server133 as base

server = base.server
new = base.new
WATCH = 'de.rj.love.watchkitapp'
PHONE_TOKEN, WATCH_TOKEN = 'a' * 64, 'b' * 64


class WatchTests(base.PlanTests.__mro__[1]):
    def setUp(self):
        super().setUp(); self.enable_apns()
        self.sent = []; self.answers = {}
        def deliver(user_id, token, environment, payload, *, topic, push_type, expiration=0):
            if push_type == 'alert': self.sent.append((token, topic, payload))
            return self.answers.get(token, ('200', ''))
        for patcher in (patch.object(self.app.apns, 'deliver', side_effect=deliver), patch.object(self.app.apns, 'issues', return_value=[])):
            patcher.start(); self.addCleanup(patcher.stop)
        self.hub = self.app.notification_hub
    def phone(self): self.register(1, token=PHONE_TOKEN)
    def watch(self, who=1, token=WATCH_TOKEN): self.register(who, WATCH, token)
    def push(self, kind='record_chat', **payload):
        self.sent.clear()
        return self.hub.send(self.uid(1), {'id': str(uuid.uuid4()), 'kind': kind, 'title': 'Hallo', 'body': 'Du', 'payload': payload})
    def known(self): return [r['device_token'] for r in self.rows('SELECT device_token FROM watch_devices')]

    def test_the_watch_stands_beside_the_iphone(self):
        self.phone(); self.watch()
        self.assertEqual([r['device_token'] for r in self.rows('SELECT device_token FROM devices WHERE user_id=?', self.uid(1))], [PHONE_TOKEN])
        self.assertEqual(self.push(record_id=new()), 'sent')
        (phone, phone_topic, first), (watch, watch_topic, second) = self.sent
        self.assertEqual((phone, phone_topic, watch, watch_topic), (PHONE_TOKEN, 'de.rj.love', WATCH_TOKEN, WATCH))
        self.assertEqual((first['aps']['mutable-content'], 'category' in first['aps']), (1, False))
        self.assertEqual((second['aps']['category'], second['aps']['content-available'], 'mutable-content' in second['aps']), ('RJ_CHAT', 1, False))
        self.assertEqual((first['aps']['alert'], first['rj_url'], first['rj_delivered']), (second['aps']['alert'], second['rj_url'], second['rj_delivered']))
        self.phone()  # the iPhone registers at every start
        self.assertEqual(self.known(), [WATCH_TOKEN])

    def test_without_a_watch_nothing_changes(self):
        self.phone(); self.assertEqual((self.push(record_id=new()), len(self.sent)), ('sent', 1))

    def test_it_arrives_while_the_iphone_is_gone(self):
        self.phone(); self.watch(); self.answers[PHONE_TOKEN] = ('410', 'Unregistered')
        self.assertEqual(self.push(record_id=new()), 'sent')
        self.assertEqual(self.push(record_id=new()), 'sent')
        self.assertEqual([t for t, *_ in self.sent], [WATCH_TOKEN])

    def test_a_removed_watch_app_is_forgotten_and_the_iphone_stays(self):
        self.phone(); self.watch(); self.answers[WATCH_TOKEN] = ('410', 'Unregistered')
        self.assertEqual((self.push(record_id=new()), self.known()), ('sent', []))
        self.assertEqual((self.push(record_id=new()), len(self.sent)), ('sent', 1))

    def test_silent_and_quiet_stay_silent_on_the_wrist(self):
        self.phone(); self.watch(); self.push(record_id=new(), silent=True)
        for _, _, payload in self.sent: self.assertEqual((payload['aps']['interruption-level'], 'sound' in payload['aps']), ('passive', False))

    def test_signing_out_ends_it_and_a_watch_belongs_to_one_person(self):
        self.watch(0); self.watch(1)
        self.assertEqual([r['user_id'] for r in self.rows('SELECT user_id FROM watch_devices')], [self.uid(1)])
        self.call('/v1/auth/logout', 1, 'POST', {})
        self.assertEqual(self.known(), [])

    def test_a_new_sign_in_ends_the_old_watch(self):
        self.watch(); self.app.issue_session(self.uid(1), 'neues-iphone'); self.assertEqual(self.known(), [])

    def test_unknown_apps_and_wrong_tokens_are_refused(self):
        self.assertEqual(self.error('/v1/devices', 1, 'POST', {'device_token': WATCH_TOKEN, 'environment': 'production', 'bundle_id': 'de.fremd.watchkitapp', 'device_id': 'device-1'}), 422)
        self.assertEqual(self.error('/v1/devices', 1, 'POST', {'device_token': 'xyz', 'environment': 'production', 'bundle_id': WATCH, 'device_id': 'device-1'}), 400)


class ApartTests(base.PlanTests.__mro__[1]):
    HOME, CITY = {'latitude': 51.2, 'longitude': 6.7}, {'latitude': 51.3, 'longitude': 6.9}
    def ago(self, **more): return server.iso(server.utc_now() - base.dt.timedelta(**more))
    def phone(self, who=1, share=True, path='/v1/presence', at=None, **more): self.call(path, who, 'POST', {'location_sharing': share, 'battery_level': 40, 'location_timestamp': at or self.ago(minutes=30), **self.HOME, **more})
    def watch(self, apart=True, who=1, worn=True, **more): return self.call('/v1/presence/watch', who, 'POST', {'apart': apart, 'worn': worn, **more})
    def seen(self, who=0): return self.live(who)['live']['presence']
    def spot(self): return {k: self.seen()[k] for k in ('latitude', 'longitude')}

    def test_both_see_it_and_the_watch_says_where_somebody_is(self):
        self.phone(altitude=80); self.assertNotIn('watch', self.seen())
        self.assertEqual(self.watch(battery_level=77, horizontal_accuracy=30, location_timestamp=self.ago(minutes=1), **self.CITY)['sharing'], True)
        seen = self.seen()
        self.assertEqual((self.spot(), seen['watch']['battery'], seen['watch']['source'], seen['battery_level'], 'altitude' in seen), (self.CITY, 77, 'watch', 40, False))
        self.assertTrue(self.live(1)['live']['mine']['watch']['apart'])
        self.assertEqual(self.call('/v1/presence/partner', 0)['presence']['latitude'], self.CITY['latitude'])
        since = seen['watch']['since']; self.watch(); self.assertEqual((self.seen()['watch']['since'], self.spot()), (since, self.CITY))
        self.watch(False); self.assertEqual((self.seen()['watch']['apart'], self.spot()), (False, self.HOME))

    def test_the_report_of_the_iphone_at_home_does_not_pull_the_person_back(self):
        self.phone(); self.watch(location_timestamp=self.ago(minutes=5), **self.CITY)
        self.phone(at=self.ago(seconds=5)); self.assertEqual(self.spot(), self.CITY)
        # Somebody carries the iPhone again, although the watch has not noticed yet.
        moved = {'latitude': 51.25, 'longitude': 6.75}; self.phone(at=self.ago(seconds=2), **moved); self.assertEqual(self.spot(), moved)

    def test_without_sharing_the_place_is_neither_kept_nor_shown(self):
        self.phone(share=False)
        self.assertEqual(self.watch(location_timestamp=self.ago(minutes=1), **self.CITY)['sharing'], False)
        self.assertNotIn('latitude', self.seen()); self.assertTrue(self.seen()['watch']['apart'])
        self.assertNotIn('51.3', self.rows('SELECT payload FROM watch_state')[0]['payload'])
        self.phone(); self.watch(location_timestamp=self.ago(minutes=1), **self.CITY); self.phone(share=False)
        self.assertNotIn('latitude', self.seen()); self.assertEqual(self.rows('SELECT * FROM watch_state'), [])

    def test_a_watch_left_at_home_never_moves_its_owner(self):
        self.phone(at=self.ago(minutes=2), **self.CITY)  # the iPhone went along
        self.watch(worn=False, location_timestamp=self.ago(minutes=1), **self.HOME)
        seen = self.seen(); self.assertEqual((self.spot(), seen['watch']['worn'], seen['watch']['source']), (self.CITY, False, 'phone'))
        # On the charger it is not on a wrist, whatever it counted before.
        self.watch(charging=True, location_timestamp=self.ago(seconds=30), **self.HOME); self.assertEqual((self.spot(), self.seen()['watch']['worn']), (self.CITY, False))

    def test_a_watch_that_travels_is_worn_also_while_sitting_still(self):
        self.phone(); self.watch(location_timestamp=self.ago(minutes=9), **self.HOME); self.watch(worn=False, location_timestamp=self.ago(minutes=1), **self.CITY)
        self.do("UPDATE watch_state SET payload=json_remove(payload,'$.worn_at')"); self.assertEqual((self.spot(), self.seen()['watch']['worn']), (self.CITY, True))

    def test_whoever_looks_can_choose(self):
        choose = lambda source, who=0: self.call('/v1/presence/source', who, 'POST', {'source': source})
        self.phone(); self.watch(location_timestamp=self.ago(minutes=1), **self.CITY)
        choose('phone'); seen = self.seen(); self.assertEqual((self.spot(), seen['watch']['choice'], seen['watch']['source'], seen['watch']['apart']), (self.HOME, 'phone', 'phone', True))
        self.assertEqual(self.live(1)['live']['mine']['latitude'], self.CITY['latitude'])  # only for the one who chose
        self.watch(worn=False, charging=True); choose('watch'); self.assertEqual(self.spot(), self.CITY)
        self.watch(False); self.assertEqual(self.spot(), self.HOME)  # together again: one place
        choose('auto'); self.assertEqual(self.error('/v1/presence/source', 0, 'POST', {'source': 'x'}), 400)
        self.phone(share=False); choose('watch'); self.assertNotIn('latitude', self.seen())

    def test_old_news_end_by_themselves(self):
        self.phone(); self.watch(**self.CITY); self.do('UPDATE watch_state SET updated_at=?', self.ago(hours=3))
        self.assertEqual((self.seen()['watch']['apart'], self.spot()), (False, self.HOME))

    def test_a_waiting_chat_hears_it_at_once(self):
        self.phone(); news = lambda change: base.LiveTests.news(self, 0, change)['live']['presence']
        self.assertTrue(news(self.watch)['watch']['apart']); self.watch(**self.CITY)
        self.assertEqual(news(lambda: self.call('/v1/presence/source', 0, 'POST', {'source': 'phone'}))['latitude'], self.HOME['latitude'])

    CHECK = {'notifications': 'yes', 'location': 'inUse', 'motion': 'no', 'microphone': 'open', 'version': '13.4.1', 'system': '26.2', 'battery': 81, 'charging': False}

    def test_both_see_that_a_watch_is_there_and_what_it_may_do(self):
        self.phone(); self.assertNotIn('watch', self.seen())
        self.assertEqual(self.watch(False, check=self.CHECK), {'sharing': True, 'check': True})
        for watch in (self.seen()['watch'], self.live(1)['live']['mine']['watch']): self.assertEqual((watch['apart'], watch['check'], bool(watch['seen'])), (False, self.CHECK, True))
        self.watch(); self.assertEqual(self.seen()['watch']['check'], self.CHECK)  # a report without it keeps what is known
        self.do('UPDATE watch_state SET updated_at=?', self.ago(days=9)); self.do('UPDATE watch_check SET updated_at=?', self.ago(days=9)); self.assertNotIn('watch', self.seen())
        self.call('/v1/auth/logout', 1, 'POST', {}); self.assertEqual(self.rows('SELECT * FROM watch_check'), [])

    def test_only_known_answers_are_kept(self):
        self.watch(False, check={'notifications': 'x', 'location': ['yes'], 'motion': 'none', 'version': '<b>', 'battery': 400, 'charging': 1, 'more': 'y'}); self.assertEqual(self.seen()['watch']['check'], {'motion': 'none'})
        self.assertFalse(self.watch(False, check='x')['check'])

    def test_a_watch_registered_for_notifications_counts_before_it_ever_reported(self):
        self.register(1, 'de.rj.love.watchkitapp', 'c' * 64); watch = self.seen()['watch']
        self.assertEqual((watch['apart'], watch['source'], 'check' in watch), (False, 'phone', False))

    def test_a_message_says_when_it_came_from_the_wrist(self):
        for device, expected in (('watch', 'watch'), (None, None), ('x', None)):
            body = {'id': new(), 'text': 'Hallo', 'sent_from': 'watch'}
            request = server.urllib.request.Request(self.base + '/v1/chat/messages', json.dumps(body).encode(), {'Authorization': 'Bearer ' + self.tokens[1], 'Content-Type': 'application/json', 'X-RJ-App-Version': '13.4.1', 'X-RJ-Protocol': '5'} | ({'X-RJ-Device': device} if device else {}))
            server.urllib.request.urlopen(request).read()
            self.assertEqual(self.call('/v1/chat', 0)['messages'][-1]['payload'].get('sent_from'), expected)

    def test_nonsense_is_refused_and_signing_out_clears_it(self):
        for body in ({}, {'apart': 1}, {'apart': True, 'latitude': 99, 'longitude': 1}, {'apart': True, 'latitude': 5}): self.assertEqual(self.error('/v1/presence/watch', 1, 'POST', body), 400)
        self.watch(); self.call('/v1/auth/logout', 1, 'POST', {}); self.assertEqual(self.rows('SELECT * FROM watch_state'), [])


if __name__ == '__main__': unittest.main()
