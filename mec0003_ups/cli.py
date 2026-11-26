from __future__ import annotations

import argparse
import json
import sys
import time

from . import Bridge, BridgeError, STATUS_BITS, __version__


def format_human(st, info: str | None) -> str:
    lines = []
    if info:
        lines.append(f"Firmware        {info}")
    lines += [
        f"State           {'ONLINE (mains)' if st.online else 'ON BATTERY'}",
        f"Input voltage   {st.input_voltage:.1f} V",
        f"Output voltage  {st.output_voltage:.1f} V",
        f"Load            {st.load_percent} %",
        f"Frequency       {st.frequency_hz:.1f} Hz",
        f"Battery voltage {st.battery_voltage:.1f} V",
        f"Temperature     {st.temperature_c:.1f} °C",
    ]
    active = [label for name, label in STATUS_BITS if st.flags[name]]
    lines.append(f"Flags           {', '.join(active) if active else '-'}")
    return "\n".join(lines)


def format_nut(st, info: str | None) -> str:
    """Key/value output using NUT variable names (like `upsc`)."""
    f = st.flags
    status = ["OL" if st.online else "OB"]
    if f["battery_low"]:
        status.append("LB")
    if f["avr_active"]:
        status.append("BOOST" if st.output_voltage > st.input_voltage else "TRIM")
    if f["ups_failed"]:
        status.append("ALARM")
    if f["self_test"]:
        status.append("CAL")
    if f["shutdown_active"]:
        status.append("FSD")
    kv = {
        "device.mfr": "MEC0003 bridge",
        "ups.firmware": info or "",
        "ups.status": " ".join(status),
        "ups.load": st.load_percent,
        "ups.temperature": st.temperature_c,
        "ups.beeper.status": "enabled" if f["beeper_on"] else "disabled",
        "input.voltage": st.input_voltage,
        "input.voltage.fault": st.input_fault_voltage,
        "input.frequency": st.frequency_hz,
        "output.voltage": st.output_voltage,
        "battery.voltage": st.battery_voltage,
    }
    return "\n".join(f"{k}: {v}" for k, v in kv.items())


def main(argv=None) -> int:
    p = argparse.ArgumentParser(
        prog="mec0003-ups",
        description="Read status from a UPS behind a MEC0003 (USB 0001:0000) bridge.",
    )
    out = p.add_mutually_exclusive_group()
    out.add_argument("--json", action="store_true", help="print JSON")
    out.add_argument("--nut", action="store_true", help="print NUT-style key: value pairs")
    out.add_argument("--raw", action="store_true", help="print the raw Q1/I/F replies")
    p.add_argument("-w", "--watch", type=float, metavar="SEC", help="repeat every SEC seconds")
    p.add_argument("--version", action="version", version=__version__)
    a = p.parse_args(argv)

    try:
        br = Bridge()
        info = br.info() or None
    except BridgeError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2

    while True:
        try:
            if a.raw:
                print(f"Q1: {br.q1()}\nI:  {br.read_string(0x0C)}\nF:  {br.rating()}")
            else:
                st = br.status()
                if a.json:
                    print(json.dumps({"firmware": info, **st.as_dict(), "time": time.time()}))
                elif a.nut:
                    print(format_nut(st, info))
                else:
                    print(format_human(st, info))
        except BridgeError as e:
            print(f"error: {e}", file=sys.stderr)
            if not a.watch:
                return 2
        if not a.watch:
            return 0
        sys.stdout.flush()
        time.sleep(a.watch)
        if not a.json:
            print()


if __name__ == "__main__":
    sys.exit(main())
