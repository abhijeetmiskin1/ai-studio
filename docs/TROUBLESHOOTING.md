# Troubleshooting

## Backend shows "Offline" or "Worker Idle"
1. Click **Restart** in the bottom status bar (or **Processes & Services -> Restart Studio Backend & Workers**).
2. Run diagnostics via **Processes & Services -> Self-Diagnostics -> Run Check** (and optionally **Export JSON** for redacted logs).
3. Verify ports `127.0.0.1:17802` (Studio API) and `127.0.0.1:17817` (Managed Gateway) are not occupied by another process.

## Model Download Paused, Stalled, or Fails Verification
1. Click **Resume** or **Retry** on the model row in **Downloads**; partial files are preserved.
2. For gated Hugging Face repositories (e.g., Llama), set `HF_TOKEN` in your local `.env` or Keychain.
3. Check free disk space in **Model Intelligence -> Detected Hardware & Local Runtimes**, or select an external SSD via **Destination Folder**.
4. Click **Verify** on any installed model to confirm non-zero files on disk.

## Model Shows "Tight" or "Heavy / Offload"
1. Pick a smaller quantization (e.g., `Q4_K_M` or `MLX 4-bit`) in the **Model Intelligence** Pareto chart.
2. Enable **Model Optimization** in the toolbar model menu to use tiered VRAM/RAM/NVMe offloading, or lower context length in **Chat -> Advanced inference settings**.

## Re-Running First-Run Setup
Open the top-right **Appearance** toolbar menu and click **Run Setup Wizard…** (or toggle Beginner / Advanced mode).
