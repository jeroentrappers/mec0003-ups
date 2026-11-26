"""Read status from UPSes that use the "MEC0003" USB bridge (USB ID 0001:0000).

The bridge pretends to be a HID Power Device, but the HID reports are never
answered. The real data is a Megatec/Voltronic-style ASCII protocol tunnelled
through USB GET_DESCRIPTOR(String) requests: each string index maps to one
serial command, and the returned UTF-16 string is the UPS's reply.
"""

from __future__ import annotations

import fcntl
import os
import struct
import time
from dataclasses import dataclass, asdict

__version__ = "0.1.0"

VENDOR_ID = 0x0001
PRODUCT_ID = 0x0000

LANGID = 0x0409
STRING_LEN = 0x66

# String index -> command. Only read-only queries are listed here.
IDX_PRODUCT = 0x01  # "MEC0003"
IDX_BRIDGE = 0x02   # bridge status text, e.g. "UPS No Ack"
IDX_Q1 = 0x03       # status: voltages, load, frequency, battery, temperature, flags
IDX_INFO = 0x0C     # "I": identification / firmware
IDX_RATING = 0x0D   # "F": rated values

SAFE_INDICES = {IDX_PRODUCT, IDX_BRIDGE, IDX_Q1, IDX_INFO, IDX_RATING}

# Index 0xF3 ("BL", battery level on some models) is known to hang the bridge
# until it is physically replugged. Never send it, nor unknown indices.
FORBIDDEN_INDICES = {0xF3}

STATUS_BITS = (
    # Q1 flag string, left to right (b7 .. b0)
    ("utility_fail", "on battery"),
    ("battery_low", "battery low"),
    ("avr_active", "AVR boost/buck active"),
    ("ups_failed", "UPS fault"),
    ("line_interactive", "line-interactive/standby type"),
    ("self_test", "self-test in progress"),
    ("shutdown_active", "shutdown active"),
    ("beeper_on", "beeper on"),
)


# Each string request makes the bridge run a serial exchange with the UPS.
# A new request arriving while that exchange is still in progress can lock
# the bridge up until it is replugged, so requests are spaced out, also across
# processes (via a small lock file holding the time of the last request).
MIN_INTERVAL = 0.5
LOCK_PATH = os.environ.get("MEC0003_LOCK", "/tmp/mec0003-ups.lock")


class _Spacer:
    def __init__(self, path: str = LOCK_PATH, interval: float = MIN_INTERVAL):
        self.path, self.interval = path, interval

    def __enter__(self):
        old = os.umask(0)
        try:
            self.fd = os.open(self.path, os.O_RDWR | os.O_CREAT, 0o666)
        finally:
            os.umask(old)
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        data = os.pread(self.fd, 8, 0)
        last = struct.unpack("d", data)[0] if len(data) == 8 else 0.0
        wait = last + self.interval - time.time()
        if 0 < wait <= self.interval:
            time.sleep(wait)
        return self

    def __exit__(self, *exc):
        os.pwrite(self.fd, struct.pack("d", time.time()), 0)
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        os.close(self.fd)


class BridgeError(RuntimeError):
    pass


@dataclass
class Status:
    input_voltage: float
    input_fault_voltage: float
    output_voltage: float
    load_percent: int
    frequency_hz: float
    battery_voltage: float
    temperature_c: float
    flags: dict

    @property
    def online(self) -> bool:
        return not self.flags["utility_fail"]

    def as_dict(self) -> dict:
        d = asdict(self)
        d["online"] = self.online
        return d


def parse_q1(reply: str) -> Status:
    """Parse a Q1 reply like '(229.0 000.0 231.0 009 49.9 27.1 29.0 00001000'."""
    s = reply.strip()
    if not s.startswith("("):
        raise ValueError(f"not a Q1 reply: {reply!r}")
    parts = s[1:].split()
    if len(parts) != 8 or len(parts[7]) != 8 or set(parts[7]) - {"0", "1"}:
        raise ValueError(f"malformed Q1 reply: {reply!r}")
    flags = {name: bit == "1" for (name, _), bit in zip(STATUS_BITS, parts[7])}
    return Status(
        input_voltage=float(parts[0]),
        input_fault_voltage=float(parts[1]),
        output_voltage=float(parts[2]),
        load_percent=int(parts[3]),
        frequency_hz=float(parts[4]),
        battery_voltage=float(parts[5]),
        temperature_c=float(parts[6]),
        flags=flags,
    )


def is_empty_q1(reply: str) -> bool:
    """The bridge returns an all-zero Q1 until it has heard from the UPS."""
    return reply.strip().startswith("(000.0 000.0 000.0 000")


class Bridge:
    def __init__(self, timeout_ms: int = 2000):
        import usb.core  # imported lazily so parsing works without pyusb

        self._usb = usb
        self.dev = usb.core.find(idVendor=VENDOR_ID, idProduct=PRODUCT_ID)
        if self.dev is None:
            raise BridgeError("no MEC0003 device (USB 0001:0000) found")
        self.timeout_ms = timeout_ms

    def read_string(self, idx: int) -> str:
        if idx in FORBIDDEN_INDICES or idx not in SAFE_INDICES:
            raise ValueError(f"string index 0x{idx:02x} is not a known safe query")
        try:
            with _Spacer():
                raw = bytes(
                    self.dev.ctrl_transfer(
                        0x80,          # device-to-host, standard, device
                        6,             # GET_DESCRIPTOR
                        0x0300 | idx,  # descriptor type STRING, index
                        LANGID,
                        STRING_LEN,
                        timeout=self.timeout_ms,
                    )
                )
        except self._usb.core.USBError as e:
            raise BridgeError(
                f"USB error reading index 0x{idx:02x}: {e}. If this persists the "
                "bridge has locked up; unplug and replug its USB cable. Make sure no "
                "other driver (e.g. a NUT nutdrv_qx/usbhid-ups instance) is probing it."
            ) from e
        if len(raw) < 2 or raw[1] != 3:
            raise BridgeError(f"unexpected descriptor for index 0x{idx:02x}: {raw.hex()}")
        return raw[2 : raw[0]].decode("utf-16-le", "replace").rstrip("\r")

    def q1(self, retries: int = 5, delay: float = 3.0) -> str:
        reply = self.read_string(IDX_Q1)
        for _ in range(retries):
            if not is_empty_q1(reply):
                break
            time.sleep(delay)
            reply = self.read_string(IDX_Q1)
        return reply

    def status(self) -> Status:
        reply = self.q1()
        if is_empty_q1(reply):
            raise BridgeError("bridge answers but has no data from the UPS yet")
        return parse_q1(reply)

    def info(self) -> str:
        return self.read_string(IDX_INFO).lstrip("#").strip()

    def rating(self) -> str:
        return self.read_string(IDX_RATING)
