# gb4-cam

Working webcam setup for the **Samsung Galaxy Book4 Pro (`940XGK`)** with the OmniVision OV02C10 sensor (`OVTI02C1`) and Intel IPU6 (`8086:7d19`) under Linux.

> **Note:** This driver patch, diagnostics, and configuration set were developed with AI assistance.

## Hardware

- **Machine:** Samsung Galaxy Book4 Pro 14" (`940XGK`)
- **Sensor:** OmniVision OV02C10 (ACPI `OVTI02C1`) with a **26 MHz** external clock (`MCLK`)
- **ISP:** Intel IPU6 (`8086:7d19`) via `libcamera` soft ISP and `v4l2-relayd`

## What This Fixes

1. **26 MHz MCLK support in `ov02c10` (`dkms/` & `patches/ov02c10-26mhz.diff`):**
   The upstream/Ubuntu driver only accepts a 19.2 MHz clock and fails with `-EINVAL: external clock 26000000 is not supported`. The patched DKMS module accepts 26 MHz (2 CSI-2 lanes) and applies the vendor PLL and MIPI timing register sequence so the link frequency remains at the nominal 400 MHz and frame timing stays at 30 fps. No `ipu-bridge` patch is required.

2. **First-frame capture error in `libcamerasrc` (`libcamera-fix/`):**
   When transitioning from standby to streaming, the OV02C10 emits a white dummy frame without a timely frame-end, triggering a CSI-2 `Frame sync error`. `libcamera`'s simple pipeline completes that request without a `SensorTimestamp`, which causes `libcamerasrc` to compute an invalid PTS (~`2^64`) and stall `v4l2-relayd`'s `appsink` (black video). `0001-gstreamer-drop-requests-without-sensor-timestamp.patch` drops requests missing a `SensorTimestamp` and is loaded only for `v4l2-relayd@galaxybook` via `GST_PLUGIN_PATH`.

3. **`v4l2-relayd` & soft-ISP configuration (`config/`):**
   - Rotates the image 180° (sensor is mounted upside down) and outputs `1280x720` YUY2 at 30 fps.
   - Uses an explicit `capsfilter` (fixes `v4l2-relayd` 0.2.0 pipeline parsing).
   - Sets `v4l2sink sync=false` on the loopback output so frames are not dropped as late.
   - Grants `v4l2-relayd@.service` access to `/dev/dma_heap/system` and `/dev/udmabuf`.
   - Provides basic `ov02c10.yaml` soft-ISP tuning (fixed black level and diagonal CCM).

## Repository Layout

- `dkms/` — DKMS package `ov02c10-gb4/1.0` (`Makefile`, `dkms.conf`, patched `ov02c10.c`)
- `patches/ov02c10-26mhz.diff` — Standalone diff against stock `ov02c10.c` (Ubuntu 7.0.0-38 / v7.0.14)
- `libcamera-fix/` — Patch and build script for `libgstlibcamera.so` (Ubuntu `libcamera0.7` `0.7.0-1ubuntu2`)
- `config/` — System config files ready to copy to `/etc/`

## Prerequisites

- Ubuntu 26.04 (with `linux-headers-$(uname -r)`, `dkms`, `build-essential`)
- `libcamera0.7`, `libcamera-tools`, `gstreamer1.0-libcamera`, `v4l2-relayd`, `v4l2loopback-dkms`
- For building `libcamera-fix`: `g++`, `python3`, `curl`, `patch`, `dpkg-dev`

## Installation

### 1. Install the `ov02c10-gb4` DKMS module

```bash
sudo cp -r dkms /usr/src/ov02c10-gb4-1.0
sudo dkms add ov02c10-gb4/1.0
sudo dkms install ov02c10-gb4/1.0
sudo update-initramfs -u
```

### 2. Build and install the patched `libgstlibcamera.so`

This does **not** replace the system `libcamera` package. It builds a local plugin used exclusively by `v4l2-relayd@galaxybook`:

```bash
cd libcamera-fix
./build.sh
sudo mkdir -p /usr/local/lib/gb4cam/gstreamer-1.0
sudo cp build/libgstlibcamera.so /usr/local/lib/gb4cam/gstreamer-1.0/
cd ..
```

> **Note:** `build.sh` checks for Ubuntu `libcamera0.7` version `0.7.0-1ubuntu2`. Update `UBUNTU_VER` and `ORIG_SHA256` (or re-verify the patch) if your distribution updates `libcamera`.

### 3. Install configuration files and enable `v4l2-relayd`

```bash
sudo mkdir -p /etc/v4l2-relayd.d /etc/libcamera/ipa/simple \
  /etc/systemd/system/v4l2-relayd@.service.d \
  /etc/systemd/system/v4l2-relayd@galaxybook.service.d

sudo cp config/v4l2-relayd/galaxybook.conf /etc/v4l2-relayd.d/
sudo cp config/libcamera/ov02c10.yaml /etc/libcamera/ipa/simple/
sudo cp config/modprobe.d/zz-gb4-webcam.conf /etc/modprobe.d/
sudo cp config/systemd/v4l2-relayd@.service.d/libcamera.conf /etc/systemd/system/v4l2-relayd@.service.d/
sudo cp config/systemd/v4l2-relayd@galaxybook.service.d/gst-plugin.conf /etc/systemd/system/v4l2-relayd@galaxybook.service.d/
sudo cp config/systemd/v4l2-relayd@galaxybook.service.d/output-nosync.conf /etc/systemd/system/v4l2-relayd@galaxybook.service.d/

sudo systemctl daemon-reload
sudo systemctl enable --now v4l2-relayd@galaxybook
```

Reboot to ensure the DKMS module and `v4l2loopback` `card_label` option are loaded cleanly.

## Verification

```bash
dkms status ov02c10-gb4/1.0
cam -l
systemctl status v4l2-relayd@galaxybook
```

> **Fn+F10 camera privacy lock:** When the hardware camera block is enabled, the sensor still streams normally but outputs all-white raw frames (pixel value `1023`). Press `Fn+F10` to disable it if you see a solid white image.

## Uninstall / Rollback

```bash
sudo systemctl disable --now v4l2-relayd@galaxybook
sudo rm -f /etc/v4l2-relayd.d/galaxybook.conf \
  /etc/libcamera/ipa/simple/ov02c10.yaml \
  /etc/modprobe.d/zz-gb4-webcam.conf \
  /etc/systemd/system/v4l2-relayd@.service.d/libcamera.conf \
  /etc/systemd/system/v4l2-relayd@galaxybook.service.d/gst-plugin.conf \
  /etc/systemd/system/v4l2-relayd@galaxybook.service.d/output-nosync.conf
sudo rm -rf /usr/local/lib/gb4cam
sudo systemctl daemon-reload

sudo dkms remove ov02c10-gb4/1.0 --all
sudo rm -rf /usr/src/ov02c10-gb4-1.0
sudo update-initramfs -u
```

## License

GPL-2.0-only (see [LICENSE](LICENSE)).
