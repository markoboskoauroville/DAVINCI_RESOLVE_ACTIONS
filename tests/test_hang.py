#!/usr/bin/env python3
"""Tests of the hang note (v29, 23.12.2026): an old note is never believed, and hang_restart.py always writes an end.
DaVinci Resolve is never touched: subprocess, the voice and the state file of the scripts are replaced by stand-ins.
    python3 tests/test_hang.py
"""
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
sys.dont_write_bytecode = True
import hang_watch as hw                                          # noqa: E402
import hang_restart as hr                                        # noqa: E402

FIXTURE = os.path.join(ROOT, 'tests/fixtures/resolve-hang.stale.json')

# hang_restart.py in its own process, with nothing real behind it: argv = scripts, state file, router port, mode
CHILD = r'''
import sys, types, time
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import hang_watch as hw, hang_restart as hr
hw.STATE = sys.argv[2]
hw.say = lambda t: None
real = hr.subprocess
hr.subprocess = types.SimpleNamespace(run=lambda *a, **k: types.SimpleNamespace(returncode=0), DEVNULL=real.DEVNULL,
                                      TimeoutExpired=real.TimeoutExpired)
hr.port = lambda: int(sys.argv[3])
hr.OPEN_WAIT = 2
hr.OPEN_LOOK = 0.1
def quit_stub(*a, **k):
    if sys.argv[4] == 'raise': raise real.TimeoutExpired('macro', 60)
    if sys.argv[4] == 'slow': print('quitting', flush=True); time.sleep(30)
    return 'saved and quit'
hr.save_and_quit = quit_stub
hr.main()
'''


class Base(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.state = os.path.join(self.dir.name, 'hang.json')
        p = mock.patch.object(hw, 'STATE', self.state)
        p.start()
        self.addCleanup(p.stop)

    def put(self, **d):
        json.dump(d, open(self.state, 'w'))

    def got(self):
        return json.load(open(self.state))


class OldNote(Base):
    def test_the_note_of_22_12_is_stale(self):
        self.assertTrue(hw.stale(json.load(open(FIXTURE))))

    def test_router_start_clears_the_note_of_22_12(self):
        self.put(**json.load(open(FIXTURE)))
        hw.clear_stale(lambda t: None)
        self.assertEqual(self.got()['state'], 'ok')

    def test_a_dead_writer_makes_a_fresh_note_stale(self):
        p = subprocess.Popen(['/usr/bin/true'])
        p.wait()
        self.assertTrue(hw.stale({'state': 'restarting', 'pid': p.pid, 'updated': time.time()}))

    def test_a_living_writer_is_believed(self):
        self.assertFalse(hw.stale({'state': 'restarting', 'pid': os.getpid(), 'updated': time.time()}))

    def test_a_hang_that_still_lasts_stays_on_screen(self):
        self.assertFalse(hw.stale({'state': 'hung', 'pid': os.getpid(), 'updated': time.time() - 3600}))

    def test_a_silent_restart_is_stale_after_the_limit(self):
        self.assertTrue(hw.stale({'state': 'restarting', 'pid': os.getpid(), 'updated': time.time() - hw.STALE - 1}))

    def test_a_failed_end_is_readable_after_its_writer_left(self):
        d = {'state': 'hung', 'final': True, 'pid': 999999, 'updated': time.time()}
        self.assertFalse(hw.stale(d))
        self.assertTrue(hw.stale(dict(d, updated=time.time() - hw.STALE - 1)))

    def test_writing_names_the_writer(self):
        hw.write_state({'state': 'restarting'})
        self.assertEqual(self.got()['pid'], os.getpid())


class End(Base):
    def child(self, mode, port=9):
        self.put(state='hung', kind='FROZEN', project='P', snap=None)
        return subprocess.Popen([sys.executable, '-c', CHILD, os.path.join(ROOT, 'scripts'), self.state, str(port), mode],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)

    def ended_failed(self):
        d = self.got()
        self.assertEqual((d['state'], d.get('kind'), d.get('final')), ('hung', 'RESTART', True))

    def test_a_crash_writes_failed(self):
        p = self.child('raise')
        p.communicate(timeout=20)
        self.ended_failed()

    def test_sigterm_writes_failed(self):
        p = self.child('slow')
        p.stdout.readline()
        p.send_signal(signal.SIGTERM)
        p.communicate(timeout=20)
        self.ended_failed()

    def test_killed_is_stale_at_once(self):
        p = self.child('slow')
        p.stdout.readline()
        p.kill()
        p.communicate(timeout=20)
        self.assertEqual(self.got()['state'], 'restarting')
        self.assertTrue(hw.stale(self.got()))

    def test_the_router_dies_under_it(self):
        code = ('from http.server import *\n'
                'class H(BaseHTTPRequestHandler):\n'
                '    def do_POST(s):\n'
                '        print("asked", flush=True); import time; time.sleep(30)\n'
                '    def log_message(s, *a): pass\n'
                'h = HTTPServer(("127.0.0.1", 0), H); print(h.server_port, flush=True); h.serve_forever()')
        router = subprocess.Popen([sys.executable, '-c', code], stdout=subprocess.PIPE, text=True)
        self.addCleanup(router.stdout.close)
        port = int(router.stdout.readline())
        p = self.child('ok', port)
        self.assertEqual(router.stdout.readline().strip(), 'asked')
        router.kill()
        router.wait()
        p.communicate(timeout=20)
        self.ended_failed()

    def test_a_good_restart_writes_restarted(self):
        class H(BaseHTTPRequestHandler):
            def do_POST(s):
                s.rfile.read(int(s.headers['Content-Length']))
                b = json.dumps({'ok': True, 'result': 'P'}).encode()
                s.send_response(200); s.send_header('Content-Length', str(len(b))); s.end_headers(); s.wfile.write(b)

            def log_message(s, *a):
                pass
        import threading
        srv = HTTPServer(('127.0.0.1', 0), H)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        self.child('ok', srv.server_port).communicate(timeout=20)
        self.assertEqual(self.got()['state'], 'restarted')


class Stop(Exception):
    pass


class Watch(Base):
    """The watcher, one look at a time, with a router stand-in."""
    def looks(self, answer, n=1, router_state='ready'):
        class R:
            state = router_state

            def submit(self, *a):
                return answer
        naps = iter([None] * n)

        def sleep(_):
            try:
                next(naps)
            except StopIteration:
                raise Stop
        with mock.patch.object(hw.time, 'sleep', sleep), mock.patch.object(hw, 'say'), \
                mock.patch.object(hw.subprocess, 'Popen') as popen:
            with self.assertRaises(Stop):
                hw.watch(R(), lambda t: None)
            return popen

    IDLE = (200, {'ok': True, 'result': {'project': 'P', 'rendering': False, 'jobs': []}})

    def test_a_dead_restart_does_not_blind_the_watcher(self):
        self.put(**json.load(open(FIXTURE)))
        self.looks(self.IDLE)
        self.assertEqual(self.got()['state'], 'ok')

    def test_a_render_hang_ends_when_the_render_is_gone(self):
        self.put(state='hung', kind='RENDER', pid=os.getpid(), updated=time.time())
        self.looks(self.IDLE)
        self.assertEqual(self.got()['state'], 'ok')

    def test_a_hang_ends_when_resolve_is_closed(self):
        self.put(state='hung', kind='FROZEN', pid=os.getpid(), updated=time.time())
        self.looks((503, {}), router_state='gone')
        self.assertEqual(self.got()['state'], 'ok')

    def test_frozen_without_a_render_only_warns(self):
        with mock.patch.object(hw, 'FROZEN', -1):
            popen = self.looks((503, {}), n=2, router_state='busy')
        self.assertEqual(self.got()['state'], 'hung')
        popen.assert_not_called()


class App(unittest.TestCase):
    """What can be read in the Swift source here; HangNoteTests.swift runs in Actions (nothing compiles on the Mac)."""
    def src(self, f):
        return open(os.path.join(ROOT, 'app', f)).read()

    def test_the_x_is_the_shared_one_in_the_heading_row(self):
        self.assertIn('struct CloseX', self.src('Common.swift'))
        self.assertIn('CloseX(', self.src('Main.swift'))
        body = self.src('Hang.swift').split('var body: some View', 1)[1]
        self.assertRegex(body, re.compile(r'HStack[^\n]*\n\s*Text\(title\).*?Spacer.*?CloseX\(.*?h\.why', re.S))
        self.assertNotIn('✕', body)

    def test_the_panel_never_takes_the_keyboard(self):
        self.assertRegex(self.src('Hang.swift'), r'override var canBecomeKey: Bool \{ false \}')

    def test_a_running_restart_is_not_killed_as_an_orphan(self):
        self.assertIn('hang_restart.py', self.src('Pages.swift'))


if __name__ == '__main__':
    unittest.main(warnings='ignore')
