import datetime as dt
import unittest
import urllib.error
from unittest.mock import patch
import Tests.test_server110 as eleven
server = eleven.server


class ProofTests(unittest.TestCase):
    """A jumping position is no drive, and whoever sits at home can say so."""
    for name in ('setUp', 'tearDown', 'request', 'call', 'events', 'point'): locals()[name] = getattr(eleven.Server110Tests, name)

    def go(self, *points, **more): self.app.journeys.add(self.user, list(points), **more)
    def trips(self): return self.call('/v1/journey', 0)['trips']
    def started(self): return self.events(self.other, 'drive_started')
    def home(self): self.go(*[self.point(60 - i * 5, 0) for i in range(8)])
    def finish(self, keep, who=0, key=None): return self.call('/v1/journey/finish', who, 'POST', {'trip_id': key or self.trips()[-1]['id'], 'keep': keep})
    def drive(self, count=8): self.home(); self.go(*[self.point(10 - i / 2, 400 * (i + 1), 'Auto', 13.3) for i in range(count)])

    def bounce(self, motion, speed, seconds=1, far=300):
        for i in range(50):
            base = 20 - i * 0.35; self.go(self.point(base, 0, motion, speed, 30)); self.go(self.point(base - seconds / 60, far, motion, speed, 30))

    def test_jumps_never_become_a_drive(self):
        for motion in ('Auto', 'Stationär', None):
            for speed in (None, 0, 12.0, 37.0):
                for seconds in (1, 6, 10):
                    with self.subTest(motion=motion, speed=speed, seconds=seconds):
                        self.app.journeys.delete(self.user); self.home(); self.bounce(motion, speed, seconds); self.go(self.point(1.5, 0), self.point(0.5, 5))
                        self.assertEqual(self.started(), []); self.assertIsNone(self.app.journeys.ride(self.user))
                        self.assertEqual([t for t in self.trips() if t['mode'] == 'car' or t['max_speed'] > 60], [])
                        with patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=15)): self.app.journeys.tick()
                        self.assertEqual(self.trips(), [])

    def test_a_real_drive_is_still_found(self):
        self.drive(); self.assertEqual(len(self.started()), 1); self.assertEqual(self.trips()[-1]['mode'], 'car'); self.assertAlmostEqual(self.trips()[-1]['max_speed'], 13.3)

    def test_a_drive_without_measured_speed_is_still_found(self):
        self.home(); self.go(*[self.point(10 - i / 2, 400 * (i + 1), 'Auto', None) for i in range(10)])
        self.assertEqual(len(self.started()), 1); self.assertEqual(self.trips()[-1]['max_speed'], 0)

    def test_end_and_keep(self):
        self.drive(); key = self.trips()[-1]['id']; self.finish(True)
        trip = self.trips()[-1]; self.assertEqual((trip['id'], trip['open'], trip['mode']), (key, False, 'car')); self.assertGreater(trip['distance_m'], 2000)
        self.assertIsNone(self.app.journeys.ride(self.user)); self.assertEqual(len(self.events(self.other, 'drive_ended')), 1)
        self.assertEqual(self.finish(True, key=key)['kept'], True); self.assertEqual(len(self.events(self.other, 'drive_ended')), 1)
        self.go(self.point(5, 3250)); self.assertEqual(len(self.trips()), 1)

    def test_discard_a_running_one(self):
        self.drive(); self.finish(False)
        value = self.call('/v1/journey', 0); self.assertEqual(value['trips'], []); self.assertEqual([v['open'] for v in value['visits']], [True])
        self.assertEqual(self.events(self.other, 'drive_ended'), [])
        # A little later only a clear drive counts again.
        self.go(self.point(5, 3300, 'Auto', 13)); self.go(self.point(4.5, 3600, 'Auto', 13)); self.assertEqual(len(self.started()), 1)
        self.go(*[self.point(4.3 - i * 0.4, 3900 + 310 * i, 'Auto', 13) for i in range(9)]); self.assertEqual(len(self.started()), 2)

    def test_discard_a_finished_one(self):
        self.home(); self.go(*[self.point(18 - i / 2, 400 * (i if i < 5 else 10 - i), 'Auto', 13.3) for i in range(1, 10)]); self.go(*[self.point(12 - i * 2, 0) for i in range(6)])
        self.assertEqual([t['open'] for t in self.trips()], [False]); self.finish(False)
        value = self.call('/v1/journey', 0); self.assertEqual(value['trips'], []); self.assertEqual(len(value['visits']), 1)

    def test_only_the_own_one(self):
        self.drive(); key = self.trips()[-1]['id']
        for who, body, code in ((1, {'trip_id': key, 'keep': False}, 404), (0, {'trip_id': key, 'keep': 'ja'}, 400), (0, {'trip_id': 'x', 'keep': True}, 404)):
            with self.assertRaises(urllib.error.HTTPError) as caught: self.finish(body['keep'], who, body['trip_id'])
            self.assertEqual(caught.exception.code, code); caught.exception.close()
        self.assertEqual(len(self.trips()), 1); self.assertTrue(self.call('/v1/bootstrap', 0)['features']['ride_finish_enabled'])
