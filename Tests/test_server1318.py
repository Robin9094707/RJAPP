"""Release 13.18.0: rides that survive closing the app, rails, batteries over time, figures about the chat, who began a nap."""
import datetime as dt
import json
import unittest
import urllib.error
import uuid
from unittest.mock import patch
import Tests.test_server110 as eleven
server = eleven.server


class RideTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'events', 'point'): locals()[name] = getattr(eleven.Server110Tests, name)

    def go(self, *points, ride=None, who=None): self.app.journeys.add(who or self.user, list(points), ride)
    def trips(self): return self.call('/v1/journey', 0)['trips']
    def later(self, minutes): return patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=minutes))
    def phase(self, name, **more): return {'phase': name, 'at': server.iso_now()} | more
    def start(self):
        self.go(*[self.point(60 - i * 5, 0) for i in range(8)]); self.go(*[self.point(10 - i, 800 * (i + 1), 'Auto', 13.3) for i in range(8)], ride=self.phase('moving'))

    def test_swiped_away_is_a_pause_and_no_endless_ride(self):
        self.start(); self.app.journeys.interrupt(self.user)
        self.assertTrue(self.app.journeys.ride(self.user)['paused'])
        with self.later(12): self.assertIsNone(self.app.journeys.ride(self.user))
        with self.later(25): self.app.journeys.tick()
        self.assertFalse(self.trips()[-1]['open'])

    def test_reopened_goes_on_as_the_same_ride(self):
        self.start(); key = self.trips()[-1]['id']; self.app.journeys.interrupt(self.user)
        with self.later(6):
            self.go(self.point(0.5, 9800, 'Auto', 13.3), ride=self.phase('moving', resumed=server.iso_now()))
            self.assertNotIn('paused', self.app.journeys.ride(self.user) or {})
        with self.later(7): self.assertEqual([(t['id'], t['open']) for t in self.trips()], [(key, True)])

    def test_reopened_much_later_is_still_the_same_ride(self):
        self.start(); key = self.trips()[-1]['id']; since = server.iso_now(); self.app.journeys.interrupt(self.user)
        with self.later(30): self.app.journeys.tick(); self.assertFalse(self.trips()[-1]['open'])
        with self.later(40):
            self.go(self.point(0.5, 32000, 'Auto', 13.3), ride=self.phase('moving', resumed=since))
            self.assertEqual([t['id'] for t in self.trips() if t['mode'] == 'car' and t['open']], [key])
            self.assertGreater(self.trips()[-1]['distance_m'], 25000)

    def test_got_out_is_never_continued(self):
        self.start(); since = server.iso_now()
        with self.later(4): self.go(self.point(0.2, 6420, 'Zu Fuß', 1.3), ride=self.phase('left'))
        with self.later(7): self.app.journeys.pulse()
        first = self.trips()[-1]; self.assertFalse(first['open'])
        with self.later(20): self.go(self.point(0.5, 9000, 'Auto', 13.3), ride=self.phase('moving', resumed=since)); self.assertFalse(next(t for t in self.trips() if t['id'] == first['id'])['open'])

    def test_tunnel_towers_draw_nothing(self):
        self.start(); before = self.trips()[-1]['distance_m']
        self.go(self.point(2, 30000, 'Auto', None, 900), self.point(1.5, 100, 'Auto', None, 1400), ride=self.phase('moving'))
        self.assertAlmostEqual(self.trips()[-1]['distance_m'], before, delta=5)

    def test_old_impossible_speeds_are_repaired(self):
        self.start(); self.app.journeys.finish(self.user, self.trips()[-1]['id'], True) if hasattr(self.app.journeys, 'finish') else None
        key = self.trips()[-1]['id']
        with self.app.database.connect() as db: db.execute("UPDATE trips SET max_speed=297.8,open=0 WHERE id=?", (key,))
        self.app.journeys.repaired = False; self.app.journeys.tick()
        self.assertEqual([round(t['max_speed'], 1) for t in self.trips() if t['id'] == key], [13.3])


class RailTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'events', 'point'): locals()[name] = getattr(eleven.Server110Tests, name)

    @staticmethod
    def way(count=40, east=0.0, halts=()):
        t, north, points = 1000.0, 0.0, []
        for i in range(count):
            points.append({'lat': 51 + north / 111195, 'lon': 7 + east / 69978, 'pace': 15.0, 't': t, 'acc': 10}); north += 150; t += 10
            if i in halts: points += [{'lat': 51 + north / 111195, 'lon': 7 + east / 69978, 'pace': 0.0, 't': t + k * 6, 'acc': 10} for k in range(4)]; t += 30
        return points
    @staticmethod
    def rails(kind, stops=()): return lambda key: {'rails': [[kind, [[50.9, 7.0], [51.2, 7.0]]]] if kind else [], 'stops': list(stops)}

    def test_rails_say_train(self):
        judge = server.WayMap.judge
        self.assertEqual(judge(self.way(), self.rails('rail')), ('train', True)); self.assertEqual(judge(self.way(), self.rails('subway')), ('tram', True))
        self.assertEqual(judge(self.way(), self.rails('tram')), ('tram', False))
        self.assertIsNone(judge(self.way(east=60), self.rails('rail'))); self.assertIsNone(judge(self.way(), lambda key: None)); self.assertIsNone(judge(self.way(5), self.rails('rail')))

    def test_bus_stops_make_a_bus_likely(self):
        halts = (5, 12, 19, 26, 33); way = self.way(halts=halts); stops = [[p['lat'], p['lon']] for p in way if p['pace'] == 0]
        self.assertEqual(server.WayMap.judge(way, self.rails(None, stops)), ('bus', False)); self.assertIsNone(server.WayMap.judge(way, self.rails(None)))

    def test_result_and_own_word(self):
        self.app.journeys.add(self.user, [self.point(60 - i * 5, 0) for i in range(8)]); self.app.journeys.add(self.user, [self.point(10 - i, 800 * (i + 1), 'Auto', 13.3) for i in range(8)])
        key = self.call('/v1/journey', 0)['trips'][-1]['id']
        self.app.journeys.way_result(key, 'bus', False); self.assertEqual(self.call('/v1/journey', 0)['trips'][-1].get('maybe'), 'bus')
        self.app.journeys.way_result(key, 'train', True); self.assertEqual(self.call('/v1/journey', 0)['trips'][-1]['vehicle'], 'train')
        self.call('/v1/journey/correct', 0, 'POST', {'trip_id': key, 'vehicle': 'car'}); self.app.journeys.way_result(key, 'train', True)
        self.assertEqual(self.call('/v1/journey', 0)['trips'][-1].get('vehicle', 'car'), 'car')

    def test_asks_only_for_boxes_and_keeps_them(self):
        ways, asked = self.app.ways, []
        ways.live = True; ways.ask = lambda key: asked.append(key) or {'rails': [], 'stops': []}
        ways.tile('1700:140'); ways.tile('1700:140'); self.assertEqual(asked, ['1700:140'])
        def broken(key): raise OSError
        ways.ask = broken; self.assertIsNone(ways.tile('1:1')); ways.ask = lambda key: self.fail('muss warten'); self.assertIsNone(ways.tile('2:2'))


class BatteryTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'events', 'point', 'error'): locals()[name] = getattr(eleven.Server110Tests, name)

    def note(self, back, level, state='unplugged', motion='Stationär', who=None):
        with patch.object(server, 'utc_now', return_value=self.now - dt.timedelta(minutes=back)): self.app.power.note(who or self.user, {'battery_level': level, 'battery_state': state, 'motion': motion})

    def test_history_and_comparison(self):
        self.now = server.utc_now()
        for i in range(61): self.note(1200 - i * 12, 100 - i); self.note(1200 - i * 12, 100 - i // 2, who=self.other)
        for i in range(11): self.note(400 - i * 2, 40 + i * 3, 'charging')
        value = self.call('/v1/battery', 1)['people']; mine, theirs = value[self.user], value[self.other]
        self.assertTrue(mine['ready'] and not mine['health']); self.assertAlmostEqual(mine['hours'], 20, delta=0.6); self.assertAlmostEqual(theirs['hours'], 40, delta=1.5)
        self.assertAlmostEqual(mine['charge_rate'], 90, delta=3); self.assertGreater(mine['charges'], 0); self.assertEqual(mine['level'], 70); self.assertTrue(mine['charging'])
        lines = self.call('/v1/battery/log', 0)['lines']; self.assertGreater(len(lines[self.user]), 50); self.assertEqual(lines[self.user][-1][1:], [70, 1])

    def test_few_days_are_honest_and_presence_fills_it(self):
        self.call('/v1/presence', 0, 'POST', {'battery_level': 80, 'battery_state': 'unplugged', 'location_sharing': False})
        value = self.call('/v1/battery', 1)['people'][self.user]; self.assertFalse(value['ready']); self.assertEqual(value['level'], 80); self.assertNotIn('hours', value)

    def test_health_by_hand(self):
        value = self.call('/v1/battery/health', 0, 'POST', {'capacity': 91, 'cycles': 300}); self.assertEqual(value['people'][self.user]['health'][-1][1:], [91, 300])
        self.call('/v1/battery/health', 0, 'POST', {'capacity': 90}); self.assertEqual(len(self.call('/v1/battery', 1)['people'][self.user]['health']), 1)
        for bad in (20, 101, '90', True): self.assertEqual(self.error('/v1/battery/health', 0, 'POST', {'capacity': bad}), 400)
        self.assertEqual(self.call('/v1/battery/health', 0, 'POST', {'capacity': None})['people'][self.user]['health'], [])


class NumberTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'events', 'error'): locals()[name] = getattr(eleven.Server110Tests, name)

    def write(self, who, text, back, **more):
        at = server.iso(server.utc_now() - dt.timedelta(minutes=back)); body = json.dumps({'text': text} | more, ensure_ascii=False)
        with self.app.database.connect() as db: db.execute("INSERT INTO records(id,kind,owner_id,payload,size_bytes,created_at,updated_at) VALUES(?,'chat',?,?,?,?,?)", (str(uuid.uuid4()).upper(), who, body, len(body), at, at))
    def work(self):
        self.app.numbers.due = self.app.numbers.book_due = 0
        for _ in range(4): self.app.numbers.work()
        return self.call('/v1/chat-numbers', 0)

    def test_week_comes_by_itself_and_everything_only_when_asked(self):
        for i in range(700): self.write(self.user if i % 3 else self.other, 'Pizza Pizza und ich 😂' if i % 3 else 'Kuchen? Ich liebe dich', 20 + i)
        for i in range(50): self.write(self.user, 'Altertum', 60 * 24 * 30 + i)
        value = self.work(); self.assertIsNone(value['all']); self.assertEqual(value['run']['state'], 'idle')
        week = value['week']; self.assertEqual(week['total'], 700); self.assertEqual(week['words'][0][0], 'pizza'); self.assertNotIn('und', [w for w, _ in week['words']]); self.assertNotIn('altertum', [w for w, _ in week['words']])
        self.assertEqual(week['people'][self.user]['emojis'][0][0], '😂'); self.assertEqual(week['people'][self.other]['sums']['loves'], week['people'][self.other]['sums']['questions']); self.assertIn('kuchen', [w for w, _ in week['people'][self.other]['typical']])
        self.assertEqual(sum(map(sum, week['grid'])), 700)
        self.assertEqual(self.call('/v1/chat-numbers', 1, 'POST', {'action': 'start'})['run'], {'state': 'running', 'done': 0, 'total': 750})
        value = self.work(); self.assertEqual(value['run'], {'state': 'done', 'done': 750, 'total': 750}); self.assertEqual(value['all']['total'], 750); self.assertEqual(value['all']['words'][0], ['pizza', value['all']['people'][self.user]['sums']['messages'] * 2 - 100])
        self.write(self.user, 'Neuigkeit', 15); self.assertEqual(self.work()['all']['total'], 751); self.assertEqual(self.work()['all']['total'], 751)
        self.assertEqual(self.error('/v1/chat-numbers', 0, 'POST', {'action': 'weg'}), 400)

    def test_stop_and_continue(self):
        for i in range(900): self.write(self.user, 'Hallo Welt', 20 + i)
        numbers = self.app.numbers; numbers.due = 1e18; self.call('/v1/chat-numbers', 0, 'POST', {'action': 'start'})
        until = server.utc_now(); self.assertTrue(numbers.turn(until)); self.assertEqual(self.call('/v1/chat-numbers', 0, 'POST', {'action': 'stop'})['run'], {'state': 'stopped', 'done': 300, 'total': 900})
        self.assertFalse(numbers.turn(until)); self.call('/v1/chat-numbers', 0, 'POST', {'action': 'start'}); numbers.turn(until); numbers.turn(until); numbers.turn(until)
        value = self.call('/v1/chat-numbers', 0); self.assertEqual((value['run']['state'], value['all']['total']), ('done', 900))

    def test_answers_within_the_same_second(self):
        at = server.iso(server.utc_now() - dt.timedelta(minutes=30))
        for i in range(6): self.write(self.user if i % 2 else self.other, 'Hallo', 30)
        with self.app.database.connect() as db: db.execute("UPDATE records SET created_at=? WHERE kind='chat'", (at,))
        self.assertEqual(self.work()['week']['total'], 6)

    def test_hidden_words_stay_hidden_and_deleted_ones_do_not_count(self):
        for i in range(3): self.write(self.user, 'Geheimnis hier', 30 + i, formats=[{'at': 0, 'count': 9, 'cover': True}]); self.write(self.user, 'Gelöscht', 40 + i, deleted=True)
        text = json.dumps(self.work()['week'], ensure_ascii=False); self.assertNotIn('geheimnis', text); self.assertNotIn('gelöscht', text)

    def test_whole_life(self):
        self.assertFalse(self.call('/v1/chat-numbers/life', 0)['ready'])
        self.write(self.user, 'Erste', 60 * 24 * 200); self.write(self.user, 'Letzte', 30); self.app.numbers.write_book(True)
        value = self.call('/v1/chat-numbers/life', 0); self.assertTrue(value['ready']); self.assertEqual(sum(m.get('messages', 0) for m in value['months']), 2); self.assertEqual(value['months'], sorted(value['months'], key=lambda m: m['month'], reverse=True))


class NapTraceTests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'events', 'register', 'error'): locals()[name] = getattr(eleven.Server110Tests, name)

    def later(self, minutes): return patch.object(server, 'utc_now', return_value=server.utc_now() + dt.timedelta(minutes=minutes))
    def theirs(self): return self.call('/v1/chat/nap', 1)['theirs']
    def last(self):
        with self.app.database.connect() as db: return self.app.sleep.overview(db, self.other)['theirs'].get('last_nap')

    def test_by_hand_then_noticed_then_awake(self):
        naps = self.app.naps
        naps.post(self.user, 'start', {'kind': 'nap', 'until': server.iso(server.utc_now() + dt.timedelta(hours=2))}, 'watch')
        self.assertEqual(self.theirs()['started_by'], 'wrist')
        with self.later(20): naps.sense(self.user, {'asleep': True, 'at': server.iso_now()}); nap = naps.one(self.user); self.assertEqual((nap['asleep_by'], nap['started_by']), ('watch', 'wrist'))
        with self.later(60): naps.sense(self.user, {'asleep': False, 'at': server.iso_now()}); last = self.last(); self.assertEqual((last['started_by'], last['asleep_by'], last['ended_by']), ('wrist', 'watch', 'watch'))
        with self.later(70): naps.post(self.user, 'start', {'kind': 'nap', 'until': server.iso(server.utc_now() + dt.timedelta(hours=1))}, 'phone'); naps.end(self.user); self.assertEqual(self.last(), last)

    def test_noticed_and_opened_app(self):
        with patch.object(self.app.sleep, 'busy', return_value=False): self.app.naps.sense(self.user, {'asleep': True, 'at': server.iso(server.utc_now() - dt.timedelta(minutes=30))})
        self.assertEqual(self.theirs()['started_by'], 'watch'); self.app.sleep.active(self.user)
        self.assertEqual(self.last()['ended_by'], 'app'); self.assertEqual(self.call('/v1/sleep/history?days=30&who=theirs', 1)['log'][0]['started_by'], 'watch')

    def test_ran_out_and_hidden(self):
        self.call('/v1/chat/nap/start', 0, 'POST', {'kind': 'rest', 'until': server.iso(server.utc_now() + dt.timedelta(minutes=30))})
        with self.later(40): self.app.sleep.tick(); self.assertEqual((self.last()['ended_by'], self.last()['started_by']), ('time', 'hand')); self.call('/v1/sleep/choice', 0, 'POST', {'share': False}); self.assertIsNone(self.last())


if __name__ == '__main__': unittest.main()
