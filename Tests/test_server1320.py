"""Release 13.20.0: goodbye of the server, waking quiet iPhones, and everything that was gathered without a connection."""
import datetime as dt
import json
import random
import threading
import time
import unittest
from unittest.mock import patch
import Tests.test_server110 as eleven
server = eleven.server
HELPERS = ('setUp', 'tearDown', 'request', 'call', 'events', 'point', 'error', 'drive', 'enable_apns', 'register')


class LateWayTests(unittest.TestCase):
    for name in HELPERS: locals()[name] = getattr(eleven.Server110Tests, name)

    def look(self): value = self.call('/v1/journey', 0); return value['visits'], value['trips']
    def shape(self): visits, trips = self.look(); return len(visits), len(trips)
    def whole(self, trips): return sum(t['distance_m'] for t in trips)
    def orderly(self):
        visits, trips = self.look(); items = sorted([(v['arrived_at'], v['departed_at']) for v in visits] + [(t['started_at'], t['ended_at']) for t in trips])
        for one, two in zip(items, items[1:]): self.assertLessEqual(one[1], two[0])
        with self.app.database.connect() as db:
            for table in ('journey_points', 'trips', 'place_visits'): self.assertEqual(db.execute(f"SELECT count(*) FROM {table} WHERE user_id LIKE '~%'").fetchone()[0], 0)

    def test_in_order_or_late_is_the_same_day(self):
        points = self.drive(); self.app.journeys.add(self.user, points); straight = self.look(); self.app.journeys.delete(self.user)
        # Online again: the newest position overtook the hours before it.
        self.app.journeys.add(self.user, points[:7]); self.app.journeys.add(self.user, points[-2:]); self.app.journeys.add(self.user, points[7:-2])
        visits, trips = self.look(); self.orderly()
        self.assertEqual((len(visits), len(trips)), (2, 1)); self.assertAlmostEqual(self.whole(trips), self.whole(straight[1]), delta=400)
        self.assertEqual(trips[0]['mode'], 'car'); self.assertGreaterEqual(len(trips[0]['track']), 10); self.assertTrue(visits[-1]['open'])

    def test_twice_changes_nothing(self):
        points = self.drive(); self.app.journeys.add(self.user, points[:7]); self.app.journeys.add(self.user, points[-2:]); self.app.journeys.add(self.user, points[7:-2]); before = self.look()
        for _ in range(2): self.assertEqual(self.app.journeys.add(self.user, points[7:-2]), 0)
        self.assertEqual([t['id'] for t in before[1]], [t['id'] for t in self.look()[1]]); self.assertEqual(self.whole(before[1]), self.whole(self.look()[1]))

    def test_away_and_back_while_it_looked_like_one_stay(self):
        at_home = [self.point(200 - i * 5, 5 * (i % 2)) for i in range(6)]; later = [self.point(10 - i * 4, 4) for i in range(3)]
        out = [self.point(150 - i, i * 900, 'Auto', 15) for i in range(1, 9)]; there = [self.point(141 - i * 4, 7200) for i in range(12)]; back = [self.point(90 - i, 7200 - i * 900, 'Auto', 15) for i in range(1, 9)]; home = [self.point(80 - i * 5, 3) for i in range(4)]
        self.app.journeys.add(self.user, at_home + later); self.assertEqual(self.shape(), (1, 0))
        self.call('/v1/presence/history', 0, 'POST', {'points': out + there + back + home})
        visits, trips = self.look(); self.orderly(); self.assertEqual((len(visits), len(trips)), (3, 2)); self.assertEqual([v['open'] for v in visits], [False, False, True])
        self.assertAlmostEqual(self.whole(trips), 14400, delta=900)
        self.assertEqual(self.events(self.other, 'drive_started') + self.events(self.other, 'drive_ended'), [])

    def test_nobody_moved_and_nothing_is_made_up(self):
        self.app.journeys.add(self.user, [self.point(200, 0), self.point(195, 0), self.point(5, 3)]); self.app.journeys.add(self.user, [self.point(150 - i * 10, 6 * (i % 2)) for i in range(10)])
        self.assertEqual(self.shape(), (1, 0)); self.orderly()

    def test_a_way_gets_its_missing_bends(self):
        points = self.drive(); gap = points[10:15]; self.app.journeys.add(self.user, points[:10] + points[15:]); before = self.look()[1][0]
        self.assertEqual(self.app.journeys.add(self.user, gap), 5); after = self.look()[1][0]
        self.assertEqual(before['id'], after['id']); self.assertEqual(len(after['track']), len(before['track']) + 5); self.assertAlmostEqual(after['distance_m'], before['distance_m'], delta=30)

    def test_the_newest_position_waits_for_the_rest(self):
        points = self.drive(); now = points[-1]
        self.call('/v1/presence/location', 0, 'POST', now | {'points': points[:12], 'backlog': True}); self.assertEqual(self.call('/v1/bootstrap', 1)['partners'][0]['presence']['location_timestamp'], now['location_timestamp'])
        self.call('/v1/presence/location', 0, 'POST', now | {'points': points[12:]}); self.assertEqual(self.shape(), (2, 1)); self.orderly()

    def test_torn_days_tell_the_same_story(self):
        for seed in range(14):
            r, points, back, spot = random.Random(seed), [], 900, 0
            for _ in range(r.randint(1, 4)):
                for _ in range(r.randint(4, 8)): points.append(self.point(back, spot + r.randint(-6, 6))); back -= 5
                goal = r.choice([x for x in (0, 6000, 12000, 20000) if x != spot]); n = max(4, abs(goal - spot) // 900)
                for i in range(1, n + 1): back -= 1; points.append(self.point(back, spot + (goal - spot) * i / n, 'Auto', abs(goal - spot) / n / 60))
                spot = goal
            for _ in range(6): back -= 5; points.append(self.point(back, spot + r.randint(-6, 6)))
            def story(*order):
                self.app.journeys.delete(self.user)
                for piece in order: self.app.journeys.add(self.user, piece)
                visits, trips = self.look(); self.orderly(); return len(visits), len(trips), self.whole(trips)
            a = r.randint(2, len(points) // 2); c = r.randint(a + 4, len(points) - 2); b = (a + c) // 2
            one, two = story(points), story(points[:a], points[c:], points[b:c], points[a:b])
            self.assertEqual(one[:2], two[:2], seed); self.assertAlmostEqual(one[2], two[2], delta=max(500, one[2] * 0.06))

    def test_days_are_small_and_respect_the_switch(self):
        self.app.journeys.add(self.user, self.drive()); days = self.call(f'/v1/journey/days?user={self.user}', 1)['days']
        self.assertEqual(sum(d['trips'] for d in days.values()), 1); self.assertGreater(sum(d['meters'] for d in days.values()), 10000)
        self.assertEqual(self.error(f'/v1/journey/days?from=2025-01-01T00:00:00Z&to=2026-01-01T00:00:00Z', 0), 400)
        self.call('/v1/journey/settings', 0, 'POST', {'enabled': False}); self.assertEqual(self.call(f'/v1/journey/days?user={self.user}', 1)['days'], {})

    def test_hidden_place_keeps_late_ways_out(self):
        self.call('/v1/presence', 0, 'POST', {'location_sharing': False}); self.assertEqual(self.call('/v1/presence/history', 0, 'POST', {'points': self.drive()})['points'], 0); self.assertEqual(self.shape(), (0, 0))


class LateBatteryTests(unittest.TestCase):
    for name in HELPERS: locals()[name] = getattr(eleven.Server110Tests, name)

    def sums(self, who=None):
        total = {}
        with self.app.database.connect() as db:
            for row in db.execute('SELECT payload FROM battery_days WHERE user_id=?', (who or self.user,)):
                for k, v in json.loads(row[0]).items(): total[k] = min(total.get(k, 100), v) if k == 'low' else round(total.get(k, 0) + v, 1)
        return total
    def live(self, rows):
        for at, level, state in rows:
            with patch.object(server, 'utc_now', return_value=server.parse_iso(at)): self.app.power.note(self.other, {'battery_level': level, 'battery_state': ['unplugged', 'charging', 'full'][state]})

    def test_late_levels_add_up_like_live_ones(self):
        now = server.utc_now(); stamp = lambda back: server.iso(now - dt.timedelta(minutes=back))
        rows = [[stamp(600 - i * 20), 90 - i * 2, 0] for i in range(20)] + [[stamp(200 - i * 5), 52 + i * 4, 1] for i in range(10)] + [[stamp(140 - i * 20), 88 - i, 0] for i in range(6)]
        self.live(rows); self.live([])
        first, last = rows[:3], rows[-1:]
        self.app.power.fill(self.user, first); self.app.power.fill(self.user, last); self.assertEqual(self.app.power.fill(self.user, rows[3:-1]), len(rows) - 4)
        mine, theirs = self.sums(), self.sums(self.other)
        for key in ('low', 'used', 'used_s', 'got', 'fast', 'fast_s', 'charges'): self.assertAlmostEqual(mine.get(key, 0), theirs.get(key, 0), delta=1.5, msg=key)
        before = self.sums(); self.assertEqual(self.app.power.fill(self.user, rows), 0); self.assertEqual(self.sums(), before)
        lines = self.call('/v1/battery/log', 1)['lines']; self.assertEqual([r[1] for r in lines[self.user]], [r[1] for r in lines[self.other]])

    def test_nonsense_is_left_out(self):
        now = server.utc_now(); bad = [['x', 5, 0], [server.iso(now + dt.timedelta(hours=1)), 5, 0], [server.iso(now), 101, 0], [server.iso(now), True, 0], [server.iso(now), 5, 3], [server.iso(now - dt.timedelta(days=40)), 5, 0], 'nein', [1, 2]]
        self.assertEqual(self.call('/v1/presence/history', 0, 'POST', {'battery': bad}), {'points': 0, 'battery': 0}); self.assertEqual(self.call('/v1/presence/history', 0, 'POST', {'battery': 7, 'points': None}), {'points': 0, 'battery': 0})


class PulseTests(unittest.TestCase):
    for name in HELPERS: locals()[name] = getattr(eleven.Server110Tests, name)

    def later(self, minutes): return patch.object(server, 'utc_now', return_value=self.now + dt.timedelta(minutes=minutes))
    def asks(self):
        asked = []; self.app.apns.config_enabled = True
        self.app.pulse.ask = lambda who, parts=('all',), keep=120: asked.append((who, tuple(parts), keep)) or True
        return asked
    def report(self, who=0, **more): self.call('/v1/presence', who, 'POST', {'battery_level': 60, 'battery_state': 'unplugged', 'location_sharing': False} | more)

    def test_quiet_iphones_are_asked_with_growing_pauses(self):
        self.now = server.utc_now(); self.report(); self.app.life.started = self.now - dt.timedelta(hours=2); asked = self.asks()
        with patch.object(type(self.app.apns), 'enabled', True):
            at = []
            for minute in range(0, 600, 5):
                with self.later(minute): count = len(asked); self.app.pulse.tick(); at += [minute] * (len(asked) - count)
        self.assertEqual(at[:5], [45, 85, 125, 185, 275]); self.assertTrue(all(b - a >= 120 for a, b in zip(at[4:], at[5:])))
        self.assertEqual({a[0] for a in asked}, {self.user}); self.assertEqual(asked[0][2], self.app.pulse.KEEP)

    def test_only_the_place_stands_still(self):
        self.now = server.utc_now(); self.app.life.started = self.now - dt.timedelta(hours=2); asked = self.asks()
        self.report(location_sharing=True, latitude=50, longitude=10, location_timestamp=server.iso(self.now - dt.timedelta(hours=3)))
        with patch.object(type(self.app.apns), 'enabled', True): self.app.pulse.tick()
        self.assertEqual(len(asked), 1)

    def test_one_part_or_everything(self):
        asked = self.asks()
        self.assertTrue(self.call('/v1/presence/refresh', 0, 'POST', {'parts': ['battery', 'nonsense']})['asked']); self.assertFalse(self.call('/v1/presence/refresh', 0, 'POST', {'parts': ['battery']})['asked'])
        self.assertTrue(self.call('/v1/presence/refresh', 0, 'POST', {})['asked']); self.assertEqual([a[1] for a in asked], [('battery',), ('all',)]); self.assertEqual({a[0] for a in asked}, {self.other})

    def test_widget_asks_reports_and_waits(self):
        asked = self.asks(); self.report(1); self.report(0); mine, theirs = ('/widget/' + self.app.widget_path(u).split('/widget/')[1] for u in (self.user, self.other))
        self.call(mine + '/refresh', 0, 'POST', {}); self.assertEqual(asked[0][0], self.other)
        known = self.call(mine + '/feed', 0)['updated_at']
        threading.Timer(0.6, lambda: self.app.pulse.small_report(self.other, {'battery_level': 41, 'battery_state': 'charging'})).start()
        began = time.monotonic(); value = self.call(mine + '/feed?after=' + known.replace('+', '%2B'), 0); self.assertEqual((value['battery_level'], value['battery_state']), (41, 'charging')); self.assertLess(time.monotonic() - began, 6)
        self.call(theirs + '/alive', 0, 'POST', {'battery_level': 40, 'battery_state': 'unplugged'}); self.assertEqual(self.call(mine + '/feed', 0)['battery_level'], 40)
        for bad in ({}, {'battery_level': 200, 'battery_state': 'full'}, {'battery_level': '9', 'battery_state': 'full'}): self.call(theirs + '/alive', 0, 'POST', bad)
        self.assertEqual(self.call(mine + '/feed', 0)['battery_level'], 40)

    def test_widget_gets_a_distance_but_no_position(self):
        now = server.iso_now(); link = '/widget/' + self.app.widget_path(self.user).split('/widget/')[1]
        self.report(0, location_sharing=True, latitude=50.0, longitude=10.0, location_timestamp=now); self.report(1, location_sharing=True, latitude=50.01, longitude=10.0, location_timestamp=now)
        value = self.call(link + '/feed', 0); self.assertAlmostEqual(value['distance_m'], 1112, delta=5); self.assertNotIn('latitude', value)
        self.report(1, location_sharing=False); self.assertNotIn('distance_m', self.call(link + '/feed', 0))

    def test_goodbye_reaches_the_waiting_line_and_the_next_start(self):
        self.app.pulse.begin(); seq = self.call('/v1/chat', 0)['seq']; answer = {}
        line = threading.Thread(target=lambda: answer.update(self.call(f'/v1/chat?after={seq}&wait=20', 0))); line.start(); time.sleep(0.5)
        began = time.monotonic(); self.app.pulse.stop(); line.join(3); self.assertLess(time.monotonic() - began, 3); self.assertIn('stopping_at', answer)
        fresh = server.PulseService(self.app); fresh.begin(); self.assertTrue(fresh.overview()['clean']); self.assertEqual(fresh.overview()['stopped_at'], answer['stopping_at'])
        after = server.PulseService(self.app); after.begin(); self.assertFalse(after.overview()['clean']); self.assertTrue(after.overview()['stopped_at'])

    def test_features_and_live_part(self):
        self.assertTrue(self.call('/v1/bootstrap', 0)['features']['pulse_enabled'])
        with self.app.database.connect() as db: self.assertIn('server', self.app.chat.live(db, self.user))


if __name__ == '__main__': unittest.main()
