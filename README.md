# devbox

Ubuntu 24.04 development container for Podman (Windows 11 + WSL2 machine via
Podman Desktop or CLI): Python 3.12 / FastAPI, PostgreSQL 16, SQLite, full
C/C++ toolchain, opencode, neovim + language servers/linters, llama.cpp built
with Vulkan (dual-GPU: Intel iGPU + NVIDIA dGPU), SSH access, Hermes Agent
with persistent state, and a read-only static-storage mount from Windows.

## Layout

| File            | Purpose                                              |
|-----------------|------------------------------------------------------|
| `Containerfile` | Image: all tools, pinned versions (see ARGs)         |
| `entrypoint.sh` | Starts sshd, postgres, optional llama-server, seeds Hermes state, then drops to the `hermes` user |
| `compose.yaml`  | Runtime config: GPU devices, mounts, ports, env      |

## 1. Pre-flight (Windows 11 host)

```powershell
# Machine (skip if already created)
podman machine init --cpus 8 --memory 16384 --disk-size 100

# Verify GPU device nodes (adjust compose.yaml `devices:` to these names)
podman machine ssh -- ls -l /dev/dri /dev/nvidia*
# Note the ICDs present (NVIDIA ICD should list here)
podman machine ssh -- ls /usr/share/vulkan/icd.d
# SELinux state (probably disabled; if enforcing, see Troubleshooting)
podman machine ssh -- getenforce
```

Create the host folders you'll mount (models/workspace/hermes on the VM's
ext4 for speed; static storage can stay on Windows):

```powershell
podman machine ssh -- mkdir -p /home/devbox/{models,workspace,hermes}
```

## 2. Build & run

```powershell
# from this folder
podman compose up -d --build
podman logs -f devbox
```
(or open the folder in Podman Desktop: it picks up `compose.yaml`.)

First boot: the entrypoint seeds `/home/hermes/.hermes` from the image,
creates the postgres role/database, and (with `LLM_SERVER=1` + `MODEL` set)
auto-starts `llama-server` on the NVIDIA index.

## 3. First-boot validation

| # | Check | Command (run via `podman exec -it devbox ...` unless noted) |
|---|-------|--------------------------------------------------------------|
| 1 | Both GPUs visible | `vulkaninfo --summary` — expect Intel iGPU **and** NVIDIA dGPU |
| 2 | LLM on Vulkan | `tail /var/log/llama-server.log` — `ggml_vulkan: Using <NVIDIA GPU>` |
| 3 | LLM serves | `curl -s localhost:8080/v1/completions -d '{"prompt":"hi","max_tokens":8}'` |
| 4 | SSH from Windows | `ssh -p 2222 hermes@localhost` (key-only; see "SSH keys" below) |
| 5 | Python | `python -c "import fastapi, sqlalchemy; print('ok')"` |
| 6 | C/C++ | `gcc --version && clangd --version && cmake --version` |
| 7 | Static mount | `ls /host-static` lists the Windows folder; writes are refused |
| 8 | Postgres | `psql -U hermes -h 127.0.0.1 dev -c 'select 1'` (password `hermes`); from Windows: port 5432 |
| 9 | Hermes | `hermes doctor` then `hermes chat -q "ping"` (points at 127.0.0.1:8080/v1) |
| 10 | Persistence | `podman compose down && podman compose up -d` — DB + Hermes state survive |

## 4. Day-to-day usage

- **SSH:** `ssh -p 2222 hermes@localhost`. Root login is disabled; passwords
  are off — keys only. Add keys via the `SSH_AUTHORIZED_KEYS` env (`;`
  separates multiple) or drop a file at `C:\data\static\.ssh\authorized_keys`
  (picked up automatically on next start).
- **FastAPI:** code in `/workspace`, `uvicorn app:app --host 0.0.0.0` →
  `http://localhost:8000` (port-mapped).
- **Postgres:** `hermes` is superuser, password `hermes`; DB `dev` pre-created.
  Server listens on all interfaces, so Windows DB tools can use port 5432.
- **LLM:** auto-starts on the NVIDIA dGPU (`LLM_DEVICE` unset = auto-detect
  NVIDIA). Force a device: `LLM_DEVICE=0` (iGPU) or run a second server:
  `LLM_SERVER=0` + manual `llama-server --device 0 ... --port 8081`.
- **Models:** live in the `/models` ext4 folder (mounted `:ro`). To add one,
  copy the GGUF into the VM folder — `podman machine ssh -- cp ...` or
  Windows Explorer via `\\wsl.localhost\<distro>\home\devbox\models`.
- **Hermes:** first run do `hermes setup` / `hermes model` once; state is on
  the Hermes volume so it survives container removal/rebuilds.
- **Neovim:** `nvim-lspconfig` + `nvim-mason` are pre-cloned in `/opt/nvim`;
  add them to your runtimepath and let Mason install the LSP binaries
  (clangd, ruff, pyright, jedi are already on PATH).

## 5. Customization

Pinned at build time (override with `--build-arg`):
`LLAMA_TAG=v0.9.0`, `HADOLINT_VERSION=v2.15.1`, `OPENCODE_VERSION=1.19.5`.
Hermes installs the latest stable release at build time.

## 6. Troubleshooting

- **NVIDIA missing from `vulkaninfo`:** Optimus laptops power-gate the dGPU
  at idle — run `vulkaninfo` once (it wakes it). If it stays absent, check the
  device nodes in `devices:` and the WSL ICD mount; `MESA_D3D12_DEFAULT_ADAPTER_NAME`
  is the documented WSL multi-GPU fallback.
- **Mounts refuse with EACCES** (SELinux enforcing): append `:z` to the
  affected volume, or check `podman machine ssh -- getenforce`.
- **Model not found:** the `MODEL` path must exist *inside* the mounted
  `/models` folder (i.e. a file in the VM's ext4 models dir).
- **Slow file access:** keep hot data (models, workspace, Hermes state) on the
  VM's ext4, not C:\; OneDrive "Files On-Demand" folders must be
  "Always keep on this device" to read reliably.
- **Rebuilds:** rebuilding the image never touches the volumes; deleting the
  Hermes volume resets Hermes to a fresh first-boot state.
