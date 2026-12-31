"""Release 13.7: one-time place alerts, rules, birthdays and the company on the way."""
import datetime as dt
import json
import unittest
import uuid
from unittest.mock import patch
from Tests import test_server110 as eleven
from Tests import test_server131 as base

server = base.server


class CareTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)
    for name in ('events', 'point'): locals()[name] = getattr(eleven.Server110Tests, name)

    def go(self, *points, who=0):
        """Like an iPhone in the background: one report for each position."""
        for point in points: self.call('/v1/presence/location', who, 'POST', point | {'app_state': 'background', 'app_version': '13.7.0'})
    def share(self, who=0, meters=0, minutes=1.0):
        self.call('/v1/presence', who, 'POST', {'location_sharing': True, 'battery_level': 80, 'app_version': '13.7.0'} | self.point(minutes, meters)); self.go(self.point(minutes - 0.01, meters), who=who)
    def care(self, what, who=1, **body): return self.call('/v1/care/' + what, who, 'POST', body)
    def told(self, kind='place_alert', who=1): return self.events([self.user, self.other][who], kind)
    def later(self, **delta): return patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(**delta))
    def spot(self, meters):
        point = self.point(0, meters); return {'latitude': point['latitude'], 'longitude': point['longitude']}

    # Places

    def test_leaving_is_told_once_and_then_gone(self):
        self.share(); found = self.care('alert', kind='leave', name='Netto')
        self.assertEqual([(a['name'], a['kind']) for a in found['alerts']], [('Netto', 'leave')])
        self.go(self.point(-0.1, 40)); self.assertEqual(self.told(), [])
        self.go(self.point(-0.3, 900)); self.assertEqual(len(self.told()), 1); self.assertIn('Netto', self.told()[0]['body'])
        self.go(self.point(-0.5, 0), self.point(-0.8, 900)); self.assertEqual(len(self.told()), 1)
        self.assertEqual(self.call('/v1/care', 1)['alerts'], [])

    def test_a_single_wrong_position_is_not_believed(self):
        self.share(); self.care('alert', kind='leave')
        self.go(self.point(-0.1, 240), self.point(-0.2, 10)); self.app.care.pulse(); self.assertEqual(self.told(), [])
        self.go(self.point(-0.3, 240)); self.app.care.pulse(); self.assertEqual(self.told(), [])
        with self.later(seconds=90): self.app.care.pulse()
        self.assertEqual(len(self.told()), 1)

    def test_arriving_but_not_driving_past(self):
        self.share(); self.care('alert', kind='arrive', name='Zuhause', radius=150, **self.spot(3000))
        self.go(self.point(-0.1, 2950, 'Auto', 15), self.point(-0.2, 3050, 'Auto', 15), self.point(-0.4, 3600, 'Auto', 15)); self.assertEqual(self.told(), [])
        self.go(self.point(-0.6, 3010), self.point(-0.8, 3005)); self.assertEqual(len(self.told()), 1); self.assertIn('angekommen', self.told()[0]['title'])

    def test_arriving_where_one_already_is_means_the_next_time(self):
        self.share(); self.care('alert', kind='arrive', name='Büro', **self.spot(0))
        self.go(self.point(-0.1, 5), self.point(-0.2, 5)); self.assertEqual(self.told(), [])
        self.go(self.point(-0.3, 2000), self.point(-0.4, 10), self.point(-0.5, 5)); self.assertEqual(len(self.told()), 1)

    def test_both_see_and_may_remove_and_one_can_let_the_other_know(self):
        self.share(); found = self.care('alert', who=0, kind='leave', **{'for': 'them'})['alerts'][0]
        self.assertEqual((found['owner_id'], found['person_id']), (self.other, self.user))
        self.assertEqual(self.error('/v1/care/alert', 0, 'POST', {'kind': 'leave', 'for': 'them'}), 409)
        self.assertEqual(self.care('remove', id=found['id'])['alerts'], [])
        self.go(self.point(-0.3, 900)); self.assertEqual(self.told(), [])

    def test_wrong_wishes_are_refused(self):
        self.assertEqual(self.error('/v1/care/alert', 1, 'POST', {'kind': 'leave'}), 409)
        self.share()
        for body in ({'kind': 'stay'}, {'kind': 'arrive'}, {'kind': 'arrive', 'latitude': 99, 'longitude': 0}, {'kind': 'leave', 'radius': 'x'}): self.assertEqual(self.error('/v1/care/alert', 1, 'POST', body), 400)
        self.assertEqual(self.error('/v1/care/alert', 1, 'POST', {'kind': 'leave', **self.spot(5000)}), 409)

    # Rules

    def test_rules_have_calm_defaults_and_both_may_change_them(self):
        rules = self.call('/v1/care', 1)['rules']; self.assertEqual(rules[self.other], {'battery': True, 'offline': False, 'drives': True})
        found = self.care('rules', who=0, person='them', battery=False, drives=False)['rules']
        self.assertEqual(found[self.other], {'battery': False, 'offline': False, 'drives': False}); self.assertTrue(found[self.user]['battery'])
        self.assertFalse(self.app.journeys.settings(self.other)['drive_alerts'])

    def test_low_battery_follows_the_rule(self):
        self.app.battery_changed(self.user, {}, {'battery_level': 14}); self.assertEqual(len(self.told('battery_low')), 1)
        self.care('rules', battery=False); self.app.battery_changed(self.user, {}, {'battery_level': 9}); self.assertEqual(len(self.told('battery_low')), 1)

    def test_longer_offline_only_when_wanted_and_not_with_a_watch(self):
        away = {'since': server.iso(server.utc_now() - dt.timedelta(minutes=20)), 'sure': True}
        with patch.object(self.app.life, 'offline', side_effect=lambda u: away if u == self.user else None):
            self.app.care.pulse(); self.assertEqual(self.told('offline_alert'), [])
            self.care('rules', offline=True)
            with patch.object(self.app.life, 'watch', return_value={'online': False, 'only': True}): self.app.care.pulse()
            self.assertEqual(self.told('offline_alert'), [])
            self.app.care.pulse(); self.app.care.pulse(); self.assertEqual(len(self.told('offline_alert')), 1)
        self.app.care.pulse(); self.app.care.pulse(); self.assertEqual(len(self.told('offline_alert')), 2)

    # The shared list

    def test_the_feed_never_gives_a_nickname_away(self):
        with self.app.database.connect() as db: db.execute('INSERT INTO nicknames VALUES(?,?,?,?)', (self.other, self.user, 'Geheimname', server.iso_now()))
        self.app.battery_changed(self.user, {}, {'battery_level': 14})
        mine, theirs = self.call('/v1/care', 1)['feed'], self.call('/v1/care', 0)['feed']
        self.assertTrue(mine[0]['mine']); self.assertFalse(theirs[0]['mine']); self.assertIn('Dein Akku', theirs[0]['title']); self.assertIn('Geheimname', mine[0]['title']); self.assertNotIn('Geheimname', json.dumps(theirs))

    def test_it_comes_with_the_waiting_request(self):
        self.share(); self.care('alert', kind='leave'); page = self.call('/v1/chat?live=1', 0)
        self.assertEqual(len(page['live']['care']['alerts']), 1)

    # Birthdays

    def test_birthdays(self):
        self.care('birthday', who=0, day='2000-02-29'); self.assertEqual(self.call('/v1/care', 1)['birthdays'], {self.user: '2000-02-29'})
        self.assertEqual(self.error('/v1/care/birthday', 1, 'POST', {'person': 'them', 'day': '2001-01-01'}), 403)
        for day in ('2000-13-01', 'morgen', '2990-01-01', 5): self.assertEqual(self.error('/v1/care/birthday', 0, 'POST', {'day': day}), 400)
        zone = self.app.timezone; self.app.care.greet(dt.datetime(2027, 3, 1, 7, tzinfo=zone)); self.assertEqual(self.told('birthday'), [])
        for _ in range(2): self.app.care.greet(dt.datetime(2027, 3, 1, 9, tzinfo=zone))
        self.assertEqual(len(self.told('birthday')), 1); self.assertEqual(self.told('birthday', 0), [])
        self.app.care.greet(dt.datetime(2028, 2, 28, 9, tzinfo=zone)); self.assertIn('morgen', self.told('birthday')[-1]['title'] + self.told('birthday')[0]['title'])

    # On the way

    def test_the_company_on_the_way_ends_with_a_message(self):
        self.share(); self.share(1, 5000)
        trip = self.care('companion', who=0, action='start', to_partner=True, minutes=12, transport='transit')['companions'][0]
        self.assertEqual((trip['state'], trip['to_partner']), ('running', True)); self.assertEqual(len(self.told('companion')), 1)
        for i, meters in enumerate((1000, 2000, 3000)): self.go(self.point(-0.1 * (i + 1), meters, 'Auto', 12))
        self.assertEqual(len(self.told('companion')), 1, 'kleine Schritte bleiben leise')
        self.go(self.point(-0.5, 4400, 'Auto', 12)); self.assertEqual(len(self.told('companion')), 2); self.assertIn('gleich', self.told('companion')[-1]['title'] + self.told('companion')[0]['title'])
        self.go(self.point(-0.7, 4990)); live = self.call('/v1/chat?live=1', 1)
        self.assertEqual(live['live']['care']['companions'][0]['state'], 'arrived')
        sent = [m for m in live['messages'] if m['payload'].get('companion')]; self.assertEqual([(m['owner_id'], m['payload']['text']) for m in sent], [(self.user, 'Ich bin da! 💗')])
        self.go(self.point(-0.8, 4995)); self.assertEqual(len([m for m in self.call('/v1/chat', 1)['messages'] if m['payload'].get('companion')]), 1)
        self.assertEqual(self.care('companion', action='seen', id=trip['id'])['companions'], [])

    def test_it_can_be_ended_and_ends_by_itself(self):
        self.share(); self.care('companion', who=0, action='start', name='Bahnhof', minutes=10, **self.spot(4000))
        self.assertEqual(self.care('companion', who=0, action='end')['companions'], []); self.assertEqual(len(self.told('companion')), 2)
        self.care('companion', who=0, action='start', name='Bahnhof', minutes=10, **self.spot(4000)); self.care('companion', who=0, action='estimate', minutes=25)
        with self.later(hours=3): self.app.care.tick()
        self.assertEqual(self.call('/v1/care', 0)['companions'], [])
        self.assertEqual(self.error('/v1/care/companion', 0, 'POST', {'action': 'start', 'minutes': 3, **self.spot(20)}), 409)

    # Siri

    def test_a_message_by_siri_says_so(self):
        def send(headers):
            body = {'id': str(uuid.uuid4()).upper(), 'text': 'Bin gleich da', 'sent_via': 'quatsch'}
            return json.loads(self.raw('/v1/chat/messages', 0, json.dumps(body).encode(), 'POST', headers={'Content-Type': 'application/json', **headers})[1])['message']['payload']
        self.assertEqual(send({'X-RJ-Reply': 'siri'}).get('sent_via'), 'siri'); self.assertNotIn('sent_from', send({'X-RJ-Reply': 'siri'}))
        both = send({'X-RJ-Reply': 'siri', 'X-RJ-Device': 'watch'}); self.assertEqual((both['sent_from'], both['sent_via']), ('watch', 'siri'))
        self.assertNotIn('sent_via', send({}))


if __name__ == '__main__': unittest.main()
