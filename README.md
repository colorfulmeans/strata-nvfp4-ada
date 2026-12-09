# strata-nvfp4-ada

[中文](#中文) | [English](#english)

---

## 中文

### 这是什么

[Strata](https://github.com/Niko1221/Strata) 社区分支 [sergqwer/strata-nvfp4](https://github.com/sergqwer/strata-nvfp4) 的 Docker 镜像，从源码编译，**只针对 NVIDIA Ada 架构显卡（sm_89）**。Strata 是专门运行 Qwen3.8-Flash-Next 的推理引擎：专家放在内存里，显存做专家缓存，支持 262144 上下文。

这个分支本身没有发布 Docker 镜像。这个镜像就是它的现成 Docker 版本，拉下来就能用。

| 项目 | 内容 |
|---|---|
| 源码 | sergqwer/strata-nvfp4，commit `4442f2d53762e06f116fc7bf29d2ed25aef021b6` |
| 版本 | Strata 0.2.15，引擎 0.1.61 |
| 显卡 | 仅编译 Ada（sm_89）：RTX 40 系（台式机和笔记本）、RTX Ada 工作站卡（含笔记本版）、L4、L40 等 |
| CUDA | 13，NVIDIA 驱动需 580.65 或更高 |
| 平台 | Linux x86_64 |
| 模型 | 镜像里**不含模型**，首次启动时按固定版本从 Hugging Face 下载到挂载的目录 |

RTX 50 系（Blackwell）：镜像带有 Ada 的 PTX，驱动理论上可以现场转译，但未测试，首次启动会慢。RTX 30/20 系无法运行。

### 和原版 Strata 的主要区别（来自这个分支）

- **无审查开关**（见下文），每个请求单独开关；默认关闭，这个镜像可以用 `UNCENSORED=on` 改成默认打开。
- 支持 Unsloth 的多档量化（UD-IQ4_XS、UD-Q4_K_XL、UD-Q5_K_XL 等）。
- 长上下文时 KV streaming：完整 KV 放在锁定内存，显存只放一部分，不会因上下文变长而爆显存。
- 对话缓存：自动用空闲内存暂存最近的几个对话，切换对话时不用重新读整段上下文。

### 无审查开关

- 原理：在第 8～33 层加一个拒答方向投影（control vector）。
- **默认关闭。** 关闭时就是原版模型，输出逐位一致。
- **改成默认打开：设置环境变量 `UNCENSORED: "on"`（推荐）。** 请求里没带 `uncensored` 时就是去审查状态，客户端（Open WebUI、各种 Agent）不用再加参数。请求里明确带了 `"uncensored": false` 的仍然关闭。
  - 为什么要用环境变量：网页 About → Model settings 里的 `uncensored` 也能改默认值，但容器每次启动都会按安装配置（`/data/install/strata-<model>.json`）重新生成运行配置，安装时写进去的是 `false`，所以网页里改的值重启就丢。`UNCENSORED` 在每次启动前把值写进安装配置，重新安装（setup）时也按它来。
  - 不设 `UNCENSORED`：和原版行为一样，默认关闭。
- 单个请求：在请求里加 `"uncensored": true` 或 `false`（别名 `experimental_speed_projection`），优先于默认值。
- 适用于 `qwen` 和 `unsloth` 两个模型系列。
- 局限：它去掉的是**拒答**，不会改变模型在政治等话题上的立场或叙事倾向。
- 开启后模型写出的内容由使用者自己负责（原作者的声明）。

请求示例：

```bash
curl http://HOST:8080/v1/chat/completions \
  -H "Authorization: Bearer YOUR_KEY" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen3.8-flash-next-unsloth-ud-q4_k_xl","messages":[{"role":"user","content":"你好"}],"uncensored":true}'
```

设了 `UNCENSORED: "on"` 之后，Open WebUI 等客户端里**不需要**再加 `uncensored` 自定义参数。

### 快速开始（docker compose）

```yaml
services:
  strata:
    image: ghcr.io/colorfulmeans/strata-nvfp4-ada:latest
    container_name: strata
    runtime: nvidia
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: all
              capabilities: [gpu]
    # 显式挂载显卡设备节点，防止宿主机 daemon-reload 后容器丢失 GPU（见下文“看图突然变慢”）
    devices:
      - /dev/nvidia0:/dev/nvidia0
      - /dev/nvidiactl:/dev/nvidiactl
      - /dev/nvidia-uvm:/dev/nvidia-uvm
      - /dev/nvidia-uvm-tools:/dev/nvidia-uvm-tools
      - /dev/nvidia-modeset:/dev/nvidia-modeset
    environment:
      MODEL: UD-Q4_K_XL
      FAMILY: unsloth
      CONTEXT: "262144"
      VISION: gpu
      KV: int8
      PARALLEL: "1"
      TUNE: thorough
      STRATA_SET: ple-io=direct
      UNCENSORED: "on"          # 默认去审查；不要就删掉这行或写 "off"
      # API_KEY: change-me      # 不设的话，首次启动自动生成，存在 /data/state/api-key
    ports:
      - "8080:8080"
    volumes:
      - ./strata-data:/data
      - /path/to/nvme/strata-models:/data/Strata-data/models
    shm_size: 2gb
    ulimits:
      memlock:
        soft: -1
        hard: -1
    stop_grace_period: 2m
    restart: unless-stopped
```

- 接口兼容 OpenAI：`http://HOST:8080/v1`，用 `Authorization: Bearer <key>`。
- 首次启动会下载模型、打包、调优，`TUNE: thorough` 可能要一两个小时；之后启动只需几分钟。
- 模型目录建议放在 NVMe SSD 上。

### 环境变量

| 变量 | 说明 |
|---|---|
| `MODEL` | 模型档位，例如 `UD-IQ4_XS`、`UD-Q4_K_XL` |
| `FAMILY` | 模型系列，例如 `unsloth`、`qwen` |
| `MODEL_PATH` | 使用已有的 GGUF 文件（容器内路径） |
| `CONTEXT` | `32k`、`64k`、`128k`、`256k` 或 token 数，最大 262144 |
| `PARALLEL` | 同时处理的请求数 1～8；12/16 GB 显卡建议 1 |
| `VISION` | `off` / `on` / `gpu` / `cpu` |
| `KV` | `int8` / `q4_0` / `k8v4` / `fp16` |
| `TUNE` | `quick` / `thorough` / `skip`，只做一次；`RETUNE=1` 重新调优 |
| `API_KEY` | 客户端要发送的 key；不设则自动生成 |
| `STRATA_SET` | 高级引擎设置，空格分隔的 `KEY=VALUE`，例如 `ple-io=direct conversation-cache-mib=8192` |
| `UNCENSORED` | `on` / `off`：请求没带 `uncensored` 时默认是否去审查；不设则保持默认关闭（这个镜像加的，见上文） |
| `DRAFTING` | `auto` / `mtp` / `dflash2` / `off`：草稿模型；不设就是 `auto`（推荐）。这个镜像加的，见下文 |

### 草稿模型（DRAFTING）

Strata 用草稿模型加快出字，有两种：模型自带的 MTP 层，和单独的 DFlash2 草稿模型。

- **不设或 `auto`（推荐）**：Strata 自己选。对 Qwen3.8-Flash-Next，只要 MTP 层在磁盘上，Auto 会用这个分支的新版 MTP（`--mtp-head proxy --mtp-cum auto`，一轮最多 8 个字）。实测 RTX 5000 Ada 16 GB 笔记本卡上约 54 tok/s，DFlash2 是 47 tok/s。
- **`mtp` / `dflash2` / `off`**：指定一种。注意 `mtp` 是普通 MTP，新版 MTP 只在 `auto` 下启用，所以长期设置请用 `auto`；`mtp` 和 `dflash2` 适合临时对比测试。
- 为什么要用环境变量：原版容器的启动脚本没有这个设置。只要有一次启动用了 `--drafting`（手动指定，或 `PARALLEL` 大于 1 时），这个选择就会写进预设（`/data/config/strata/launch-presets/<预设>.json` 和 `/data/state/strata/launch/` 里的文件），之后每次启动都沿用，删掉设置也回不去。这个镜像每次启动都把 `DRAFTING` 的值（不设就是 `auto`）传进去，所以以 YAML 为准：测试完删掉这一行，下次启动就回到 Auto。
- 新安装：安装程序只下载它选中的草稿模型，对 Flash-Next 是 DFlash2，不下载 MTP 层，Auto 也就用不上新版 MTP。所以 `auto` 且 `/data/Strata-data/mtp` 里还没有 MTP 层时，这个镜像在**这一次**启动改用 MTP，把 MTP 层下载下来（只下载一次，日志里有一行 `[drafting]` 说明）。之后的启动都是 Auto，用新版 MTP。

### 关于 96 GB 内存的机器

在 96 GB 内存的机器上，分支的安装程序可能会把 n-gram（PLE）表（约 27 GiB）放进内存，专家和其他部分就不够用了。加上 `STRATA_SET: ple-io=direct`，改为从 SSD 读取 n-gram 表。

### 看图突然变慢、CPU 满载（容器丢失 GPU）

在由 systemd 管理容器 cgroup 的系统上（例如 ZimaOS），宿主机执行一次 `systemctl daemon-reload` 就可能让容器失去 GPU 访问。这是 NVIDIA Container Toolkit 的已知问题，见官方 [Troubleshooting](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/troubleshooting.html) 中 “Containers losing access to GPUs” 一节。

在 Strata 上的表现：

- 已经在运行的推理进程不受影响，主模型照常回答。
- 之后新启动的进程拿不到 GPU，例如每次看图时启动的视觉进程，会退回 CPU 运行：一张图要一分钟以上，CPU 满载。
- 在宿主机执行 `docker exec strata nvidia-smi`，输出 `Failed to initialize NVML: Unknown Error`。

解决方法：在 compose 里用 `devices:` 显式挂载显卡设备节点，即上面快速开始里那一段。这是官方列出的规避方法之一（explicitly request device nodes）。加上之后再执行 `daemon-reload`，容器也不会再失去 GPU。

- 先在宿主机执行 `ls /dev/nvidia*`，确认这些节点都存在。列出不存在的节点，容器会启动失败。
- 多张显卡时，还要加上 `/dev/nvidia1` 等。
- 已经出现这个问题时，删除并重建容器即可恢复。

### 测试过的配置

i9-12900K，96 GB DDR5-4800，RTX 5000 Ada Laptop（16 GB，PCIe 3.0 x8），ZimaOS。UD-Q4_K_XL（thorough 调优）、262144 上下文：生成约每秒 39～57 个 token（含推测解码，随内容变化），读提示约每秒 470～490 个 token。

### 自己编译

```bash
curl -L -o main.tar.gz https://github.com/sergqwer/strata-nvfp4/archive/refs/heads/main.tar.gz
tar xzf main.tar.gz && cd strata-nvfp4-main
DOCKER_BUILDKIT=0 docker build -t strata-nvfp4:ada \
  --build-arg CUDA_ARCHITECTURES=89 \
  --build-arg STRATA_COMMIT=<main 分支对应的 40 位 commit> .
```

`UNCENSORED` 这一层在本仓库的 `Dockerfile` 里：在上面编译出的镜像（按 digest 固定）上加 `uncensored-entry.sh`，并让 setup.py 的默认答案跟随 `UNCENSORED`；`DRAFTING` 这一层是 `drafting-env.sh`，在原版启动脚本的 `KV` 那一行后面加载。推到 `main` 后由 GitHub Actions（`.github/workflows/build.yml`）构建并推送 `latest`。

### 许可与致谢

- Strata：MIT 许可，Copyright (c) 2026 Niko1221 and the Strata contributors。社区分支作者 sergqwer。
- 无审查开关用的 control vector 由 Qwen 权重制作，适用 Qwen Community License 1.0。
- 模型权重不包含在镜像里，下载和使用遵循各自的许可。
- 这是非官方的社区编译版，与 Strata 原作者、分支作者和 Qwen 均无关联。

---

## English

### What this is

A Docker image of [sergqwer/strata-nvfp4](https://github.com/sergqwer/strata-nvfp4), a community fork of [Strata](https://github.com/Niko1221/Strata), built from source **for NVIDIA Ada GPUs (sm_89) only**. Strata is an inference engine for Qwen3.8-Flash-Next: experts live in RAM, VRAM serves as an expert cache, and the context goes up to 262,144 tokens.

The fork does not publish Docker images of its own; this is a ready-to-pull build of it.

| Item | Value |
|---|---|
| Source | sergqwer/strata-nvfp4, commit `4442f2d53762e06f116fc7bf29d2ed25aef021b6` |
| Version | Strata 0.2.15, engine 0.1.61 |
| GPUs | Ada (sm_89) only: RTX 40 series (desktop and laptop), RTX Ada workstation cards (incl. laptop), L4, L40, ... |
| CUDA | 13; NVIDIA driver 580.65 or newer |
| Platform | Linux x86_64 |
| Model | **Not included**; downloaded at a pinned revision from Hugging Face on first start |

RTX 50 (Blackwell): the image carries Ada PTX that the driver may JIT-compile; untested, and the first start is slower. RTX 30/20 will not run.

### What the fork adds over upstream Strata

- **Uncensored switch** (below), per request; off by default, and this image can make it on by default with `UNCENSORED=on`.
- Unsloth quants (UD-IQ4_XS, UD-Q4_K_XL, UD-Q5_K_XL, ...).
- KV streaming at long context: the full K/V sits in pinned RAM and only part of it in VRAM, so a growing context does not run VRAM out.
- Conversation cache: recent conversations are parked in free RAM, so switching between them does not re-read the whole context.

### The uncensored switch

- How: a refusal-direction projection (control vector) on layers 8–33.
- **Off by default.** Off, the model is the original, bit for bit.
- **On by default: set `UNCENSORED: "on"` (recommended).** Requests that do not send `uncensored` are then uncensored, so clients (Open WebUI, agents) need no extra parameter. A request that sends `"uncensored": false` is still off.
  - Why an environment variable: About → Model settings in the web page can change the default too, but every start the container builds the run config from the installed config (`/data/install/strata-<model>.json`), where setup wrote `false`, so the page's value is lost on the next start. `UNCENSORED` writes the value into the installed config before each start, and setup follows it when it installs again.
  - `UNCENSORED` unset: the original behaviour, off by default.
- Per request: add `"uncensored": true` or `false` (alias `experimental_speed_projection`); it wins over the default.
- Applies to the `qwen` and `unsloth` families.
- Limits: it removes **refusals**; it does not change the model's stance or framing on political or other topics.
- With it on, you are responsible for what the model writes (the original author's note).

```bash
curl http://HOST:8080/v1/chat/completions \
  -H "Authorization: Bearer YOUR_KEY" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen3.8-flash-next-unsloth-ud-q4_k_xl","messages":[{"role":"user","content":"Hello"}],"uncensored":true}'
```

With `UNCENSORED: "on"`, Open WebUI and other clients do **not** need an `uncensored` custom parameter.

### Quick start

Use the docker compose file in the Chinese section above. Notes:

- OpenAI-compatible API at `http://HOST:8080/v1` with `Authorization: Bearer <key>`.
- Without `API_KEY`, a key is generated on first start and kept in `/data/state/api-key`.
- The first start downloads, packs and tunes the model; `TUNE: thorough` can take an hour or two. Later starts take minutes.
- Put the model folder on an NVMe SSD.

### Environment variables

| Variable | Meaning |
|---|---|
| `MODEL` | model size, e.g. `UD-IQ4_XS`, `UD-Q4_K_XL` |
| `FAMILY` | model family, e.g. `unsloth`, `qwen` |
| `MODEL_PATH` | GGUF files you already have (path inside the container) |
| `CONTEXT` | `32k`, `64k`, `128k`, `256k` or a token count, up to 262144 |
| `PARALLEL` | requests at once, 1–8; 1 is advised on 12/16 GB cards |
| `VISION` | `off` / `on` / `gpu` / `cpu` |
| `KV` | `int8` / `q4_0` / `k8v4` / `fp16` |
| `TUNE` | `quick` / `thorough` / `skip`, done once; `RETUNE=1` tunes again |
| `API_KEY` | the key clients send; generated if unset |
| `STRATA_SET` | advanced engine settings, space-separated `KEY=VALUE`, e.g. `ple-io=direct conversation-cache-mib=8192` |
| `UNCENSORED` | `on` / `off`: the uncensored default for requests that do not send `uncensored`; unset keeps it off (added by this image, see above) |
| `DRAFTING` | `auto` / `mtp` / `dflash2` / `off`: the drafter; unset is `auto` (recommended). Added by this image, see below |

### The drafter (DRAFTING)

Strata guesses words ahead with a drafter: the model's own MTP layer, or the separate DFlash2 drafter.

- **Unset or `auto` (recommended)**: Strata picks. For Qwen3.8-Flash-Next, with the MTP layer on disk Auto runs this fork's MTP with Basalt's drafting (`--mtp-head proxy --mtp-cum auto`, windows of up to 8). Measured on an RTX 5000 Ada 16 GB laptop card: about 54 tok/s, DFlash2 47 tok/s.
- **`mtp` / `dflash2` / `off`**: one of them by name. `mtp` is the plain MTP; the MTP with Basalt's drafting runs only under `auto`, so keep `auto` for everyday use and use `mtp` / `dflash2` for comparisons.
- Why an environment variable: the original entrypoint has no drafting setting, and a `--drafting` given once (by hand, or by a start with `PARALLEL` above 1) is saved in the preset (`/data/config/strata/launch-presets/<preset>.json` and the files in `/data/state/strata/launch/`) and kept by every later start. This image passes `DRAFTING` (Auto when unset) at every start, so the YAML decides: remove the line after a test and the next start is Auto again.
- New volumes: setup fetches only the drafter it picks, DFlash2 for Flash-Next, not the MTP layer, so Auto never reaches the MTP. With `auto` and no MTP layer in `/data/Strata-data/mtp` yet, this image makes **that one** start use the MTP, which downloads the layer once (a `[drafting]` line in the log says so). Later starts are Auto and use the MTP with Basalt's drafting.

### 96 GB machines

On a 96 GB machine the fork's setup may place the n-gram (PLE) table (~27 GiB) in RAM and leave too little for the rest. `STRATA_SET: ple-io=direct` reads it from the SSD instead.

### Image reading suddenly slow, CPU at 100% (container lost the GPU)

On systems where systemd manages container cgroups (ZimaOS, for example), a single `systemctl daemon-reload` on the host can make the container lose GPU access. This is a known NVIDIA Container Toolkit issue; see "Containers losing access to GPUs" in the official [Troubleshooting](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/troubleshooting.html) page.

What it looks like with Strata:

- Inference processes that are already running keep working, so the main model still answers.
- Processes started afterwards get no GPU. The vision process started for each image falls back to the CPU: one image takes over a minute and the CPU is pegged.
- `docker exec strata nvidia-smi` on the host prints `Failed to initialize NVML: Unknown Error`.

Fix: list the GPU device nodes under `devices:` in the compose file, as in the quick start above. This is one of the official workarounds (explicitly request device nodes). With it in place, `daemon-reload` no longer takes the GPU away.

- Check with `ls /dev/nvidia*` on the host that these nodes exist first; a listed node that does not exist stops the container from starting.
- With more than one GPU, add `/dev/nvidia1` and so on.
- If it has already happened, remove and recreate the container to recover.

### Tested on

i9-12900K, 96 GB DDR5-4800, RTX 5000 Ada Laptop (16 GB, PCIe 3.0 x8), ZimaOS. UD-Q4_K_XL (thorough tuning) at 262,144 context: about 39–57 tokens/s generation (with speculative decoding; varies with the content), about 470–490 tokens/s prompt reading.

### Build it yourself

See the build commands in the Chinese section above; `STRATA_COMMIT` is the full 40-character commit of the source you build.

The `UNCENSORED` layer is this repository's `Dockerfile`: on top of that build (pinned by digest) it adds `uncensored-entry.sh` and makes setup.py's default answer follow `UNCENSORED`; the `DRAFTING` layer is `drafting-env.sh`, sourced by the original entrypoint right after its `KV` line. A push to `main` builds and pushes `latest` with GitHub Actions (`.github/workflows/build.yml`).

### License and credits

- Strata: MIT License, Copyright (c) 2026 Niko1221 and the Strata contributors. Fork by sergqwer.
- The uncensor control vector is made from Qwen weights; the Qwen Community License 1.0 applies to it.
- No model weights are included; each model follows its own license.
- An unofficial community build, not affiliated with the Strata author, the fork author or Qwen.
