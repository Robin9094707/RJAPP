"""Release 13.10.1: the watch rings without CallKit, whose place counts, and asking the watch for it."""
import json, pathlib, sys, time, unittest
from unittest.mock import patch
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import test_server134 as older
server, new = older.server, older.new


class PlaceTests(older.ApartTests.__mro__[1]):
    HOME, CITY, DOOR = {'latitude': 51.2, 'longitude': 6.7}, {'latitude': 51.3, 'longitude': 6.9}, {'latitude': 51.3002, 'longitude': 6.9001}
    for name in ('ago', 'phone', 'watch', 'seen', 'spot'): locals()[name] = getattr(older.ApartTests, name)
    def choose(self, source): self.call('/v1/presence/source', 0, 'POST', {'source': source})
    def who_is(self, who=1): return self.app.config['users'][who]['id']
    def silent(self, since=300): self.app.life.state(self.who_is())['seen'] = server.utc_now() - older.base.dt.timedelta(seconds=since)
    def wrist(self, **more): return self.watch(location_timestamp=self.ago(seconds=20), **more)

    def test_a_dead_iphone_leaves_the_watch_as_the_only_source(self):
        self.phone(at=self.ago(minutes=40)); self.wrist(apart=False, asked=True, worn=False, **self.CITY)
        self.assertEqual(self.spot(), self.HOME)  # the iPhone was just heard
        with patch.object(self.app.life, 'offline', lambda user: {'since': self.ago(minutes=9), 'sure': True}): seen = self.seen(); self.assertEqual((seen['latitude'], seen['watch']['source']), (self.CITY['latitude'], 'watch'))
        # Back again with a newer place: the iPhone counts at once.
        self.phone(at=self.ago(seconds=1)); self.assertEqual((self.spot(), self.seen()['watch']['source']), (self.HOME, 'phone'))

    def test_both_were_asked_and_only_the_watch_answered(self):
        self.phone(at=self.ago(minutes=40)); self.silent(); self.wrist(apart=False, asked=True, **self.CITY); self.silent()
        self.assertEqual(self.spot(), self.CITY)
        self.wrist(apart=False); self.silent(); self.assertEqual(self.spot(), self.CITY)  # an ordinary report keeps it
        self.wrist(apart=False, asked=True, worn=False, charging=True, **self.CITY); self.silent(); self.assertEqual(self.spot(), self.HOME)

    def test_side_by_side_only_the_iphone_counts(self):
        self.phone(at=self.ago(minutes=1)); self.wrist(apart=False, asked=True, **self.CITY); self.assertEqual(self.spot(), self.HOME)
        self.choose('watch'); self.assertEqual((self.spot(), self.seen()['watch']['source']), (self.CITY, 'watch'))
        self.choose('phone'); self.assertEqual(self.spot(), self.HOME)

    def test_the_iphone_back_beside_the_watch_counts_again(self):
        self.phone(at=self.ago(minutes=40)); self.wrist(**self.CITY); self.assertEqual(self.spot(), self.CITY)
        # Separated at the door of the same house, so it never moved far from there.
        self.do("UPDATE watch_state SET payload=json_set(payload,'$.phone',json(?))", json.dumps(self.DOOR))
        self.phone(at=self.ago(seconds=1), **self.DOOR); self.assertEqual((self.spot(), self.seen()['watch']['source']), (self.DOOR, 'phone'))

    def test_the_place_that_was_asked_for_goes_with_the_sharing(self):
        self.phone(); self.wrist(apart=False, asked=True, **self.CITY); self.phone(share=False); self.choose('watch')
        self.assertNotIn('latitude', self.seen()); self.assertEqual(self.rows('SELECT * FROM watch_state'), [])

    def test_refreshing_asks_the_right_device(self):
        self.enable_apns(); self.phone(); sent = []
        def deliver(user, token, environment, payload, **more): sent.append('watch' if payload.get('rj_locate') else 'phone'); return '200', ''
        def refresh():
            sent.clear(); self.app.last_live_push.clear(); answer = self.call('/v1/live-location', 0, 'POST', {'active': True, 'once': True}); time.sleep(0.5); return answer['asked'], sorted(set(sent))
        self.register(1, server.APP_BUNDLE_ID, 'a' * 64)
        with patch.object(self.app.apns, 'deliver', deliver), patch.object(server.RJLoveApplication, 'PHONE_PATIENCE', 0.1):
            self.assertEqual(refresh(), ('phone', ['phone']))
            self.register(1, 'de.rj.love.watchkitapp', 'c' * 64); self.choose('phone'); self.assertEqual(refresh(), ('phone', ['phone']))
            self.choose('auto'); self.assertEqual(refresh(), ('phone', ['phone', 'watch']))  # the iPhone stayed silent
            self.choose('watch'); self.assertEqual(refresh(), ('watch', ['watch']))
            self.choose('auto'); self.watch(); self.assertEqual(refresh(), ('both', ['phone', 'watch']))

    def test_a_waiting_map_hears_the_watch(self):
        self.phone(); first = self.call('/v1/presence/partner', 0)['cursor']
        timer = server.threading.Timer(0.4, lambda: self.wrist(**self.CITY)); timer.start(); begun = time.monotonic()
        news = self.call(f'/v1/presence/partner?after={first.replace("|", "%7C")}&wait=6', 0); self.assertLess(time.monotonic() - begun, 4)
        self.assertEqual(news['presence']['latitude'], self.CITY['latitude']); self.assertNotEqual(news['cursor'], first)

    def test_whoever_writes_knows_that_it_stays_silent(self):
        self.phone(); self.assertNotIn('hush', self.seen())
        self.phone(focused=True); self.assertEqual(self.seen()['hush'], {'by': 'focus', 'urgent': True})
        self.call('/v1/quiet', 1, 'POST', {'until': server.iso(server.utc_now() + older.base.dt.timedelta(hours=1))}); self.assertEqual(self.seen()['hush'], {'by': 'quiet', 'urgent': True})
        self.call('/v1/quiet', 1, 'POST', {'until': ''}); self.phone(focused=False); self.assertNotIn('hush', self.seen())


if __name__ == '__main__': unittest.main()
