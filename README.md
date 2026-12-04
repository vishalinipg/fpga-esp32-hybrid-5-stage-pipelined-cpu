<div align="center">

# FPGA-ESP32 Hybrid 5-Stage Pipelined CPU with Real-Time Web Performance Monitor

**Hardware–software co-design combining Verilog performance counters and pipeline cycle modeling on a Sipeed Tang Nano 20K FPGA with an ESP32 Wi-Fi telemetry bridge and live Chart.js dashboard.**

[![FPGA](https://img.shields.io/badge/FPGA-Tang%20Nano%2020K%20(GW2AR--18)-0ea5e9?style=for-the-badge)](fpga/)
[![HDL](https://img.shields.io/badge/HDL-Verilog-22d3ee?style=for-the-badge)](fpga/)
[![Firmware](https://img.shields.io/badge/Firmware-ESP32%20Arduino%20C%2B%2B-10b981?style=for-the-badge)](esp32/)
[![Frontend](https://img.shields.io/badge/Frontend-HTML%20%7C%20CSS%20%7C%20JS%20%7C%20Chart.js-3b82f6?style=for-the-badge)](frontend/)

[Why It Matters](#why-it-matters) • [Features](#key-features) • [Demo](#live-demo--hardware) • [Architecture](#system-architecture) • [Results](#results--benchmark-metrics) • [Validation](#validation--testing) • [Setup](#getting-started) • [Limitations](#limitations)

</div>

---

## Why It Matters

Embedded systems in **IoT, medical monitoring, edge computing, and multi-domain sensor data processing** rely on pipelined processors for higher throughput—yet observing hardware metrics such as **CPI**, **pipeline stalls**, and **branch mispredictions** on FPGA platforms in real time is difficult without external logic analyzers.

| Challenge | Solution | Engineering Outcome |
| --- | --- | --- |
| Hardware CPU metrics are hard to inspect interactively during execution. | Synthesizable Verilog counters sample instruction and branch events at `27 MHz` and stream binary telemetry over UART. | **1 Hz live visibility** into instruction counts, branch counts, mispredictions, and CPI. |
| Low-cost FPGA boards lack built-in Wi-Fi and HTTP stacks. | An ESP32 parses incoming UART frames, buffers 30 samples, and serves JSON over a standalone Wi-Fi SoftAP (`192.168.4.1`). | **Portable, router-free demos** accessible from any Chrome/Edge browser. |
| Single-cycle vs. pipelined trade-offs are often taught purely on paper. | The monitor tracks both cycle models in hardware alongside an interactive comparison dashboard. | Visualizes throughput, hazard penalties, and branch behavior in real time. |

---

## Key Features

- **Hardware Performance Counters (Verilog):** 32-bit counters for clock cycles, valid instructions, branch instructions, and branch mispredictions running on the Tang Nano 20K (`27 MHz`).
- **Single-Cycle & 5-Stage Pipeline Modeling:** Computes single-cycle (`instr_counter`) and 5-stage pipelined (`instr_counter + 4`) cycle totals plus hardware Q16.16 fixed-point `CPI` and `Misprediction Rate`.
- **Framed UART Telemetry (`115200` baud):** Parameterizable `8N1` UART transmitter emitting a `27`-byte binary packet (`0xAA 0x55` sync header to `0xFF` footer) every `1` second.
- **ESP32 Wi-Fi SoftAP & REST API:** Hosts the `FPGA_MONITOR` access point and serves CORS-enabled `/metrics` JSON (with a 30-sample rolling history) and `/cmd` endpoints.
- **Interactive Web Dashboard:** Dark-themed UI with KPI cards, CPU mode toggle (`5-Stage Pipelined` / `Single-Cycle`), scenario & speed controls, comparison table, and live `Chart.js` line graphs.

---

## Live Demo & Hardware

### Web Dashboard — Initial State & Controls

![Dashboard Overview](assets/screenshots/01_dashboard_overview.png)

> Mode toggle (`5-Stage Pipelined` / `Single-Cycle`), simulation speed slider, workload scenario pills, and initial KPI cards (`1.250` CPI, `0` instructions).

### Web Dashboard — Live Telemetry & Charts

![Live Full Dashboard](assets/screenshots/02_dashboard_live_full.jpg)

> Live capture from the Web Serial dashboard variant displaying KPI cards (`1.114` CPI, `36,670` mispredictions, `10,39,185` instructions), Single-Cycle vs. 5-Stage comparison table, and rolling `Chart.js` plots.

### Hardware Prototype — Tang Nano 20K + ESP32

<p align="center">
  <img src="assets/hardware/setup_hardware_powered.jpg" alt="Powered Hardware Setup" width="520" />
</p>

> Sipeed Tang Nano 20K (`GW2AR-18`) wired over UART to the ESP32 dev board with the Pin `15` heartbeat LED active.

---

## System Architecture

<div align="center">

![System Architecture and 5-Stage Pipelined CPU Diagram](assets/hardware/system_architecture_diagram.jpg)

</div>

> **Architectural Scope Note:** The diagram above illustrates the target 5-stage pipeline (`IF → ID → EX → MEM → WB`) monitoring architecture. In the current RTL (`fpga/top.v`), the monitor is driven by a synthetic counter-based instruction/branch stimulus generator rather than an integrated 5-stage CPU datapath; see [Limitations](#limitations) for details.

### Module Breakdown

| Layer | File | Responsibility |
| --- | --- | --- |
| **FPGA Top & Stimulus** | [`fpga/top.v`](fpga/top.v) | Drives the Pin `15` heartbeat LED (`blink_counter[21]`) and generates deterministic test signals (`test_instr_valid`, `test_is_branch`, `test_branch_taken`, `test_branch_predicted`, `mode`). |
| **Telemetry & Cycle Model** | [`fpga/performance_monitor_esp.v`](fpga/performance_monitor_esp.v) | Maintains 32-bit `cycle_counter`, `instr_counter`, `branch_counter`, and `mispred_counter`; computes Q16.16 `current_cpi` and `current_mispred_rate`; frames `27`-byte packets every `27,000,000` cycles. |
| **Serial PHY** | [`fpga/uart_tx.v`](fpga/uart_tx.v) | Parameterizable `IDLE / START / DATA / STOP` UART transmitter (`BIT_RATE = 115200`, `CLK_HZ = 27000000`, `234` clock cycles/bit). |
| **Pin Constraints** | [`fpga/tang_nano_20k.cst`](fpga/tang_nano_20k.cst) | Assigns `sys_clk` (Pin 4), `sys_rst_n` (Pin 88), `uart_tx_esp` (Pin 27), and `led` (Pin 15) using `LVCMOS33`. |
| **ESP32 Bridge** | [`esp32/Esp32_UART_Receive.cpp`](esp32/Esp32_UART_Receive.cpp) | Reads UART2 frames on `GPIO 16`, converts Q16.16 values to `float`, stores 30-sample history arrays, hosts SoftAP `FPGA_MONITOR`, and serves HTTP JSON endpoints. |
| **Web Dashboard** | [`frontend/index.html`](frontend/index.html), [`dashboard_script.js`](frontend/dashboard_script.js), [`dashboard_styles.css`](frontend/dashboard_styles.css) | Polls `http://192.168.4.1/metrics` every `1000 ms`, dispatches `/cmd?set=...` requests, and renders KPI cards, comparison tables, and `Chart.js` graphs. |

---

## Implementation Workflow

1. **Telemetry & Pipeline Model:** Defined the monitored processor signals (`instr_valid`, `is_branch`, `branch_taken`, `branch_predicted`, `mode`) and cycle-accounting rules (`IF → ID → EX → MEM → WB`).
2. **Verilog Monitor & UART TX:** Implemented hardware performance counters (`cycle_count`, `instr_count`, `CPI`, branch mispredictions), Q16.16 fixed-point dividers, and a `115200`-baud UART packetizer (`uart_tx.v`) for the Tang Nano 20K (`27 MHz` clock).
3. **Stimulus Wrapper & Pin Mapping:** Created `top.v` with an onboard LED heartbeat and counter-driven test patterns mapped in `tang_nano_20k.cst`.
4. **UART-to-ESP32 Bridge:** Built Arduino C++ firmware (`Esp32_UART_Receive.cpp`) to parse incoming UART2 frames, maintain `30`-sample rolling history buffers, and serve `/metrics` over a Wi-Fi SoftAP.
5. **Real-Time Web Visualization:** Developed the HTML/CSS/JS + `Chart.js` dashboard to poll live metrics and visualize CPI trends, branch misprediction rates, and Single-Cycle vs. Pipelined comparisons.

---

## Key Engineering Decisions

1. **Hardware Q16.16 Fixed-Point Math Instead of a Soft FPU**
   - **Decision:** Compute `CPI` and `Misprediction Rate` in Verilog using `(numerator << 16) / denominator`.
   - **Trade-off:** Avoids floating-point IP overhead on the `GW2AR-18` FPGA while preserving `1 / 65536` (`~0.000015`) resolution, decoded on the ESP32 via bit-shift and mask.

2. **Fixed-Length Binary UART Framing on FPGA, JSON on ESP32**
   - **Decision:** Transmit a `27`-byte binary frame (`0xAA 0x55` header, big-endian 32-bit fields, `0xFF` footer) over `115200` baud UART (`27 × 10 / 115200 = 2.344 ms` wire time) instead of ASCII JSON formatting in RTL.
   - **Trade-off:** Keeps FPGA state-machine logic compact and deterministic while offloading string serialization, Wi-Fi, and HTTP/CORS serving to the dual-core ESP32.

3. **Decoupled Monitor Interface (`instr_valid`, `is_branch`, `branch_taken`, `branch_predicted`)**
   - **Decision:** Expose clean tap-style inputs on `performance_monitor_esp` so it can monitor either synthetic test vectors (`top.v`) or an attached RISC CPU pipeline without changing the UART or dashboard stack.

---

## Results & Benchmark Metrics

The dashboard captures and project documentation report the following comparison figures across test runs (e.g., `high mispredict` workload shown in [02_dashboard_live_full.jpg](assets/screenshots/02_dashboard_live_full.jpg)):

| Metric | Single-Cycle Model | 5-Stage Pipeline Model | Source / Basis |
| --- | :---: | :---: | --- |
| **Max Clock Frequency** | `25 MHz` *(reported target)* | `80 MHz` *(reported target)* | Project benchmark table *(onboard RTL clock is `27 MHz`)* |
| **Typical / Captured CPI** | `1.0` (ideal) | `1.15 – 1.19` (`1.114` / `1.124` in live capture) | Benchmark table & dashboard capture |
| **Branch Misprediction Rate** | `~17%` (`17.39%`–`17.65%` in capture) | `~17%` (`17.39%`–`17.65%` in capture) | Dashboard `high mispredict` capture |
| **Speedup** | `~1x` (average) | Higher with longer programs (`1.00x` in sample) | Benchmark & dashboard comparison table |

> **Key Insight:** Pipelining improves instruction throughput and supports higher target operating frequencies (`80 MHz` vs. `25 MHz`), while pipeline hazards and branch mispredictions slightly increase CPI (`1.15–1.19` vs. `1.0` ideal). *(Note: `25 MHz` and `80 MHz` are project benchmark targets rather than exported Gowin `.rpt` timing reports.)*

---

## Validation & Testing

| Component | Current Verification Status | Evidence / Notes |
| --- | --- | --- |
| **Hardware Assembly & Power** | Physically assembled & powered | Shown in [setup_hardware_powered.jpg](assets/hardware/setup_hardware_powered.jpg) (Tang Nano 20K + ESP32 on breadboard, heartbeat LED lit). |
| **Web Dashboard UI** | Visually verified in browser | Screenshots in [01_dashboard_overview.png](assets/screenshots/01_dashboard_overview.png) and [02_dashboard_live_full.jpg](assets/screenshots/02_dashboard_live_full.jpg) confirm layout, table rendering, and `Chart.js` plots. |
| **Verilog Simulation / Timing** | Not yet automated in repo | No RTL testbench (`*_tb.v`) or Gowin synthesis/timing report is currently committed. |
| **End-to-End ESP32 Firmware** | Needs alignment before build | See pre-flash fixes in [Getting Started](#getting-started) (`FPGA_TX_PIN` definition, `27`-byte frame length, and `/metrics` JSON schema). |

---

## Hardware & Pinout

| Signal | Tang Nano 20K Pin | ESP32 Pin | I/O Spec | Purpose |
| --- | :---: | :---: | --- | --- |
| `sys_clk` | `4` | — | `LVCMOS33`, Pull-Up | `27 MHz` onboard oscillator |
| `sys_rst_n` | `88` | — | `LVCMOS33`, Pull-Up | Active-low hardware reset |
| `led` | `15` | — | `LVCMOS33`, 8 mA | Heartbeat LED (`blink_counter[21]`) |
| `uart_tx_esp` | `27` | `GPIO 16` (`RX2`) | `LVCMOS33`, Pull-Up, 8 mA | FPGA UART TX → ESP32 UART2 RX (`115200` baud) |
| *(Unused UART2 TX arg)* | — | `GPIO 17` (`TX2`) | — | Unwired; only referenced as `FPGA_TX_PIN` in `FPGASerial.begin(...)` |
| `GND` | `GND` | `GND` | Common | Shared 3.3V logic ground reference |

<details>
<summary><strong>Tang Nano 20K Hardware Overview & GPIO Pinout</strong></summary>

| Component Overview | Full GPIO Pinout |
| :---: | :---: |
| ![Overview](assets/hardware/tang_nano_20k_overview.png) | ![Pinout](assets/hardware/tang_nano_20k_pinout.png) |

</details>

---

## Protocol & API Specification

### UART Binary Packet (`fpga/performance_monitor_esp.v`)

Emitted once every `UPDATE_INTERVAL` (`27,000,000` cycles ≈ `1 s`) at `115200` baud, `8N1` (`27` bytes = `2.344 ms` wire time):

| Offset | Size | Field | Type / Notes |
| :---: | :---: | --- | --- |
| `0..1` | 2 B | Sync Header | `0xAA`, `0x55` |
| `2..5` | 4 B | `current_cpi` | Big-endian Q16.16 fixed-point |
| `6..9` | 4 B | `mispred_counter` | Big-endian `uint32` |
| `10..13` | 4 B | `instr_counter` | Big-endian `uint32` |
| `14..17` | 4 B | `branch_counter` | Big-endian `uint32` |
| `18..21` | 4 B | `current_mispred_rate` | Big-endian Q16.16 fixed-point |
| `22..23` | 2 B | `sing_cycle_counter[31:16]` | Upper 16 bits (single-cycle count) |
| `24..25` | 2 B | `pipe_cycle_counter[31:16]` | Upper 16 bits (pipelined cycle count) |
| `26` | 1 B | Footer | `0xFF` |

### ESP32 HTTP Endpoints (`http://192.168.4.1`)

All routes include `Access-Control-Allow-Origin: *`:

- `GET /` — Plain-text health check (`ESP32 FPGA Performance Monitor`).
- `GET /metrics` — JSON telemetry + 30-sample `history` arrays.
- `GET /cmd?set=<action>` — Dashboard control endpoint (`start`, `pause`, `reset`, `speed:<200..3000>`, `scenario:<name>`). Currently acknowledges with `200 OK`.

<details>
<summary><strong>JSON Response Example (<code>GET /metrics</code> — <code>history</code> arrays abbreviated from 30 elements)</strong></summary>

```json
{
  "cpi": 1.124,
  "branchMispredictions": 41005,
  "totalInstructions": 1179470,
  "totalBranchInstructions": 235800,
  "mispredictionRate": 0.1739,
  "history": {
    "cpi": [1.114, 1.120, 1.124],
    "mispredictionRate": [0.1765, 0.1740, 0.1739]
  }
}
```

</details>

---

## Getting Started

### Prerequisites
- **Gowin EDA** (targeting Tang Nano 20K `GW2AR-LV18QN88C8/I7`)
- **Arduino IDE** or **PlatformIO** with ESP32 board support + `ArduinoJson`, `WiFi`, `WebServer`
- **Modern Browser** (Chrome / Edge)

### 1. Flash the FPGA
Add [`fpga/top.v`](fpga/top.v), [`fpga/performance_monitor_esp.v`](fpga/performance_monitor_esp.v), [`fpga/uart_tx.v`](fpga/uart_tx.v), and [`fpga/tang_nano_20k.cst`](fpga/tang_nano_20k.cst) to a Gowin EDA project, synthesize, place & route, and flash the bitstream. Verify the Pin `15` heartbeat LED blinks.

### 2. Align & Flash the ESP32
Before compiling [`esp32/Esp32_UART_Receive.cpp`](esp32/Esp32_UART_Receive.cpp):
1. Add `#define FPGA_TX_PIN 17` (the unused UART2 TX pin passed to `FPGASerial.begin(FPGA_BAUD, SERIAL_8N1, FPGA_RX_PIN, FPGA_TX_PIN)` alongside `#define FPGA_RX_PIN 16`).
2. Update `receiveFPGAData()` to read **27 bytes** (`packet[26] == 0xFF`) so it matches the 27-byte frame emitted by `fpga/performance_monitor_esp.v`.
3. Align `/metrics` JSON output with [`frontend/dashboard_script.js`](frontend/dashboard_script.js) (`PipelinedCPU`, `SingleCycleCPU`, `speedupFactor`, `history.singleCpi`, `history.singleMispredictionRate`) if driving the comparison table directly from live ESP32 responses.

Wire **Pin 27** (FPGA) → **GPIO 16** (ESP32) + common **GND**, flash, and verify `AP IP address: 192.168.4.1` in Serial Monitor (`115200` baud).

### 3. Open the Live Dashboard
Connect to Wi-Fi SSID **`FPGA_MONITOR`** (password `12345678`) and open [`frontend/index.html`](frontend/index.html).

---

## Repository Layout

```text
.
├── fpga/          # Verilog RTL (top, performance_monitor_esp, uart_tx) & .cst constraints
├── esp32/         # ESP32 UART2 telemetry parser & SoftAP HTTP JSON server
├── frontend/      # Responsive dark-mode dashboard (HTML, CSS, Chart.js client)
├── assets/        # Hardware setup photo, architecture diagram, pinout & UI screenshots
├── .gitignore
└── README.md
```

---

## Limitations

- **Performance Monitor vs. Full CPU Datapath:** `fpga/top.v` currently generates synthetic instruction/branch stimulus into `performance_monitor_esp.v`; a full synthesizable 5-stage RISC CPU datapath (with IF/ID/EX/MEM/WB pipeline registers, ALU, memory, and hazard unit) is not yet integrated in `fpga/`.
- **UART Frame & Sketch Mismatch:** `fpga/performance_monitor_esp.v` sends `27` bytes, whereas `esp32/Esp32_UART_Receive.cpp` currently parses `23` bytes and omits `#define FPGA_TX_PIN`.
- **Dashboard Schema, Missing Status Element & Unidirectional `/cmd`:** `esp32/Esp32_UART_Receive.cpp` returns flat JSON metrics and a stub `OK` for `/cmd`, whereas `frontend/dashboard_script.js` expects nested `PipelinedCPU` / `SingleCycleCPU` objects, sends speed/scenario commands not yet forwarded to the FPGA, and references `id="status-text"` which is missing from `frontend/index.html`.
- **Polling Latency:** The frontend polls `/metrics` at a fixed `1000 ms` HTTP interval rather than pushing updates over WebSockets.

---

## Roadmap

- [ ] **Integrate a Synthesizable 5-Stage CPU Core:** Connect `performance_monitor_esp` to real IF/ID/EX/MEM/WB hazard and branch-resolution signals.
- [ ] **Sync ESP32 Firmware & Dashboard Schema:** Fix `FPGA_TX_PIN`, update the UART parser to `27` bytes, and emit `PipelinedCPU` / `SingleCycleCPU` JSON objects.
- [ ] **Add Verification Suite & Timing Reports:** Commit Verilog simulation testbenches (`*_tb.v`) and Gowin EDA synthesis/timing reports.
- [ ] **Bi-Directional `/cmd` Control & OLED Display:** Forward mode/scenario commands to the FPGA and add optional local **SSD1306 (128×64)** I²C OLED output.
