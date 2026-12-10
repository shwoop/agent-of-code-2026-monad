# The agent job image: everything a solve needs at a pinned version, so a run does not spend its
# first minutes installing a compiler. Pinned tags are the point; rebuild deliberately.
#
#   docker build -f infra/Dockerfile -t ghcr.io/shwoop/aoc-agent:2 .
#   docker push ghcr.io/shwoop/aoc-agent:2
#
# Or dispatch the publish workflow (.github/workflows/image.yml).
FROM node:24-bookworm-slim

# The installers below are `curl | sh` pipelines: a failure in curl must fail
# the layer, not be masked by the shell. Same reason agent.yml pins bash.
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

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
      python3 \
      ripgrep \
      xz-utils \
      zlib1g-dev \
 && rm -rf /var/lib/apt/lists/*

# HOME-independent install locations. A GitHub container job runs with
# HOME=/github/home, so everything the build put under /root was invisible at
# run time: cabal wrote a fresh config into $HOME/.config/cabal and then built
# from an empty store, which is exactly the minute the warm store exists to
# save (#26 follow-up). CABAL_DIR pins config + store + index to one path that
# no HOME can move; PI_CODING_AGENT_DIR does the same for the plugin dir that
# scripts/agent-run.sh seeds from. AOC_IMAGE_TAG is asserted by agent.yml, so a
# tag that disagrees with this file fails in seconds instead of going unnoticed.
ENV CABAL_DIR=/opt/cabal \
    PI_CODING_AGENT_DIR=/opt/pi-agent \
    AOC_IMAGE_TAG=2

RUN mkdir -p "$CABAL_DIR" "$PI_CODING_AGENT_DIR"

# GHC and cabal, versions matching .github/workflows/ci.yml and the local machine.
ENV BOOTSTRAP_HASKELL_NONINTERACTIVE=1 \
    BOOTSTRAP_HASKELL_GHC_VERSION=9.14.1 \
    BOOTSTRAP_HASKELL_CABAL_VERSION=3.16.1.0 \
    BOOTSTRAP_HASKELL_INSTALL_NO_STACK=1 \
    PATH=/root/.ghcup/bin:/root/.cabal/bin:/root/.local/bin:/root/.git-ai/bin:$PATH
# Delete ghcup's download cache in the same layer: keeping the GHC/cabal
# bindist tarballs added ~600MB compressed to the image (measured on the
# first publish), which directly inflates container pull time per run.
RUN curl -sSf https://get-ghcup.haskell.org | sh \
 && rm -rf /root/.ghcup/cache /root/.ghcup/downloads /root/.ghcup/tmp

# The agent harness, pinned.
RUN npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.8.0

# AI-authorship attribution, same installer as the workflows.
RUN curl -fsSL https://usegitai.com/install.sh | bash

# Langfuse observability plugin, pre-installed into PI_CODING_AGENT_DIR so
# agent-run.sh can seed its hermetic CI agent dir from it and a solve does not
# spend its first seconds on `pi install`. Pinned to match LANGFUSE_PLUGIN's
# default in scripts/agent-run.sh.
RUN pi --agent-dir "$PI_CODING_AGENT_DIR" install npm:@langfuse/pi-observability-plugin@0.1.2

# Warm the Cabal store + package index from the pinned plan
# (index-state in cabal.project, #25), so the agent's first `cabal test`
# and stage-7 verify start with deps already built instead of compiling
# the hspec tree on every run.
#
# Only the dependency surface is copied: this layer then invalidates when the
# plan changes, not on every source commit (COPYing the whole tree made every
# image rebuild a ~6 minute event). `--only-dependencies` proves the warm
# store resolves, which is all the agent needs; the local package is small and
# is built in the run anyway.
#
# The tarballs are dropped in the same layer: the index is already unpacked in
# $CABAL_DIR/packages, and keeping the .tar.gz downloads added ~600MB to the
# published image (measured on the first publish).
COPY aoc2026.cabal cabal.project /root/warm/
WORKDIR /root/warm
RUN cabal update \
 && cabal build --only-dependencies all --enable-tests \
 && find "$CABAL_DIR/packages" -name '*.tar.gz' -delete \
 && rm -rf /root/warm "$CABAL_DIR/logs"

WORKDIR /workspace
ENTRYPOINT []
CMD ["bash"]
