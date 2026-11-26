# mec0003-ups

Linux support for UPSes that use the **MEC0003** USB bridge (USB ID `0001:0000`),
such as the Energenie 1200VA AVR (EG-UPS / Smart 2000R family), which ships with
Windows-only "UPSmart" software.

Contents:

- a small Python reader (`mec0003-ups`) for status, JSON and NUT-style output
- a NUT setup (`nut/`) that makes the stock `nutdrv_qx` driver work reliably
- a KDE Plasma 6 widget (`plasmoid/`) that visualizes the UPS
- a description of the protocol (below)

Tested with an Energenie 1200VA AVR, bridge firmware string `V3.8`, NUT 2.8.1,
Debian 13.

## Protocol

The bridge enumerates as a low-speed HID device with a Power Device report
descriptor, but that is a facade: HID `GET_REPORT` requests are never answered
and writes to the interrupt OUT endpoint time out.

The real interface is a Megatec ("Q1") serial protocol tunnelled through
standard USB **string descriptor** requests on endpoint 0:

```
bmRequestType 0x80, bRequest 6 (GET_DESCRIPTOR),
wValue 0x0300 | index, wIndex 0x0409, wLength 0x66
```

Each string index stands for one serial command; the bridge returns the UPS's
reply as a UTF-16LE string descriptor.

| index | command | reply / meaning |
|------:|---------|-----------------|
| 0x01 | -       | product string `MEC0003` |
| 0x02 | -       | bridge status text (`UPS No Ack`) |
| 0x03 | `Q1`    | status, e.g. `(229.0 000.0 231.0 009 49.9 27.1 29.0 00001000` |
| 0x0c | `I`     | identification, e.g. `#                           V3.8` |
| 0x0d | `F`     | rating (`#000.0 0.0 00.00 00.0` on this model) |
| 0x04 | `T`     | 10 s battery test |
| 0x05 | `TL`    | battery test until low |
| 0x07 | `Q`     | toggle beeper |
| 0x0b | `C`/`CT`| cancel shutdown / test |
| 0xf3 | `BL`    | battery level; **locks up some bridges, avoid** |

Commands with parameters (`T<n>`, `S<n>`, `S<n>R<m>`) are encoded in the
index and in `wLength`; they are not used or exposed here.

`Q1` fields: input voltage, input fault voltage, output voltage, load %,
frequency, battery voltage, temperature, and 8 status bits (left to right):
on battery, battery low, AVR active, UPS fault, line-interactive type,
self-test, shutdown active, beeper on.

### Pitfalls

- **Use `wLength = 0x66`.** The bridge only refreshes its data from the UPS
  when a string is requested with exactly that length (what the vendor
  software sends). Asking with a larger buffer, as NUT does (510 bytes),
  returns the last cached reply forever, so readings look valid but freeze.
- **Requests must be spaced out.** A new request that arrives while the bridge
  is still exchanging data with the UPS can lock it up; it then fails every
  control transfer (`EIO`, `-71`) until it is physically replugged. Leaving
  ≥0.5 s between requests has been reliable. The Windows software also sends
  one request per timer tick.
- Right after power-up the bridge returns an all-zero `Q1` until it has talked
  to the UPS once; just ask again a few seconds later.
- Do not let generic probing (e.g. `nutdrv_qx` autodetection trying other
  subdrivers, or `usbhid-ups`) touch the device: unknown requests can lock it up.
- The kernel's `usbhid` driver may stay bound; string requests work alongside it.

## Python reader

```sh
pip install .            # needs pyusb
mec0003-ups              # human readable
mec0003-ups --json -w 5  # JSON line every 5 s
mec0003-ups --nut        # NUT variable names
mec0003-ups --raw        # raw Q1 / I / F replies
```

The reader keeps requests ≥0.5 s apart, also across processes (lock file
`/tmp/mec0003-ups.lock`, override with `MEC0003_LOCK`). It only sends read-only
queries. Root, or a udev rule granting access to `0001:0000`, is required;
the NUT package already ships one for its own user. Don't run it while the NUT
driver is running: both would talk to the bridge at the same time.

## NUT

The stock `nutdrv_qx` driver with the `krauler` subdriver speaks this protocol,
but on its own it doesn't work well with this bridge:

- during start-up it sends requests back to back, which can lock the bridge;
- it requests strings with a 510-byte buffer, so the bridge keeps returning
  the same cached `Q1` reply and the values never change.

`nut/mec0003-pace.c` is a tiny `LD_PRELOAD` shim around
`libusb_control_transfer` that fixes both, for the `0001:0000` device only
(other devices pass through untouched): it enforces a minimum gap between
requests (500 ms, `MEC0003_GAP_MS`) and caps string requests at
`wLength = 0x66`. `MEC0003_DEBUG=1` logs each request to stderr.

```sh
cd nut
make && sudo make install          # shim + systemd drop-in
```

Then add the section from `nut/ups.conf.example` to `/etc/nut/ups.conf`, set
`MODE=standalone` in `/etc/nut/nut.conf`, add a `MONITOR` line to
`upsmon.conf` with a matching user in `upsd.users`, and restart NUT:

```sh
sudo systemctl daemon-reload
sudo systemctl restart nut-driver-enumerator nut-server nut-monitor
upsc ups
```

The drop-in goes on the `nut-driver@.service` template because
`nut-driver-enumerator` rewrites the per-instance drop-in directory.

## KDE Plasma widget

`plasmoid/` is a Plasma 6 widget that shows any NUT UPS: battery charge and
load gauges, input/output voltage, frequency, temperature, a voltage history
chart, and a status badge in the panel (green online, orange on battery, red
low battery). It reads data with `upsc`, so it needs no extra permissions.

```sh
kpackagetool6 -t Plasma/Applet -i plasmoid     # install (-u to upgrade)
```

Then right-click the panel or desktop → *Add Widgets…* → **UPS Monitor**.
The settings let you pick the UPS (`ups@localhost` by default), a display
name, the refresh interval, what the panel shows, and the rated power in watts
(to show the estimated load in W).

## License

MIT, see `LICENSE`. This project contains no code from the vendor software; the
protocol was worked out by observing the device and studying how the vendor
application talks to it.
