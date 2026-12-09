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
      binutils \
      ca-certificates \
      curl \
      gcc \
      gh \
      git \
      jq \
      libc6-dev \
      libgmp-dev \
      make \
      pkg-config \
      python3 \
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
# Delete ghcup's download cache in the same layer: keeping the GHC/cabal
# bindist tarballs added ~600MB compressed to the image (measured on the
# first publish), which directly inflates container pull time per run.
RUN curl -sSf https://get-ghcup.haskell.org | sh \
 && rm -rf /root/.ghcup/cache /root/.ghcup/downloads /root/.ghcup/tmp

# The agent harness, pinned.
RUN npm install -g --ignore-scripts @earendil-works/pi-coding-agent@1.8.0

# AI-authorship attribution, same installer as the workflows.
RUN curl -fsSL https://usegitai.com/install.sh | bash

# Langfuse observability plugin, pre-installed into the default pi agent
# dir (/root/.pi/agent). agent-run.sh seeds its hermetic CI agent dir from
# there, so a solve does not spend its first minutes on `pi install`.
# Pinned to match LANGFUSE_PLUGIN's default in scripts/agent-run.sh.
RUN pi install npm:@langfuse/pi-observability-plugin@0.1.2

# Warm the Cabal store + package index from the pinned plan
# (index-state in cabal.project, #25), so the agent's first `cabal test`
# and stage-7 verify start with deps already built instead of compiling
# the hspec tree on every run. Copying the whole tree is deliberate: the
# build must succeed, and image rebuilds are manual/pinned-tag events,
# not per-PR. The warm tree itself is deleted; the store stays behind in
# /root/.cabal/store (the container job runs as root, same HOME).
COPY . /root/aoc-warm
WORKDIR /root/aoc-warm
RUN cabal update \
 && cabal build all --enable-tests \
 && find /root/.cabal/packages -name '*.tar.gz' -delete \
 && rm -rf /root/aoc-warm

WORKDIR /workspace
ENTRYPOINT []
CMD ["bash"]
