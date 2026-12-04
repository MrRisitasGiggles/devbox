# syntax=docker/dockerfile:1
#
# devbox - Ubuntu 24.04 dev container:
#   Python 3.12 / FastAPI + PostgreSQL 16 + SQLite
#   full C/C++ toolchain + clangd/clang-tidy
#   opencode, neovim + language servers + linters
#   llama.cpp built with Vulkan (dual-GPU: Intel iGPU + NVIDIA dGPU)
#   SSH server, Hermes Agent (state seeded to a host volume)
#
# Build:  podman build -t devbox:dev .
# Run:    see compose.yaml / README.md (GPU device nodes + ICD mounts are
#         runtime concerns on the Podman/WSL2 machine).

FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive
ARG LLAMA_TAG=v0.9.0
ARG HADOLINT_VERSION=v2.15.1
ARG OPENCODE_VERSION=1.19.5

ENV DEBIAN_FRONTEND=noninteractive \
    PATH=/opt/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    PYTHONUNBUFFERED=1 \
    MODEL_DIR=/models \
    LLM_PORT=8080 \
    LLM_SERVER=0 \
    PGSTART=1

# ---------------------------------------------------------------- system deps
# hadolint ignore=DL4006
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates gnupg \
        # base tools
        build-essential gcc g++ make cmake ninja-build pkg-config meson \
        autoconf automake libtool binutils gdb valgrind \
        git curl wget xz-utils bzip2 unzip zip tar rsync less man file \
        # C/C++ toolchain + LSP / lint
        clang lld clangd clang-format clang-tidy bear glslc spirv-headers \
        # Vulkan: loader, tools, build deps, Intel iGPU ICD (mesa/anv).
        # The NVIDIA ICD + driver libs come from the host at runtime.
        libvulkan1 libvulkan-dev vulkan-tools mesa-vulkan-drivers \
        # Python 3.12
        python3 python3-full python3-venv python3-dev python3-pip \
        # PostgreSQL 16 + SQLite
        postgresql postgresql-contrib libpq-dev sqlite3 libsqlite3-dev \
        # SSH + sudo
        openssh-server openssh-client sudo \
        # developer quality-of-life
        ripgrep fd-find fzf tree htop jq shellcheck universal-ctags \
        netcat-openbsd iproute2 iputils-ping dnsutils dos2unix nano \
        # editor
        neovim \
    && curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------- dev user
RUN useradd -m -u 10000 -s /bin/bash hermes \
    && echo 'hermes ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/hermes \
    && chmod 0440 /etc/sudoers.d/hermes \
    && mkdir -p /run/sshd && ssh-keygen -A

# ---------------------------------------------------------------- node tools
RUN npm install -g --no-audit --no-fund \
        "opencode-ai@${OPENCODE_VERSION}" typescript prettier pyright \
    && npm cache clean --force

# ---------------------------------------------------------------- python venv
# uv-managed venv at /opt/venv is the default `python`/`pip` (see ENV PATH).
# hadolint ignore=DL4006
#RUN curl -LsSf https://astral.sh/uv/install.sh | sh -s -- --install-dir /usr/local/bin \
#    && uv venv --python python3.12 /opt/venv \
#    && uv pip install --python /opt/venv/bin/python \
#        fastapi "uvicorn[standard]" httpx \
#        pytest pytest-asyncio \
#        ruff black mypy jedi-language-server \
#        sqlalchemy "psycopg[binary]" aiosqlite \
#        python-dotenv pydantic-settings \
#        llama-cpp-python \
#    && rm -rf /root/.cache/uv
# CORRECTED STEP 10
RUN export PATH="/root/.local/bin:$PATH" && \
    curl -LsSf https://astral.sh/uv/install.sh | sh -s -- && \
    uv venv --python python3.12 /opt/venv && \
    uv pip install --python /opt/venv/bin/python \
        fastapi "uvicorn[standard]" httpx \
        pytest pytest-asyncio \
        ruff black mypy jedi-language-server \
        sqlalchemy "psycopg[binary]" aiosqlite \
        python-dotenv pydantic-settings \
        llama-cpp-python && \
    rm -rf /root/.cache/uv

# ---------------------------------------------------------------- editor / lint
#RUN git clone --depth 1 https://github.com/neovim/nvim-lspconfig /opt/nvim/nvim-lspconfig \
#    && git clone --depth 1 https://github.com/neovim/nvim-mason /opt/nvim/nvim-mason
# CORRECTED STEP 11
#RUN GIT_TERMINAL_PROMPT=0 git clone --depth 1 https://github.com/neovim/nvim-lspconfig /opt/nvim/nvim-lspconfig && \
#    git clone --depth 1 https://github.com/neovim/nvim-mason /opt/nvim/nvim-mason
# CORRECTED STEP 11 (Bypass)
#RUN git --no-verify --config http.sslVerify=false git clone --depth 1 https://github.com/neovim/nvim-lspconfig /opt/nvim/nvim-lspconfig && \
#git --no-verify --config http.sslVerify=false git clone --depth 1 https://github.com/neovim/nvim-mason /opt/nvim/nvim-mason
# CORRECTED STEP 11 (ZIP Download)
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    mv nvim-lspconfig/nvim-lspconfig /opt/nvim/nvim-lspconfig && \
#    rm nvim-lspconfig.zip && \
#    \
#    curl -L https://github.com/neovim/nvim-mason/archive/refs/heads/master.zip -o nvim-mason.zip && \
#    unzip nvim-mason.zip -d /opt/nvim/ && \
#    mv nvim-mason/nvim-mason /opt/nvim/nvim-mason && \
#    rm nvim-mason.zip
# FINAL CORRECTED STEP 11
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    mv nvim-lspconfig-master/nvim-lspconfig-master /opt/nvim/nvim-lspconfig && \
#    rm nvim-lspconfig.zip && \
#    \
#    curl -L https://github.com/neovim/nvim-mason/archive/refs/heads/master.zip -o nvim-mason.zip && \
#    unzip nvim-mason.zip -d /opt/nvim/ && \
#    mv nvim-mason-master/nvim-mason-master /opt/nvim/nvim-mason && \
#    rm nvim-mason.zip
# DIAGNOSTIC STEP 11: USE THIS BLOCK TO FIND THE CORRECT FOLDER NAME
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    ls -R /opt/nvim/nvim-lspconfig-master/ && \
#    rm nvim-lspconfig.zip && \
#    \
#    curl -L https://github.com/neovim/nvim-mason/archive/refs/heads/master.zip -o nvim-mason.zip && \
#    unzip nvim-mason.zip -d /opt/nvim/ && \
#    ls -R /opt/nvim/nvim-mason-master/ && \
#    rm nvim-mason.zip
# FINAL, ROBUST STEP 11
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    mv nvim-lspconfig-master /opt/nvim/nvim-lspconfig && \
#    rm nvim-lspconfig.zip && \
#    \
    # *** ATTENTION: You must retry this step if the download fails again ***
#    curl -L https://github.com/neovim/nvim-mason/archive/refs/heads/master.zip -o nvim-mason.zip && \
#    unzip nvim-mason.zip -d /opt/nvim/ && \
#    mv nvim-mason-master /opt/nvim/nvim-mason && \
#    rm nvim-mason.zip
# FINAL CORRECTED STEP 11
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    # FIX: Simply rename the folder created by the unzip command
#    mv nvim-lspconfig-master /opt/nvim/nvim-lspconfig && \
#    rm nvim-lspconfig.zip && \
#    \
#    # NOTE: The nvim-mason download might still be corrupted. 
#    # If it fails with the ZIP error again, you MUST retry this line.
#    curl -L https://github.com/neovim/nvim-mason/archive/refs/heads/master.zip -o nvim-mason.zip && \
#    unzip nvim-mason.zip -d /opt/nvim/ && \
#    # FIX: Assuming mason also creates a 'master' folder name
#    mv nvim-mason-master /opt/nvim/nvim-mason && \
#    rm nvim-mason.zip
# Step 11: Download and process nvim-lspconfig
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    mv nvim-lspconfig-master /opt/nvim/nvim-lspconfig && \
#    rm nvim-lspconfig.zip
# CORRECTED STEP 11: Use a robust method to copy/move content
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    # Use 'cp -r' to copy all contents, then remove the temp folder
#    cp -r nvim-lspconfig-master/* /opt/nvim/nvim-lspconfig/ && \
#    rm -rf nvim-lspconfig-master nvim-lspconfig.zip
# FINAL, FINAL CORRECTED STEP 11
#RUN mkdir -p /opt/nvim/nvim-lspconfig
#RUN 	cd /opt/nvim/nvim-lspconfig
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip
#RUN unzip nvim-lspconfig.zip -d /opt/nvim/
# Now that the target folder exists, this copy should work
#RUN cp -r nvim-lspconfig-master/* /opt/nvim/nvim-lspconfig/
#RUN rm -rf nvim-lspconfig-master nvim-lspconfig.zip
# Step 11: Download and process nvim-lspconfig
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    # The most reliable way is to MOVE the entire contents of the master folder
#    mv nvim-lspconfig-master/* /opt/nvim/nvim-lspconfig/ && \
#    rm -rf nvim-lspconfig-master nvim-lspconfig.zip
# The guaranteed fallback method if the mv/cp fails:
#RUN curl -L https://github.com/neovim/nvim-lspconfig/archive/refs/heads/master.zip -o nvim-lspconfig.zip && \
#    unzip nvim-lspconfig.zip -d /opt/nvim/ && \
#    mv nvim-lspconfig-master /opt/nvim/nvim-lspconfig && \
#    rm nvim-lspconfig.zip
RUN set -eux; \
    export GIT_TERMINAL_PROMPT=0; \
    mkdir -p /opt/nvim; \
    git clone --depth 1 https://github.com/neovim/nvim-lspconfig /opt/nvim/nvim-lspconfig; \
    git clone --depth 1 https://github.com/mason-org/mason.nvim /opt/nvim/nvim-mason

RUN curl -fsSL -o /usr/local/bin/hadolint \
        "https://github.com/hadolint/hadolint/releases/download/${HADOLINT_VERSION}/hadolint-linux-x86_64" \
    && chmod 0755 /usr/local/bin/hadolint

# ---------------------------------------------------------------- llama.cpp (Vulkan)
#RUN git clone --depth 1 --branch ${LLAMA_TAG} https://github.com/ggml-org/llama.cpp /tmp/llama.cpp \
#    && cmake -S /tmp/llama.cpp -B /tmp/llama.cpp/build \
#        -DCMAKE_BUILD_TYPE=Release -DGGML_VULKAN=ON \
#        -DBUILD_EXAMPLES=OFF -DBUILD_TESTS=OFF \
#    && cmake --build /tmp/llama.cpp/build -j"$(nproc)" \
#    && install -m0755 \
#        /tmp/llama.cpp/build/bin/llama-cli \
#        /tmp/llama.cpp/build/bin/llama-server \
#        /tmp/llama.cpp/build/bin/llama-quantize \
#        /tmp/llama.cpp/build/bin/llama-bench \
#        /usr/local/bin/ \
#    && rm -rf /tmp/llama.cpp
RUN git clone --depth 1 --branch ${LLAMA_TAG} https://github.com/ggml-org/llama.cpp /tmp/llama.cpp \
    && cmake -S /tmp/llama.cpp -B /tmp/llama.cpp/build \
         -DCMAKE_BUILD_TYPE=Release -DGGML_VULKAN=ON -DLLAMA_USE_PREBUILT_UI=OFF -DBUILD_SHARED_LIBS=OFF \
         -DBUILD_EXAMPLES=OFF -DBUILD_TESTS=OFF \
    && cmake --build /tmp/llama.cpp/build -j2 \
    && install -m0755 \
         /tmp/llama.cpp/build/bin/llama-cli \
         /tmp/llama.cpp/build/bin/llama-server \
         /tmp/llama.cpp/build/bin/llama-quantize \
         /tmp/llama.cpp/build/bin/llama-bench \
         /usr/local/bin/ \
    && rm -rf /tmp/llama.cpp

# ---------------------------------------------------------------- hermes agent
# Non-interactive install as the dev user; state + code live in
# ~/.hermes (seeded to the host volume on first boot - see entrypoint).
# hadolint ignore=DL4006
RUN su - hermes -c 'curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --non-interactive --channel stable'
RUN [ -x /home/hermes/.local/bin/hermes ] \
    && ln -sf /home/hermes/.local/bin/hermes /usr/local/bin/hermes || true

# ---------------------------------------------------------------- sshd + layout
RUN printf '%s\n' \
        'Port 22' \
        'PermitRootLogin no' \
        'PasswordAuthentication no' \
        'PubkeyAuthentication yes' \
        'AllowUsers hermes' \
    > /etc/ssh/sshd_config.d/10-devbox.conf \
    && mkdir -p /workspace /models /host-static \
    && chown -R hermes:hermes /home/hermes /workspace /models /host-static \
    && mkdir -p /opt/hermes-seed \
    && mv /home/hermes/.hermes /opt/hermes-seed/ \
    && chown -R hermes:hermes /opt/hermes-seed

# === MODIFICATIONS START HERE ===
# Copy the model files from the build context into the /models folder inside the container
COPY gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf /models/
COPY mmproj-F16.gguf /models/
COPY mtp-gemma-4-E2B-it.gguf /models/
# === MODIFICATIONS END HERE ===

COPY --chmod=0755 entrypoint.sh /entrypoint.sh

WORKDIR /workspace
ENTRYPOINT ["/entrypoint.sh"]
CMD ["bash"]
