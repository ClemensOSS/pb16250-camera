#!/usr/bin/env python3
"""Run against the user's PipeWire session with a synthetic camera only."""
import json
from pathlib import Path
import signal
import subprocess
import tempfile
import time


def nodes():
    objects = json.loads(subprocess.check_output(["pw-dump"]))
    return [
        obj for obj in objects
        if obj.get("type") == "PipeWire:Interface:Node"
        and obj.get("info", {}).get("props", {}).get("node.name") == "dell-ipu6-camera"
    ]


if nodes():
    raise SystemExit("Stop the existing dell-ipu6-camera publisher before testing.")
log_file = tempfile.TemporaryFile(mode="w+", dir=Path(__file__).resolve().parents[2])
provider = subprocess.Popen(
    [str(Path(__file__).resolve().with_name("camera-provider")), "--test-pattern"],
    stderr=log_file, text=True,
)
passed = False
try:
    time.sleep(2)
    assert provider.poll() is None, "provider exited before a consumer connected"
    assert len(nodes()) == 1, "idle camera was not advertised"
    for cycle in range(3):
        consumer = subprocess.Popen(
            ["gst-launch-1.0", "-q", "pipewiresrc", "target-object=dell-ipu6-camera",
             "num-buffers=30", "!",
             "video/x-raw,format=YUY2,width=1920,height=1080,framerate=30/1",
             "!", "fakesink", "sync=false"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        try:
            _, error = consumer.communicate(timeout=20)
        except subprocess.TimeoutExpired:
            consumer.kill()
            _, error = consumer.communicate()
            raise RuntimeError(f"Consumer timed out: {error}") from None
        assert consumer.returncode == 0, error
        time.sleep(2)
        assert provider.poll() is None, "provider exited after consumer disconnect"
        assert len(nodes()) == 1, "idle camera disappeared after consumer disconnect"
        print(f"Cycle {cycle + 1}: received 30 frames, camera stays discoverable", flush=True)
    # An overlapping consumer must not release capture when the first exits.
    arguments = [
        "gst-launch-1.0", "-q", "pipewiresrc", "target-object=dell-ipu6-camera",
        "!", "video/x-raw,format=YUY2,width=1920,height=1080,framerate=30/1",
        "!", "fakesink", "sync=false",
    ]
    consumers = []
    try:
        for _ in range(2):
            consumers.append(subprocess.Popen(
                arguments, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True
            ))
            time.sleep(1)
        assert all(c.poll() is None for c in consumers), "overlapping consumer failed"
        consumers[0].send_signal(signal.SIGINT)
        consumers[0].communicate(timeout=10)
        time.sleep(1)
        log_file.flush()
        log_file.seek(0)
        live_log = log_file.read()
        assert live_log.count("Consumer active: starting camera capture") == 4
        assert live_log.count("No active consumers: releasing camera capture") == 3
        assert consumers[1].poll() is None
    finally:
        for consumer in consumers:
            if consumer.poll() is None:
                consumer.send_signal(signal.SIGINT)
                try:
                    consumer.communicate(timeout=10)
                except subprocess.TimeoutExpired:
                    consumer.kill()
                    consumer.communicate()
    time.sleep(2)
    assert len(nodes()) == 1
    print("Overlapping consumers share capture until both disconnect", flush=True)
    passed = True
finally:
    if provider.poll() is None:
        provider.send_signal(signal.SIGTERM)
    try:
        provider.wait(timeout=15)
    except subprocess.TimeoutExpired:
        provider.kill()
        provider.wait()
        raise RuntimeError("Provider shutdown timed out") from None
    log_file.seek(0)
    log = log_file.read()
    log_file.close()
    print(log)
    if passed:
        assert provider.returncode == 0
        assert log.count("Consumer active: starting camera capture") == 4
        assert log.count("No active consumers: releasing camera capture") == 4
