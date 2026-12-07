# The agent job image: everything a solve needs at a pinned version, so a run does not spend its
# first minutes installing a compiler. Pinned tags are the point; rebuild deliberately.
#
#   docker build -f infra/Dockerfile -t ghcr.io/shwoop/aoc-agent:1 .
#   docker push ghcr.io/shwoop/aoc-agent:1
#
# Or dispatch the publish workflow (.github/workflows/image.yml).
FROM node:24-bookworm-slim

# Toolchain for the repository under test, plus the CLIs the runner calls.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      age \
      bash \
      build-essential \
      ca-certificates \
      curl \
      gh \
      git \
      jq \
      libgmp-dev \
      pkg-config \
      ripgrep \
      xz-utils \
      zlib1g-dev \
 && rm -rf /var/lib/apt/lists/*

# GHC and cabal, versions matching .github/workflows/ci.yml and the local machine.
ENV BOOTSTRAP_HASKELL_NONINTERACTIVE=1 \
    BOOTSTRAP_HASKELL_GHC_VERSION=9.14.1 \
    BOOTSTRAP_HASKELL_CABAL_VERSION=3.16.1.0 \
    BOOTSTRAP_HASKELL_INSTALL_NO_STACK=1 \
    PATH=/root/.ghcup/bin:/root/.cabal/bin:/root/.local/bin:/root/.git-ai/bin:$PATH
RUN curl -sSf https://get-ghcup.haskell.org | sh

# The agent harness, pinned.
RUN npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.8.0

# AI-authorship attribution, same installer as the workflows.
RUN curl -fsSL https://usegitai.com/install.sh | bash

# Warm the package index so the first run can resolve without a full `cabal update` of its own.
RUN cabal update

WORKDIR /workspace
ENTRYPOINT []
CMD ["bash"]
