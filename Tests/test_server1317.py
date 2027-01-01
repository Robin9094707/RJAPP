"""Release 13.17: sleep is noticed by itself, every night stays, and a good morning for the other one."""
import datetime as dt, json, unittest
from Tests import test_server131 as base

server = base.server
def later(**k): return server.iso(server.utc_now() + dt.timedelta(**k))


class Server1317Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)

    def me(self, who=0): return self.app.config['users'][who]['id']
    def nap(self, what, who=0, **body): return self.call('/v1/chat/nap/' + what, who, 'POST', body)
    def seen(self, who=1): return self.call('/v1/chat/nap', who)['theirs']
    def sleep(self, what, who=0, **body): return self.call('/v1/sleep/' + what, who, 'POST', body)
    def told(self, who=1):
        with self.app.database.connect() as db: return [dict(r) for r in db.execute("SELECT title,body FROM events WHERE target_id=? AND kind='sleep_report' ORDER BY rowid", (self.me(who),))]
    def sql(self, text, *args):
        with self.app.database.connect() as db: return db.execute(text, args).fetchall()
    def clock(self, hour, minute=0, day=12):
        """Everything here happens at a fixed time: a night has to be at night."""
        moment = dt.datetime(2027, 1, day, hour, minute, tzinfo=self.app.timezone).astimezone(dt.timezone.utc)
        server.utc_now = lambda: moment; server.iso_now = lambda: server.iso(moment)
        return moment
    def run(self, result=None):
        real = server.utc_now, server.iso_now
        try: return super().run(result)
        finally: server.utc_now, server.iso_now = real
    def night(self, end, minutes=450, score=84, **more):
        start = end - dt.timedelta(minutes=minutes + 20)
        return {'night': {'start_at': server.iso(start), 'end_at': server.iso(end), 'total_minutes': minutes, 'rem_minutes': 100, 'core_minutes': minutes - 160, 'deep_minutes': 60, 'awake_minutes': 20, 'unspecified_minutes': 0, 'wake_count': 2, 'source': 'Uhr'},
                'segments': [{'stage': 'core', 'start_at': server.iso(start), 'end_at': server.iso(end)}], 'history': [], 'score': score, 'duration_points': 48.5, 'interruption_points': 17.5, 'baseline_nights': 0, 'target_minutes': 480, 'algorithm': 'rj_sleep_v3', 'provisional': True} | more
    def used(self, moment, who=0):
        with self.app.database.connect() as db: db.execute("INSERT OR REPLACE INTO app_activity(user_id,foreground_at,foreground_ended_at) VALUES(?,?,?)", (self.me(who), server.iso(moment), server.iso(moment)))

    def test_it_is_on_from_the_start_and_off_stays_off(self):
        self.assertTrue(self.call('/v1/chat/nap', 0)['auto']); self.assertTrue(self.call('/v1/bootstrap', 0)['features']['sleep_enabled'])
        self.nap('auto', on=False); self.nap('sense', asleep=True, at=later(minutes=-20)); self.assertIsNone(self.seen())
        self.assertFalse(self.call('/v1/chat/nap', 0)['auto'])

    def test_a_phone_in_the_hand_ends_only_its_own_guess(self):
        self.clock(14, 0); self.nap('start', kind='nap', until=later(minutes=90)); self.clock(14, 20)
        self.sleep('signs', locked=False); self.assertIsNotNone(self.seen())
        self.nap('end'); self.clock(23, 40); self.nap('sense', asleep=True, at=later(minutes=-30)); self.clock(23, 59)
        self.sleep('signs', locked=False); self.assertIsNotNone(self.seen())

    def test_an_iphone_without_a_watch_is_asked_quietly_at_night(self):
        asked = []; self.app.apns.background = lambda user, data: asked.append((user, data['rj_event_kind']))
        now = self.clock(23, 30); self.app.sleep.tick(now); self.assertEqual(asked, [])
        self.sleep('signs', locked=False); self.app.sleep.tick(now); self.app.sleep.tick(now); self.assertEqual(asked, [(self.me(0), 'heartbeat')])
        self.app.sleep.tick(self.clock(23, 59)); self.assertEqual(len(asked), 1)
        self.app.sleep.tick(self.clock(13, 0, day=13)); self.assertEqual(len(asked), 1)
        end = self.clock(7, 0, day=14); self.sleep('night', **self.night(end)); self.app.sleep.tick(self.clock(23, 30, day=14)); self.assertEqual(len(asked), 1)

    def test_the_watch_says_asleep_and_awake(self):
        now = self.clock(23, 50); self.nap('sense', asleep=True, at=later(minutes=-30))
        seen = self.seen(); self.assertEqual((seen['kind'], seen['source'], 'by' in seen), ('sleep', 'watch', False))
        self.assertEqual(server.parse_iso(seen['until']) - now, dt.timedelta(hours=3))       # at night it holds on longer
        self.clock(7, 0, 13); self.nap('sense', asleep=True, at=later(minutes=-200)); self.nap('sense', asleep=False, at=later(seconds=0)); self.assertIsNone(self.seen())
        state = self.sql('SELECT * FROM sleep_state')[0]; self.assertEqual((state['begun'], state['woke_at']), (server.iso(now - dt.timedelta(minutes=30)), later(seconds=0)))

    def test_an_iphone_alone_judges_only_at_night(self):
        self.clock(15, 0); self.used(server.utc_now() - dt.timedelta(hours=3))
        self.sleep('signs', locked=True, still_since=later(hours=-3), steps=0); self.assertIsNone(self.seen())      # lies on a desk
        now = self.clock(23, 55); self.used(now - dt.timedelta(minutes=20))
        self.sleep('signs', locked=True, still_since=later(hours=-3), steps=0); self.assertIsNone(self.seen())      # was used a moment ago
        now = self.clock(0, 30, 13); self.sleep('signs', locked=True, still_since=later(hours=-3), steps=0)
        seen = self.seen(); self.assertEqual((seen['source'], seen['by'], seen['since']), ('watch', 'phone', server.iso(now - dt.timedelta(minutes=55))))
        self.clock(6, 40, 13); self.sleep('signs', locked=False, steps=0); self.assertIsNone(self.seen())
        self.assertEqual(self.error('/v1/sleep/signs', 0, 'POST', {'locked': 'yes'}), 400)

    def test_a_day_without_the_iphone_does_not_make_the_night_longer(self):
        self.used(self.clock(14, 0)); now = self.clock(22, 30)
        self.sleep('signs', locked=True, still_since=later(hours=-8), steps=0)
        self.assertEqual(server.parse_iso(self.seen()['since']), now - dt.timedelta(hours=1))

    def test_opening_rj_love_ends_it_and_a_glance_at_night_keeps_the_beginning(self):
        begun = self.clock(23, 30); self.nap('sense', asleep=True, at=later(seconds=0))
        self.clock(3, 0, 13); self.nap('sense', asleep=True, at=later(seconds=0)); self.call('/v1/activity', 0, 'POST', {'mode': 'foreground'}); self.assertIsNone(self.seen())
        self.nap('sense', asleep=True, at=later(seconds=0)); self.assertIsNone(self.seen())                          # has it open
        self.used(self.clock(3, 1, 13)); self.clock(3, 45, 13); self.nap('sense', asleep=True, at=later(minutes=-40))
        self.assertEqual(self.seen()['since'], server.iso(begun)); self.app.sleep.tick(); self.assertEqual(self.told(), [])

    def test_a_good_morning_with_the_night_once(self):
        end = self.clock(7, 0, 13); self.sleep('night', **self.night(end)); self.app.sleep.tick(); self.assertEqual(self.told(), [])
        self.clock(7, 5, 13); self.app.sleep.tick(); self.app.sleep.tick()
        told = self.told(); self.assertEqual(len(told), 1); self.assertIn('ist wach', told[0]['title']); self.assertIn('7 Std. 30 Min. geschlafen · Schlafindex 84 (Hoch)', told[0]['body']); self.assertIn('Tiefschlaf 1 Std.', told[0]['body'])
        self.assertEqual(self.told(0), [])
        for who in (0, 1):
            cards = [e for e in self.call('/v1/chat?events=1', who)['events'] if e['kind'] == 'sleep']
            self.assertEqual((len(cards), cards[0]['details']['night']['score']), (1, 84))
        # Better values later change the card, not the peace.
        self.sleep('night', **self.night(end + dt.timedelta(minutes=10), 460, 88)); self.app.sleep.tick()
        self.assertEqual(len(self.told()), 1); self.assertEqual([e for e in self.call('/v1/chat?events=1', 1)['events'] if e['kind'] == 'sleep'][0]['details']['night']['score'], 88)

    def test_nobody_is_woken_by_it(self):
        end = self.clock(7, 0, 13); self.sleep('night', **self.night(end)); self.nap('sense', 1, asleep=True, at=later(hours=-1))
        self.clock(7, 30, 13); self.app.sleep.tick(); self.assertEqual(self.told(), [])
        self.nap('end', 1); self.app.sleep.tick(); self.assertEqual(len(self.told()), 1)

    def test_an_old_night_is_no_news(self):
        end = self.clock(7, 0, 13); self.clock(20, 0, 13); self.sleep('night', **self.night(end)); self.app.sleep.tick(); self.assertEqual(self.told(), [])
        self.assertEqual(self.call('/v1/sleep', 1)['theirs']['night']['score'], 84)

    def test_without_health_there_is_an_estimate_and_phases_replace_it(self):
        self.clock(23, 0); self.nap('sense', asleep=True, at=later(seconds=0))
        end = self.clock(6, 50, 13); self.nap('sense', asleep=False, at=later(seconds=0)); self.app.sleep.tick(); self.assertEqual(self.told(), [])
        self.clock(7, 1, 13); self.app.sleep.tick(); told = self.told(); self.assertEqual(len(told), 1); self.assertIn('Ungefähr 7 Std. 50 Min.', told[0]['body'])
        self.assertTrue(self.call('/v1/sleep', 1)['theirs']['night']['estimated'])
        self.sleep('night', **self.night(end, 440, 79)); night = self.call('/v1/sleep', 1)['theirs']['night']; self.assertEqual((night['estimated'], night['score']), (False, 79))
        self.assertEqual(len(self.sql('SELECT 1 FROM sleep_nights')), 1)

    def test_phases_arrive_after_getting_up(self):
        self.clock(23, 0); self.nap('sense', asleep=True, at=later(seconds=0)); self.clock(5, 0, 13); self.nap('sense', asleep=True, at=later(seconds=0))
        end = self.clock(7, 0, 13); self.sleep('night', **self.night(end)); self.assertIsNone(self.seen())

    def test_hidden_means_hidden(self):
        end = self.clock(7, 0, 13); self.sleep('night', **self.night(end)); self.clock(7, 5, 13); self.app.sleep.tick()
        self.sleep('choice', share=False); self.assertEqual(self.call('/v1/sleep', 1)['theirs'], {'shared': False}); self.assertEqual(self.error('/v1/sleep/history?days=30', 1), 404)
        card = [e for e in self.call('/v1/chat?events=1', 1)['events'] if e['kind'] == 'sleep']; self.assertTrue(not card or card[0].get('deleted'))
        self.sleep('nights', nights=[self.night(end - dt.timedelta(days=3))]); self.assertEqual(len(self.sql('SELECT 1 FROM sleep_nights')), 1)
        self.sleep('choice', share=True); self.assertEqual(self.call('/v1/sleep', 1)['theirs']['night']['score'], 84)

    def test_no_message_when_it_is_not_wanted(self):
        self.sleep('choice', 1, report=False); end = self.clock(7, 0, 13); self.sleep('night', **self.night(end)); self.clock(7, 5, 13); self.app.sleep.tick()
        self.assertEqual(self.told(), []); self.assertTrue([e for e in self.call('/v1/chat?events=1', 1)['events'] if e['kind'] == 'sleep'])

    def test_two_years_stay_with_every_phase(self):
        end = self.clock(7, 0, 13)
        for start in range(0, 720, 40): self.sleep('nights', nights=[self.night(end - dt.timedelta(days=d), 400 + d % 60, 60 + d % 40) for d in range(start, start + 40)])
        self.app.cleanup()
        month, years = self.call('/v1/sleep/history?days=30', 1)['nights'], self.call('/v1/sleep/history?days=730', 1)['nights']
        self.assertEqual((len(month), len(years)), (30, 720)); self.assertNotIn('segments', years[-1])
        self.assertEqual(len(self.call('/v1/sleep/night?id=' + years[-1]['id'], 1)['segments']), 1)
        self.app.sleep.tick(); self.assertLessEqual(len(self.told()), 1)
        self.assertEqual(self.error('/v1/sleep/history?days=5', 1), 400); self.assertEqual(self.error('/v1/sleep/night?who=mine&id=' + years[0]['id'], 1), 404)
        self.assertEqual(self.error('/v1/sleep/nights', 0, 'POST', {'nights': [self.night(end)] * 41}), 400)

    def test_naps_of_the_day_are_kept(self):
        start = self.clock(14, 0); self.nap('start', until=later(hours=2)); self.clock(15, 0); self.nap('end')
        naps = self.call('/v1/sleep/history?days=30', 1)['naps']; self.assertEqual((len(naps), naps[0]['minutes'], naps[0]['source']), (1, 60, 'hand'))
        self.sleep('nights', naps=[{'start_at': server.iso(start + dt.timedelta(minutes=8)), 'end_at': server.iso(start + dt.timedelta(minutes=55))}])
        naps = self.call('/v1/sleep/history?days=30', 1)['naps']; self.assertEqual((len(naps), naps[0]['minutes'], naps[0]['source']), (1, 47, 'health'))
        self.nap('start', kind='rest', until=later(hours=1)); self.clock(15, 50); self.nap('end'); self.assertEqual(len(self.call('/v1/sleep/history?days=30', 1)['naps']), 1)

    def test_older_apps_go_on(self):
        end = self.clock(7, 0, 13); old = self.night(end, score=None, algorithm='rj_sleep_v2'); old.pop('provisional'); old.pop('score')
        self.call('/v1/presence', 0, 'POST', {'sleep_summary': old, 'app_state': 'background'}); self.assertEqual(self.call('/v1/sleep', 1)['theirs']['night']['total_minutes'], 450)
        bad = self.night(end, algorithm='rj_sleep_v2'); self.assertEqual(self.error('/v1/presence', 0, 'POST', {'sleep_summary': bad}), 400)
        self.call('/v1/presence', 0, 'POST', {'sleep_summary': self.night(end), 'app_state': 'background'}); self.assertEqual(self.call('/v1/sleep', 1)['theirs']['night']['score'], 84)
        self.clock(7, 5, 13); self.app.sleep.tick()
        old = json.loads(self.raw('/v1/chat?events=1', 1, headers={'X-RJ-App-Version': '13.16.0'})[1])
        self.assertNotIn('sleep', [e['kind'] for e in old['events']]); self.assertIn('sleep', [e['kind'] for e in self.call('/v1/chat?events=1', 1)['events']])

    def test_the_watch_takes_over_from_the_iphone(self):
        self.used(self.clock(22, 0)); self.clock(23, 30); self.sleep('signs', locked=True, still_since=later(hours=-1), steps=0); self.assertEqual(self.seen()['by'], 'phone')
        self.nap('sense', asleep=True, at=later(minutes=-5)); self.assertNotIn('by', self.seen())


if __name__ == '__main__': unittest.main()
