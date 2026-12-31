"""Release 13.8: the number on the icon and what the two seal together."""
import time
import unittest
from unittest.mock import patch
from Tests import test_server110 as eleven
from Tests import test_server131 as base

server = base.server
PHONE = 'ab' * 32


class Server138Tests(unittest.TestCase):
    for name in ('setUp', 'tearDown', 'request', 'call', 'enable_apns', 'register', 'error', 'raw', 'upload', 'say'): locals()[name] = getattr(base.Server131Tests, name)
    events = eleven.Server110Tests.events

    def listen(self):
        self.enable_apns(); self.sent = []
        def deliver(user_id, token, environment, payload, **more): self.sent.append((user_id, payload, more)); return '200', ''
        for patcher in (patch.object(self.app.apns, 'deliver', side_effect=deliver), patch.object(self.app.apns, 'issues', return_value=[])): patcher.start(); self.addCleanup(patcher.stop)
        self.register(1, token=PHONE)
    def version(self, who, value): self.call('/v1/presence', who, 'POST', {'battery_level': 50, 'app_version': value})
    def duet(self, what, who, **body): return self.call('/v1/duet/' + what, who, 'POST', body)
    def live(self, who): return self.call('/v1/chat?live=1', who)['live']['duet']

    # The number

    def test_every_notification_carries_the_number_of_unread_messages(self):
        self.listen(); hub = self.app.notification_hub
        self.say(0, 'Eins'); second = self.say(0, 'Zwei')
        event = {'id': 'x', 'kind': 'record_chat', 'title': 'T', 'body': 'B', 'payload': {}}
        hub.send_apns(self.other, event); self.assertEqual(self.sent[-1][1]['aps']['badge'], 2)
        self.assertEqual(self.call('/v1/chat', 1)['unread'], 2)
        self.call('/v1/chat/read', 1, 'POST', {'through': second['id']})
        hub.send_apns(self.other, event); self.assertEqual(self.sent[-1][1]['aps']['badge'], 0)

    def test_reading_on_the_watch_clears_the_iphone_without_a_sound(self):
        self.listen(); message = self.say(0, 'Hallo'); time.sleep(0.3); self.sent.clear()
        self.app.chat.read(self.other, {'through': message['id']}, True); time.sleep(0.3)
        self.assertEqual([p for u, p, _ in self.sent if u == self.other], [{'aps': {'badge': 0}}])
        self.sent.clear(); self.app.chat.read(self.other, {'through': message['id']}, True); time.sleep(0.2); self.assertEqual(self.sent, [])

    # Together

    def test_nobody_reads_the_other_before_both_are_there(self):
        for who in (0, 1): self.version(who, '13.8.0')
        self.assertEqual(self.live(0), {'mine': None, 'waiting': False, 'theirs': None, 'since': None, 'seen': False})
        self.duet('seal', 0, words=' Dein   Lachen ')
        self.assertEqual(self.live(0)['mine'], 'Dein Lachen')
        waiting = self.live(1); self.assertTrue(waiting['waiting']); self.assertIsNone(waiting['theirs']); self.assertNotIn('Lachen', str(waiting))
        self.assertNotIn('Lachen', str(self.events(self.other, 'duet')))
        done = self.duet('seal', 1, words='Deine Ruhe'); self.assertEqual((done['theirs'], done['seen']), ('Dein Lachen', False))
        self.assertEqual(self.live(0)['theirs'], 'Deine Ruhe')
        self.assertEqual((len(self.events(self.user, 'duet')), len(self.events(self.other, 'duet'))), (1, 1))
        self.duet('seen', 0); self.assertTrue(self.live(0)['seen']); self.assertFalse(self.live(1)['seen'])

    def test_it_can_be_changed_until_the_other_one_answers(self):
        for who in (0, 1): self.version(who, '13.8.0')
        self.duet('seal', 0, words='Erst'); self.duet('seal', 0, words='Dann'); self.assertEqual(len(self.events(self.other, 'duet')), 1)
        self.duet('seal', 1, words='Ja'); self.duet('seal', 0, words='Zu spät'); self.assertEqual(self.live(1)['theirs'], 'Dann')

    def test_an_older_app_is_not_told_and_wrong_words_are_refused(self):
        self.version(1, '13.7.1'); self.duet('seal', 0, words='Hallo'); self.assertEqual(self.events(self.other, 'duet'), [])
        for words in ('', '   ', 'x' * 141, 5): self.assertEqual(self.error('/v1/duet/seal', 0, 'POST', {'words': words}), 400)
        self.duet('seen', 1); self.assertFalse(self.live(1)['seen']); self.assertEqual(self.error('/v1/duet/other', 0, 'POST', {}), 404)


if __name__ == '__main__': unittest.main()
