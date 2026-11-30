#!/usr/bin/env python3
"""Check watchdog delivery and state changes without touching the desktop."""

import hashlib
import json
import os
from pathlib import Path
import shlex
import signal
import subprocess
import tempfile
import time
import unittest


REPO = Path(__file__).resolve().parents[1]
WATCHDOG = REPO / 'root/watchdog/usr/local/libexec/watchdog'


class Watchdog(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='dotfiles-watchdog-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / 'bin'
        self.bin.mkdir()
        self.state = self.root / 'run'
        for name in ('pending', 'active', 'state'):
            (self.state / name).mkdir(parents=True, exist_ok=True)
        (self.root / 'power').mkdir()
        (self.root / 'ready').touch()
        for name in ('services', 'pids', 'apps', 'outputs'):
            (self.root / name).write_text('')
        self.mock('as-user', '[ -f "$FIXTURE/ready" ] || exit 1\nexec "$@"')
        self.mock('df', 'case "$*" in *ipcent*) cat "$FIXTURE/inodes" ;; *) cat "$FIXTURE/disks" ;; esac')
        self.mock('fuser', 'cat "$FIXTURE/pids"; [ -s "$FIXTURE/pids" ]')
        self.mock('ps', 'cat "$FIXTURE/apps"')
        self.mock('pactl', 'cat "$FIXTURE/outputs"')
        self.mock('systemctl', '''case "$*" in
list-units*) cat "$FIXTURE/services" ;;
*is-active*) [ -f "$FIXTURE/running" ] ;;
restart*) [ ! -f "$FIXTURE/restart-fails" ] || exit 1; touch "$FIXTURE/running" ;;
esac''')
        notify = self.bin / 'notify-send'
        notify.write_text('''#!/usr/bin/python3
import json, os, sys, time
from pathlib import Path
root = Path(os.environ['FIXTURE'])
def record(event):
    with (root / 'notify-log').open('a') as f:
        f.write(json.dumps([event, os.getpid(), time.monotonic(), sys.argv[1:]]) + '\\n')
record('start')
if (root / 'send-fails').exists():
    sys.exit(1)
print(42, flush=True)
time.sleep(float(os.environ.get('STUB_SLEEP', '0')))
choice = root / 'choice'
if choice.exists():
    print(choice.read_text().strip(), flush=True)
record('end')
sys.exit(124 if (root / 'after-id-timeout').exists() else 0)
''')
        notify.chmod(0o700)
        source = WATCHDOG.read_text().replace('/usr/local/libexec/as-session-user', str(self.bin / 'as-user'))
        source = source.replace('/sys/class/power_supply', str(self.root / 'power'))
        source = source.replace('/proc/asound', str(self.root / 'audio'))
        source = source.replace('/dev/video', str(self.root / 'video'))
        self.script = self.root / 'watchdog'
        self.script.write_text(source)
        self.env = dict(os.environ, PATH=f'{self.bin}:/usr/bin:/bin',
                        FIXTURE=str(self.root), RUNTIME_DIRECTORY=str(self.state))

    def mock(self, name, body):
        path = self.bin / name
        path.write_text(f'#!/bin/sh\n{body}\n')
        path.chmod(0o700)

    def run_bash(self, code, **env):
        result = subprocess.run(['bash', '-c', f'source {shlex.quote(str(self.script))}\n{code}'],
                                env=dict(self.env, **env), text=True, capture_output=True, timeout=15)
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(result.stderr, '')
        return result.stdout

    def event_files(self, key, folder='pending'):
        digest = hashlib.sha256(key.encode()).hexdigest()
        files = list((self.state / folder).glob(f'*.{digest}'))
        path = self.state / folder / digest
        if path.exists():
            files.append(path)
        return sorted(files, key=lambda p: p.stat().st_mtime_ns)

    def event(self, key, folder='pending'):
        files = self.event_files(key, folder)
        return files[-1].read_bytes().decode().split('\0')[:-1] if files else None

    def notifications(self):
        log = self.root / 'notify-log'
        return [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []

    def disk(self, pct=91, avail=4_000_000_000, size=100_000_000_000, inode=1):
        (self.root / 'disks').write_text(f'Filesystem 1B-blocks Use% Avail Mounted on\n/dev/test {size} {pct}% {avail} /media/My Disk\n')
        (self.root / 'inodes').write_text(f'Filesystem IUse%\n/dev/test {inode}%\n')

    def battery(self, cap=19, status='Discharging', model='', scope='System', name='BAT0'):
        path = self.root / 'power' / name
        path.mkdir(exist_ok=True)
        (path / 'type').write_text('Battery\n')
        (path / 'uevent').write_text(f'POWER_SUPPLY_CAPACITY={cap}\nPOWER_SUPPLY_STATUS={status}\n'
                                   f'POWER_SUPPLY_SCOPE={scope}\nPOWER_SUPPLY_MODEL_NAME={model}\n')
        return path

    def test_delivery_retries_without_session(self):
        (self.root / 'ready').unlink()
        self.run_bash('emit disk 0 critical X Disk "96% full" 96 none; id=$(claim); send_event "$id"; true')
        self.assertIsNotNone(self.event('disk'))
        self.assertEqual(self.notifications(), [])
        (self.root / 'ready').touch()
        self.run_bash('id=$(claim); send_event "$id"')
        self.assertIsNone(self.event('disk'))
        self.assertIsNone(self.event('disk', 'active'))
        self.assertEqual(len(self.notifications()), 2)

    def test_failure_does_not_replace_newer_event(self):
        self.run_bash('emit disk 0 critical X Disk old - none; id=$(claim); '
                      'emit disk 0 low X Disk recovered - none; finish "$id" no')
        self.assertEqual(self.event('disk')[6], 'recovered')

    def test_server_acknowledgement_survives_action_timeout(self):
        (self.root / 'after-id-timeout').touch()
        self.run_bash('emit error 1 critical X GPU timeout - log around raw; id=$(claim); send_event "$id"')
        self.assertIsNone(self.event('error'))
        self.assertIsNone(self.event('error', 'active'))
        self.assertIn('-A', self.notifications()[0][3])
        self.assertNotIn('-A', self.notifications()[2][3])

    def test_errors_are_distinct_without_cooldown(self):
        self.run_bash('uptime_s() { echo 10; }; '
                      'emit error 1 normal X GPU timeout - log around raw; '
                      'emit error 1 normal X GPU timeout - log around raw; '
                      'id=$(claim); send_event "$id"; '
                      'id=$(claim); send_event "$id"')
        starts = [row[3] for row in self.notifications() if row[0] == 'start']
        self.assertEqual(len(starts), 2)
        self.assertEqual([args[-1] for args in starts], ['timeout', 'timeout'])
        tags = [[arg for arg in args if 'x-dunst-stack-tag:' in arg][0] for args in starts]
        self.assertNotEqual(tags[0], tags[1])
        self.assertIsNone(self.event('error'))
        self.run_bash('uptime_s() { echo 10; }; emit error 1 normal X GPU timeout - log around raw')
        self.run_bash('uptime_s() { echo 100000; }; id=$(claim); send_event "$id"')
        self.assertIsNone(self.event('error'))
        self.assertEqual(len([r for r in self.notifications() if r[0] == 'start']), 3)
        self.run_bash('uptime_s() { echo 10; }; emit usb 0 low X USB disconnected - none')
        out = self.run_bash('uptime_s() { echo 100000; }; claim; true')
        self.assertEqual(out, '')
        self.assertIsNone(self.event('usb'))

    def test_concurrent_repeats_are_not_lost(self):
        self.run_bash('for n in {1..12}; do emit error 1 normal X GPU timeout - log around raw & done; wait')
        self.assertEqual(len(self.event_files('error')), 12)
        self.run_bash('emit error 1 normal X GPU "Reset started" - log around raw')
        self.assertEqual(len(self.event_files('error')), 13)

    def test_duplicate_kernel_crash_messages_count_once(self):
        self.run_bash('kernel_line "browser[123]: segfault at 0"; '
                      'kernel_line "browser: potentially unexpected fatal signal 11."')
        self.assertEqual(self.event('error.browser.Segmentation fault')[2], '1')

    def test_every_kernel_crash_gets_its_own_alert(self):
        self.run_bash('for pid in {100..111}; do '
                      'kernel_line "browser[$pid]: segfault at 0"; '
                      'kernel_line "browser: browser: potentially unexpected fatal signal 11."; done')
        files = self.event_files('error.browser.Segmentation fault')
        self.assertEqual(len(files), 12)
        self.assertEqual(len({f.name[:48] for f in files}), 12)

    def test_condition_sender_skips_action_waiters(self):
        self.run_bash('emit error 0 critical X Kernel bug - log around raw; '
                      'emit disk 0 critical X Disk full 99 none; '
                      'id=$(claim conditions); send_event "$id"')
        self.assertIsNotNone(self.event('error'))
        self.assertIsNone(self.event('disk'))

    def test_real_df_accepts_both_queries(self):
        (self.bin / "df").unlink()
        self.run_bash("disks")

    def test_disk_escalation_and_recovery(self):
        self.disk()
        self.run_bash('disks')
        self.assertEqual(self.event('df./dev/test')[3], 'normal')
        self.assertIn('/media/My Disk', self.event('df./dev/test')[6])
        self.disk(pct=96)
        self.run_bash('disks')
        self.assertEqual(self.event('df./dev/test')[3], 'critical')
        # Load the saved condition just as a service restart does.
        self.disk(pct=80, avail=20_000_000_000)
        self.run_bash('for f in "$st"/state/*; do mapfile -d "" -t s <"$f"; seen[${s[0]}]=${s[1]}; done; disks')
        self.assertEqual(self.event('df./dev/test')[3], 'low')
        self.assertIn('space available', self.event('df./dev/test')[6])

    def test_disk_absolute_space_inodes_and_small_filesystems(self):
        self.disk(pct=70, avail=400_000_000)
        self.run_bash('disks')
        self.assertEqual(self.event('df./dev/test')[3], 'critical')
        self.disk(pct=101, avail=-1)
        self.run_bash('disks')
        self.assertEqual(self.event('df./dev/test')[7], '100')
        self.assertIn('0B free', self.event('df./dev/test')[6])
        self.disk(pct=70, inode=96)
        self.run_bash('disks')
        self.assertIn('inodes used', self.event('df./dev/test')[6])
        self.disk(pct=20, avail=400_000_000, size=500_000_000)
        self.run_bash('rm -f "$st"/pending/*; disks')
        self.assertIsNone(self.event('df./dev/test'))

    def test_battery_names_levels_and_charging(self):
        self.battery(cap=9)
        self.battery(cap=17, scope='Device', model='Wireless Mouse', name='hid-123')
        self.run_bash('batteries')
        self.assertEqual(self.event('bat.BAT0')[3], 'critical')
        self.assertIn('BAT0', self.event('bat.BAT0')[5])
        self.assertIn('Wireless Mouse', self.event('bat.hid-123')[5])
        self.run_bash('batteries; sed -i s/Discharging/Charging/ "$FIXTURE/power/BAT0/uevent"; batteries')
        self.assertEqual(self.event('bat.BAT0')[6], 'Charging · 9%')

    def test_missing_device_cancels_pending_and_claimed_alerts(self):
        self.battery(cap=9)
        self.run_bash('batteries; id=$(claim); rm -rf "$FIXTURE/power/BAT0"; batteries; finish "$id" no')
        self.assertIsNone(self.event('bat.BAT0'))
        self.assertIsNone(self.event('bat.BAT0', 'active'))
        self.assertIsNone(self.event('bat.BAT0', 'state'))

    def test_reconnected_device_keeps_its_inflight_slot(self):
        self.battery(cap=9)
        self.run_bash('batteries; id=$(claim); '
                      'mv "$FIXTURE/power/BAT0" "$FIXTURE/removed"; batteries; '
                      'mv "$FIXTURE/removed" "$FIXTURE/power/BAT0"; batteries; '
                      'claim; finish "$id" no; true')
        self.assertIsNotNone(self.event('bat.BAT0'))
        self.assertIsNone(self.event('bat.BAT0', 'active'))
        self.assertEqual(len(list((self.state / 'pending').iterdir())), 1)

    def test_application_changes_and_release(self):
        self.run_bash('privacy mic Firefox Microphone X "In use"; '
                      'privacy mic Chromium Microphone X "In use"')
        self.assertEqual(self.event('mic')[6], 'In use · Chromium')
        self.run_bash('privacy cam Firefox Webcam X "Device open"; privacy cam "" Webcam X "Device open"')
        self.assertEqual(self.event('cam')[6], 'Released')
        self.assertEqual(self.run_bash('printf "%s\\n" A B C D | app_names'), 'A, B +2')

    def test_webcam_wording_and_microphone_app_changes(self):
        (self.root / 'pids').write_text(' 123 456')
        (self.root / 'apps').write_text('browser\n')
        (self.root / 'outputs').write_text(' application.name = "Firefox"\n')
        self.run_bash('grep() { return 0; }; mic; '
                      'printf \' application.name = "Chromium"\\n\' >"$FIXTURE/outputs"; mic; webcam')
        self.assertEqual(self.event('mic')[6], 'In use · Chromium')
        self.assertEqual(self.event('cam')[6], 'Device open · browser')

    def test_restart_outcome(self):
        (self.root / 'choice').write_text('restart')
        for fail in (False, True):
            with self.subTest(fail=fail):
                if fail:
                    (self.root / 'restart-fails').touch()
                self.run_bash('emit service.test.service 0 critical X test Failed - service test.service; '
                              'id=$(claim); send_event "$id"')
                self.assertEqual(self.event('service.test.service')[6],
                                 'Restart failed' if fail else 'Restarted')

    def test_gpu_wording_and_bounded_text(self):
        for raw, text in [('i915 GPU HANG: reset required', 'GPU hung'),
                          ('amdgpu ring gfx timeout', 'Job timeout'),
                          ('amdgpu GPU reset begin!', 'Reset started')]:
            self.run_bash(f'kernel_line {shlex.quote(raw)}')
            self.assertEqual(self.event('error.gpu')[6], text)
        self.assertEqual(self.run_bash('short $\'A\\nB\\eC\' 20'), 'A B C')
        self.assertEqual(len(self.run_bash('short "$(printf %200s x)" 120')), 120)

    def test_four_senders_and_restart_recovery(self):
        # main restores an event left in active by the old service.
        self.disk(pct=20, avail=80_000_000_000)
        self.run_bash('for n in {1..9}; do emit "test.$n" 0 normal X Disk alert - none; done; claim >/dev/null')
        code = (f'source {shlex.quote(str(self.script))}\n'
                'kernel() { sleep 100; }; earlyoom() { sleep 100; }; '
                'poll() { sleep 100; }; main')
        proc = subprocess.Popen(['bash', '-c', code], env=dict(self.env, STUB_SLEEP='0.3'),
                                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                                start_new_session=True, text=True)
        try:
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                if len([r for r in self.notifications() if r[0] == 'end']) == 9:
                    break
                time.sleep(0.05)
            else:
                self.fail('senders did not drain the queue')
        finally:
            os.killpg(proc.pid, signal.SIGTERM)
            _, stderr = proc.communicate(timeout=5)
        self.assertEqual(stderr, '')
        active = maximum = 0
        for record in sorted(self.notifications(), key=lambda row: row[2]):
            active += 1 if record[0] == 'start' else -1
            maximum = max(maximum, active)
        self.assertEqual(maximum, 4)
        self.assertEqual(active, 0)
        self.assertEqual(list((self.state / 'pending').iterdir()), [])
        self.assertEqual(list((self.state / 'active').iterdir()), [])


if __name__ == '__main__':
    unittest.main()
