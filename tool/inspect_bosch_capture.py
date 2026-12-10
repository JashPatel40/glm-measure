"""Print ATT traffic on the Bosch characteristic identified by its observed heartbeat."""
import argparse
import struct
import zipfile
from pathlib import Path


def records(data):
    if data[:16] != b"btsnoop\0" + struct.pack(">II", 1, 1002):
        raise ValueError("Expected an Android Bluetooth HCI UART btsnoop log")
    pos = 16
    while pos < len(data):
        _, size, _, _, timestamp = struct.unpack_from(">IIIIQ", data, pos)
        pos += 24
        frame = data[pos:pos + size]
        pos += size
        if len(frame) != size:
            raise ValueError("Truncated Bluetooth capture")
        if len(frame) < 12 or frame[0] != 2:
            continue
        link, acl_size, length, channel = struct.unpack_from("<HHHH", frame, 1)
        if channel != 4 or length + 4 != acl_size or length + 9 != len(frame):
            continue
        op = frame[9]
        if op in (0x12, 0x52, 0x1b, 0x1d):
            yield timestamp, link & 0xfff, int.from_bytes(frame[10:12], 'little'), op, frame[12:]


def inspect(path):
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as archive:
            matches = [p for p in archive.namelist() if p.endswith('/btsnoop_hci.log')]
            if len(matches) != 1:
                raise ValueError("Expected one current btsnoop_hci.log in the report. Check that full Bluetooth HCI logging was enabled before the test.")
            data = archive.read(matches[0])
    else:
        data = path.read_bytes()
    heartbeat = bytes.fromhex('c0 11 00 3a')
    channels = {(link, handle) for _, link, handle, op, payload in records(data)
                if op == 0x1d and payload == heartbeat}
    if len(channels) != 1:
        raise ValueError("Could not isolate one Bosch heartbeat channel. Capture one fresh session.")
    start = None
    for timestamp, link, handle, op, payload in records(data):
        if (link, handle) not in channels:
            continue
        if start is None:
            start = timestamp
        direction = 'TX' if op in (0x12, 0x52) else 'RX'
        print(f'{(timestamp-start)/1e6:8.3f}s {direction} {payload.hex(" ")}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('capture', type=Path)
    args = parser.parse_args()
    try:
        inspect(args.capture)
    except (OSError, ValueError, struct.error, zipfile.BadZipFile) as exc:
        parser.exit(1, f'{exc}\n')
