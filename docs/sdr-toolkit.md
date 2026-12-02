# SDR toolkit

A software-defined radio kit for the uConsole, sized for a CM4 rather than a
desktop. Pairs with the AIO V2's RTL-SDR (see [aio-v2.md](aio-v2.md)).

```bash
sudo pacman -S --needed rtl_433 multimon-ng inspectrum urh sox viking gqrx \
  gpsd gpsbabel python-pipx python-pyaudio python-pylibiio soapysdr soapyrtlsdr \
  soapyairspy soapyaudio soapybladerf soapyhackrf soapyplutosdr soapyremote \
  soapyuhd hackrf airspy limesuite picocom minicom lrzsz
pipx install meshtastic
pipx install PyGPSClient
```

## What each tool does

| Tool | Purpose |
|---|---|
| `gqrx` | Graphical receiver — waterfall, demodulation, listening |
| **`urh`** | Universal Radio Hacker — reverse-engineer unknown RF protocols to bits |
| `inspectrum` | Visual analysis of captured signal files |
| `rtl_433` | Decode 433 MHz sensors: weather, tyre pressure, doors |
| `multimon-ng` | Decode POCSAG pagers, APRS, DTMF |
| `sox` | Audio piping between tools |
| `viking` / `gpsbabel` | GPS track / GPX viewer and format converter |
| `meshtastic` | LoRa mesh for the board's SX1262 |
| `PyGPSClient` | GPS diagnostics — position, satellites, NMEA |
| `picocom` / `minicom` / `lrzsz` | Serial terminal emulators and X/Y/ZMODEM file transfer |
| SoapySDR + backends | Hardware abstraction for RTL, Airspy, BladeRF, PlutoSDR, HackRF, LimeSDR, UHD, and SoapyRemote |

`urh` is the centrepiece for security work: it demodulates an unknown signal,
shows you the bitstream, and helps you work out the encoding — the job you would
otherwise take to a much bigger machine.

## SDR++ on the CM4

The image builder uses the [aarch64 SDR++ recipe](../scripts/sdr/pkgs/sdrpp-git/PKGBUILD).
It defaults to PortAudio for PipeWire and uses a smaller FFT for the CM4.
The [ARM SDR fixes](aio-sdr-fixes.md#sdr) describe the source build and fixes for
other radio applications.

## Not available for aarch64

No official ARM packages: `chirp`, `fldigi`, `wsjtx`, `js8call`, `gpredict`,
`welle.io`, `csdr`, `dump1090`. Some have AUR recipes that build; none ship a
binary.

## Remember the rails are off at boot

The AIO V2 radios are GPIO-gated. Power the SDR before any tool will see it:

```bash
sudo aiov2_ctl SDR on
rtl_test -t
```
