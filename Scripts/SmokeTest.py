"""Verify the packaged adapter against its silent Now Playing test client."""
import json
import os
from pathlib import Path
import select
import subprocess
import time

contents = Path("build/MacTwix.app/Contents").resolve()
client = Path(".build/media-remote/MediaRemoteAdapterTestClient").resolve()
stream = subprocess.Popen(
    ["/usr/bin/perl", contents / "Resources/mediaremote-adapter.pl",
     contents / "Frameworks/MediaRemoteAdapter.framework",
     "stream", "--no-diff", "--no-artwork", "--allow-missing-title"],
    stdout=subprocess.PIPE, bufsize=0, env={**os.environ, "ADAPTER_TEST_MODE": "1"}
)


def snapshot(timeout=5):
    if not select.select([stream.stdout], [], [], timeout)[0]:
        raise TimeoutError("No Now Playing update")
    event = json.loads(stream.stdout.readline())
    assert event["type"] == "data" and event["diff"] is False
    return event["payload"]


def wait_for(pid, playing=None):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        current = snapshot(max(0, deadline - time.monotonic()))
        if current.get("processIdentifier") == pid and current.get("playing") == playing:
            return
    raise TimeoutError("Session did not change")


try:
    if snapshot():
        raise SystemExit("Close the active media session before testing.")
    with subprocess.Popen([client], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as player:
        try:
            wait_for(player.pid, True)
            print("Test session detected")
            for command, state in [(b"pause", False), (b"resume", True)]:
                player.stdin.write(command + b"\n")
                player.stdin.flush()
                wait_for(player.pid, state)
                print(command.decode(), "OK")
        finally:
            player.communicate(b"cleanup\n", timeout=5)
    wait_for(None)
    print("Key free again")
finally:
    stream.terminate()
    stream.wait(timeout=5)
