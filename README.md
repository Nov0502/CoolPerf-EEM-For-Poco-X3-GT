# CoolPerf-EEM-For-Poco-X3-GT

# NovNq CoolPerf + EEM (Poco X3 GT / `chopin`)

Efficiency-first performance module with a built-in **ReSukiSU / KernelSU WebUI** for the **Poco X3 GT (`chopin` — MediaTek Dimensity 1100 / MT6891)**, designed to sustain high FPS in games like Mobile Legends (120fps) and PUBG Mobile (60fps) without letting battery temperatures climb past 50°C.

---

## Features

- **3-Tab HUD WebUI** (Left: **Thermal** | Middle: **Main** | Right: **EEM UV**) with live Battery / CPU / PMIC °C, active CPU/GPU caps, wattage draw, and built-in `i` info popups on every control.
- **Universal Performance Profiles:**
  - **Cool Daily** — Adaptive 60–120Hz, balanced clocks, normal power mode
  - **Cool 60fps** — 60Hz, A78 capped at `1.98 GHz`, GPU capped at `654 MHz` (`550 mV` floor)
  - **Cool 90fps** — 90fps target, A78 capped at `2.20 GHz`, GPU capped at `715 MHz`
  - **Cool 120fps** — 120Hz, A78 capped at `2.20 GHz`, GPU capped at `715 MHz`
  - **Max Burst** — Full `2.60 GHz` / `836 MHz` with 47.5°C emergency failsafe
  - **Custom** — Pick exact A55, A78 Mid, A78 Big, GPU max clocks, and refresh rate
- **Per-App Auto Switcher:** Automatically switches to your chosen profile when launching any configured game and returns to **Cool Daily** on exit.
- **Smart Thermal Guard:**
  - Keeps kernel `PPM_POLICY_THERMAL` and thermal zones **enabled**
  - Smoothly steps down clocks at your chosen Battery Ceiling (default `44.0°C`, adjustable `40.0–46.5°C`) before hitting the `47.5°C` failsafe
  - Optional MIUI heat-popup suppression (`sconfig=10`) while keeping kernel + guard protection active
- **Integrated ThermalMod v4.9 Toggle:**
  - **Runtime switch (No Reboot):** Toggle unthrottled boost behavior live
  - **Vendor Configs switch (Reboot):** Systemlessly mount/unmount `/vendor/etc/thermal*.conf`
- **Integrated EEM Undervolting:**
  - Live `/proc/eem` & `/proc/eemg` voltage offset sliders (`L`, `BL`, `B`, `CCI`, `GPU`, `GPU_HI`)
  - 60-second delayed boot apply toggle for safe stability testing
  - Live `OPP0` PMIC voltage readout to verify hardware voltage changes
- **Persistent GPU Cap Lock:** Locks `/sys/module/ged/parameters/gpu_cust_upbound_freq` and `ged/hal/custom_upbound_gpu_freq` so PowerHAL / FPSGO cannot reset your cap back to `836 MHz`.

---

## Requirements

- **Device:** Poco X3 GT (`chopin`, Android 11)
- **Root:** KernelSU / ReSukiSU (with WebUI support)
- **Kernel:** Kernel exposing `/proc/eem`, `/proc/eemg`, `/proc/ppm`, `/proc/gpufreq`, and `/sys/module/ged` (tested with `4.14.295-NovNq` / `Evergarden`)

---

## Installation

1. Disable or uninstall any standalone `thermal-mod` or `scene_mtk_eem` modules to avoid conflicts.
2. Flash **`CoolPerf_EEM_Chopin_v1.5.zip`** in **ReSukiSU Manager → Modules**.
3. *(Optional)* Flash **`NovNq-11-Resukisu-chopin.img`** to `boot` if you want the cleaned `4.14.295-NovNq` boot image (removes forced min-clock locks and 30s thermal-disable loops from ramdisk).
4. Reboot your phone.
5. Open **ReSukiSU Manager → Modules → WebUI** on **NovNq CoolPerf + EEM (Chopin)**.

---

## Recommended Gaming Setup

- **MLBB 120fps:** Profile `Cool 120fps`, Battery Ceiling `42.5°C–43.5°C`, ThermalMod Runtime `OFF`, Vendor Configs `ON`.
- **PUBGM 60fps:** Profile `Cool 60fps`, Battery Ceiling `43.0°C–44.0°C`.
- **EEM Undervolt:** Start mild (or use your proven offsets), keep **Apply EEM on Boot** `OFF` while testing new lower values, and check **Live PMIC Voltage Proof** to confirm `OPP0` mV drops.

---

## Disclaimer

Undervolting and disabling thermal limits are done at your own risk. Always verify stability before enabling boot-time undervolt, and avoid disabling thermal protections while charging.
