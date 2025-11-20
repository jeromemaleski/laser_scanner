# Laser Scanner

Small toolkit for running three Raspberry Pi cameras that capture a laser line, pull the images back to the host machine, and stitch/inspect the result in notebooks.

## Repository layout
- `scanner_script.sh`, `scanner_script.zsh` – interactive runners that start/stop the capture program on each Pi, copy images off the RAM disks, and organize them locally.
- `scanner_data.ipynb` – notebook for stitching/visualizing captured frames.
- `archive/` – older notebooks and C++ capture utilities kept for reference.
- `pyproject.toml`, `uv.lock` – Python dependencies for the stitching/analysis side.

## Prerequisites
- 3 Raspberry Pis reachable over SSH (passwordless keys recommended).
- On each Pi: the `cpp_save` capture binary available at the path set in `CPP_SAVE_SCRIPT_PATH` (default `~/cpp_save`) and a RAM disk mounted at `RAMDISK_PATH_ON_PI` (default `/mnt/ramdisk`).
- Host machine: Python ≥3.13 with the scientific stack (`matplotlib`, `mplcursors`, `numpy`, `opencv-python`, `scipy`, `ipykernel`).

### Install with uv (recommended)
The repo already ships with `uv.lock`; use uv to reproduce the environment:
```bash
curl -LsSf https://astral.sh/uv/install.sh | sh      # one-time installer (or use your package manager)
uv sync --dev                                       # create .venv and install main+dev deps
```
Run commands inside the environment with `uv run …`, e.g. `uv run python -V`.

To launch notebooks without adding Jupyter to the lock, use the transient runner:
```bash
uvx jupyterlab
```
It downloads and runs `jupyterlab` in an isolated environment while still seeing the project’s `.venv`.

### Quick install with pip
```bash
pip install matplotlib mplcursors numpy opencv-python scipy ipykernel
```

## Running a capture
1) Edit `scanner_script.sh` (or `.zsh`) to set `PI_HOSTS`, `PI_USER`, `CPP_SAVE_SCRIPT_PATH`, and `RAMDISK_PATH_ON_PI` for your network.  
2) Make it executable if needed: `chmod +x scanner_script.sh`.  
3) Run: `bash scanner_script.sh` (or `zsh scanner_script.zsh`).  
4) When prompted, enter an experiment name (creates `./<experiment>/`) and an append label for each measurement. Press **Enter** when you want to stop capturing.  
5) The script stops `cpp_save` on each Pi, copies RAM-disk contents into `./<experiment>/<experiment>_<append>/<pi_host>/`, then clears the RAM disks so you can immediately run the next scan.

## Inspecting and stitching data
Launch Jupyter in this folder and open `scanner_data.ipynb`. Point the notebook to the experiment directory produced above to stitch and visualize the laser-line images. Additional archived notebooks in `archive/` show earlier experiments and image-processing trials.

## Tips
- Ensure SSH keys are loaded so the script can start/stop `cpp_save` without repeated password prompts.
- If `cpp_save` keeps running on a Pi, the script will fall back to `pkill`; double-check there are no other processes with the same name before using it in a shared environment.
