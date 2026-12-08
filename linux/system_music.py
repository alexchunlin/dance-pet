"""Read the active PulseAudio output monitor (also supported by PipeWire-Pulse)."""
from array import array
import math
import os
import subprocess
import time

from gi.repository import GLib


class SystemMusic:
    def __init__(self):
        self.process = None
        self.watch = None
        self.sink = None
        self.next_probe = 0
        self.last_music = -100.0
        self.ignore_until = 0
        self.period = 0.5
        self.envelope = 0
        self.last_onset = -100.0

    def poll(self):
        now = time.monotonic()
        if now >= self.next_probe:
            self.next_probe = now + 2
            result = subprocess.run(["pactl", "get-default-sink"], capture_output=True, text=True)
            sink = result.stdout.strip()
            if self.sink != sink or self.process is None or self.process.poll() is not None:
                self.close()
                if result.returncode == 0 and sink:
                    self.sink = sink
                    self.process = subprocess.Popen(
                        ["parec", "--device", sink + ".monitor", "--format=s16ne", "--channels=1",
                         "--rate=12000", "--latency-msec=40", "--raw"],
                        stdout=subprocess.PIPE)
                    self.watch = GLib.io_add_watch(self.process.stdout.fileno(), GLib.PRIORITY_DEFAULT,
                                                   GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, self.read)
        return now - self.last_music < 0.7

    def read(self, fd, condition):
        data = os.read(fd, 8192)
        if not data:
            self.watch = None
            return False
        samples = array("h")
        samples.frombytes(data[:len(data) // 2 * 2])
        now = time.monotonic()
        if samples and now >= self.ignore_until:
            level = math.sqrt(sum(x*x for x in samples) / len(samples)) / 32768
            if level > 0.002:
                self.last_music = now
                if level > max(0.008, self.envelope * 1.7) and now - self.last_onset > 0.28:
                    interval = now - self.last_onset
                    if interval < 1:
                        self.period = self.period * 0.65 + interval * 0.35
                    self.last_onset = now
            self.envelope = 0.8 * self.envelope + 0.2 * level
        return True

    def playing_thunder(self, now):
        # The 1.2-second bundled sample is audible on the same output monitor.
        # Carry an existing dance across it without letting the effect start a dance.
        if now - self.last_music < 0.7:
            self.last_music = now + 1.3
        self.ignore_until = now + 1.3

    def close(self):
        if self.watch is not None:
            GLib.source_remove(self.watch)
            self.watch = None
        if self.process is not None:
            if self.process.poll() is None:
                self.process.terminate()
            self.process.wait()
            self.process.stdout.close()
            self.process = None
        self.sink = None
        self.last_music = -100.0
