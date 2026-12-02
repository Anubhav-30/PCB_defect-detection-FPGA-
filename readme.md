# PCB.VISION: Automated PCB Defect Detection using FPGA + BNN

A real-time, hardware-accelerated PCB defect inspection system built on a **Sipeed Tang Nano 9K FPGA**, utilizing an **OV7670 camera module** and direct **HDMI output** with zero PC dependency.

---

## 🚀 Live Interactive 3D Simulation & Demo
Explore the interactive 3D hardware rig and real-time FPGA pipeline simulator directly in your browser:
👉 **[View Live 3D Simulation](https://ubiquitous-sfogliatella-6075e0.netlify.app//)**

---

## 📌 Project Overview
Manual PCB inspection is slow, error-prone, and bottlenecks manufacturing throughput. **PCB.VISION** solves this by implementing a hardware-accelerated **Binarized Neural Network (BNN)** directly on an FPGA fabric. It captures high-resolution visual feeds from an OV7670 camera, performs real-time grayscale preprocessing and XNOR-based bitcount inference against a reference layout, and streams real-time visual feedback straight to any standard HDMI display.

---

## 🛠️ Hardware Setup & Architecture

| Component | Specification / Role |
| :--- | :--- |
| **FPGA Board** | Sipeed Tang Nano 9K (Gowin GW1N-1 LVDS/PLL support) |
| **Camera Module** | OV7670 (SCCB configuration, 8-bit parallel pixel stream) |
| **Display Output** | HDMI TMDS direct driver (no host PC required) |
| **Interconnects** | 16-pin jumper bus on custom perforated prototyping board |

### Physical Setup
<p align="center">
  <img src="docs/hardware_setup.jpeg" width="85%" alt="PCB.VISION Labeled Hardware Setup">
</p>
<img src="docs/labeled_pcb.jpeg.jpeg" width="85%" alt="PCB.VISION Labeled Hardware Setup">
</p>

---

## ⚡ FPGA RTL Pipeline (`codes/`)
All Verilog HDL implementation files are organized inside the `codes/` directory:

1. **Camera Capture (`codes/cam_capture.v`)**: Samples the 8-bit parallel pixel stream synchronized with PCLK, VSYNC, and HREF signals from the OV7670 module.
2. **Preprocessing (`codes/cam_disp.v`)**: Converts RGB/YUV data into high-contrast grayscale frames stored in on-chip block RAM (`codes/disp_ram.v`, `codes/rams.v`).
3. **BNN Accelerator (`codes/bnn_xnor.v`)**: Executes hardware-accelerated XNOR and popcount logic to classify regional patches against golden reference templates.
4. **Overlay & HDMI Controller (`codes/hdmi_core.v`, `codes/tmds_encoder.v`)**: Generates real-time bounding boxes and warning overlays, driving TMDS signals over standard HDMI pins (`codes/hdmi_pins.cst`).

---

## 📷 System Test Results & Visual Output

### 1. Normal State (`NORMAL`)
The live grayscale feed streams uninterrupted to the display when the inspected SMD region matches the golden reference layout.
<p align="center">
  <img src="docs/hdmi_normal.jpeg" width="85%" alt="PCB.VISION Labeled Hardware Setup">
</p>

### 2. Defect Flagged State (`DEFECT FLAGGED`)
When a solder bridge, tombstone, or missing component is detected, the FPGA immediately triggers a red screen alert and overlays a **yellow bounding box** over the exact fault coordinate.
<p align="center">
  <img src="docs/hdmi_detect_flagged.jpeg" width="80%" alt="Defect Flagged HDMI Monitor Output">
</p>

---

## 📂 Repository File Structure
```text
├── README.md          # Project documentation
├── docs/              # Visual portfolio assets
│   ├── hardware_setup.jpg
│   ├── hdmi_normal.jpg
│   └── hdmi_defect_flagged.jpg
└── codes/             # FPGA Verilog HDL source & constraint files
    ├── top.v
    ├── cam_capture.v
    ├── bnn_xnor.v
    ├── hdmi_core.v
    └── pins.cst
