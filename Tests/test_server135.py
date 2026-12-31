"""Release 13.5: a silent iPhone is noticed sooner, the watch speaks for itself, and drives are told better."""
import datetime as dt
import json
import unittest
import urllib.request
from unittest.mock import patch
from Tests import test_server110 as eleven
from Tests import test_server131 as base

server = base.server


class SignsTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say', 'later', 'begin', 'away', 'look', 'probes'): locals()[name] = getattr(base.Server131Tests, name)

    def wrist(self, path='/v1/chat', network=None, **more):
        """A request of the watch: the token of the iPhone, but its own name."""
        head = {'Authorization': 'Bearer ' + self.tokens[1], 'X-RJ-App-Version': '13.5.0', 'X-RJ-Protocol': '5', 'X-RJ-Device': 'watch'} | ({'X-RJ-Network': network} if network else {})
        with urllib.request.urlopen(urllib.request.Request(self.base + path, headers=head), timeout=10) as answer: return json.loads(answer.read() or b'{}')
    def partner(self): return self.call('/v1/bootstrap', 0)['partners'][0]['presence'] or {}
    def last(self): return self.call('/v1/chat', 0)['messages'][-1]
    def paired(self): self.call('/v1/presence/watch', 1, 'POST', {'apart': False})

    def test_an_open_app_that_falls_silent_is_asked_but_may_just_have_been_closed(self):
        self.begin(); self.call('/v1/activity', 1, 'POST', {'mode': 'foreground'})
        self.later(30); self.look(); self.assertEqual(self.probes(), [])
        self.later(25); self.look(); self.assertEqual(len(self.probes()), 1); self.assertIsNone(self.away())
        for _ in range(5): self.later(300); self.look(); self.assertIsNone(self.away())

    def test_a_closed_app_may_be_silent(self):
        self.begin(); self.call('/v1/activity', 1, 'POST', {'mode': 'foreground'}); self.call('/v1/activity', 1, 'POST', {'mode': 'background'})
        self.later(300); self.look(); self.assertEqual(self.probes(), []); self.assertIsNone(self.away())

    def test_the_watch_never_speaks_for_the_iphone(self):
        self.begin(); self.paired(); self.later(10); self.app.life.pushed(self.b); self.later(70); self.app.life.pushed(self.b); self.later(300)
        self.assertTrue(self.away()); self.wrist('/v1/chat?after=1', 'cellular')
        self.assertTrue(self.away())
        watch = self.partner()['watch']; self.assertEqual((watch['online'], watch['network'], watch['only']), (True, 'cellular', True))
        self.later(60); watch = self.partner()['watch']; self.assertFalse(watch['online']); self.assertTrue(watch['only'])
        self.app.life.seen(self.b); self.assertNotIn('only', self.partner()['watch']); self.assertNotIn('offline', self.partner())

    def test_a_look_for_the_watch_face_is_not_online(self):
        self.begin(); self.paired(); self.wrist('/v1/chat?limit=1', 'nonsense'); watch = self.partner()['watch']
        self.assertFalse(watch['online']); self.assertNotIn('network', watch)

    def test_a_watch_that_misses_its_iphone_makes_the_server_ask(self):
        self.begin(); self.later(1300); self.app.life.seen(self.b); self.call('/v1/presence/watch', 1, 'POST', {'apart': True})
        for _ in range(4): self.later(65); self.look()
        self.assertGreaterEqual(len(self.probes()), 2); self.assertIsNone(self.away())

    def test_where_a_message_arrived(self):
        self.begin(); self.say(0, 'Hallo'); self.assertNotIn('delivered_on', self.last())
        self.wrist(); self.assertEqual(list(self.last()['delivered_on']), ['watch']); self.assertIn('delivered_at', self.last())
        self.call('/v1/chat', 1); self.assertEqual(sorted(self.last()['delivered_on']), ['phone', 'watch'])
        seq = self.last()['seq']; self.wrist(); self.call('/v1/chat', 1); self.assertEqual(self.last()['seq'], seq)

    def test_the_wrist_confirms_for_itself_and_a_live_activity_for_nobody(self):
        self.begin(); self.app.life.pushed(self.b); self.say(0, 'Hallo'); key = self.last()['id']
        self.app.bootstrap(self.b, watch=None); self.assertNotIn('delivered_at', self.last())
        self.later(70); self.app.life.pushed(self.b); self.later(300)
        urllib.request.urlopen(urllib.request.Request(self.base + self.app.widget_path(self.b)[self.app.widget_path(self.b).index('/widget/'):] + '/delivered/' + key + '?device=watch', b'{}', {'Content-Type': 'application/json'}), timeout=10).close()
        self.assertEqual(list(self.last()['delivered_on']), ['watch']); self.assertTrue(self.away())


class DriveTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'events', 'point'): locals()[name] = getattr(eleven.Server110Tests, name)

    def go(self, *points): self.app.journeys.add(self.user, list(points))
    def started(self): return self.events(self.other, 'drive_started')

    def test_a_certain_drive_is_told_early_and_shown_while_it_lasts(self):
        self.go(self.point(30, 0), self.point(10, 5)); self.go(self.point(4, 200, 'Auto', 12)); self.assertEqual(self.started(), [])
        self.go(self.point(3.6, 440, 'Auto', 13)); self.assertEqual(len(self.started()), 1); self.assertIn('fährt gerade Auto', self.started()[0]['title'])
        self.assertTrue(self.app.journeys.driving(self.user)['trip_id'])
        with patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=9)): self.assertIsNone(self.app.journeys.driving(self.user))

    def test_late_positions_still_show_a_running_drive(self):
        self.go(self.point(60, 0), self.point(40, 5)); self.go(*[self.point(20 - i, i * 800, 'Auto', 14) for i in range(1, 20)])
        self.assertEqual(self.started(), []); self.assertTrue(self.app.journeys.driving(self.user))

    def test_one_fast_measurement_is_not_a_drive(self):
        self.go(self.point(30, 0), self.point(10, 5)); self.go(self.point(5, 300, 'Zu Fuß', 12), self.point(1, 620, 'Zu Fuß', 1.3)); self.assertEqual(self.started(), [])

    def test_parked_and_walking_ends_it_once_and_tells_how_it_went(self):
        self.go(self.point(40, 0), self.point(20, 5))
        for i in range(1, 9): self.go(self.point(14 - i, i * 900, 'Auto', 15))
        self.go(self.point(5, 7230, 'Zu Fuß', 1)); self.go(self.point(4, 7250, 'Zu Fuß', 1)); self.go(self.point(2.5, 7240, 'Zu Fuß', 1))
        ended = self.events(self.other, 'drive_ended'); self.assertEqual(len(ended), 1)
        self.assertIn('ist gut angekommen', ended[0]['title']); self.assertIn('km/h', ended[0]['body']); self.assertIn('gut durchgekommen', ended[0]['body'])
        # On foot to the door: a walk, and no second message about the drive.
        self.go(self.point(1.5, 7500, 'Zu Fuß', 1)); self.go(self.point(0.5, 7600, 'Zu Fuß', 1))
        with patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=9)): self.app.journeys.tick()
        self.assertEqual(len(self.events(self.other, 'drive_ended')), 1)

    def test_standing_is_told_apart_from_driving(self):
        rows = []; at = server.utc_now(); north = 0
        for minute in range(12):
            north += 700 if minute % 3 else 20
            rows.append((50 + north / 111195, 10, 10, 9, (at + dt.timedelta(minutes=minute)).isoformat()))
        self.assertEqual(self.app.journeys.flow({'mode': 'car'}, rows), {'stood': 180, 'flow': 'some'})
        self.assertEqual(self.app.journeys.flow({'mode': 'walk'}, rows), {})


if __name__ == '__main__': unittest.main()
