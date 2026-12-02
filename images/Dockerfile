# syntax=docker/dockerfile:1
# =============================================================================
# ci-cd-functions image: mise + tools + tasks of the selected stacks.
#
#   One stack:    --build-arg STACKS=jvm   -> ci-cd-functions/jvm
#   Golden image: --build-arg STACKS=all   -> ci-cd-functions/golden
#
# Build from the repository root:
#   docker build -f images/Dockerfile --build-arg STACKS=jvm -t ci-cd-functions/jvm:dev .
# (or: mise run image:build jvm / mise run image:build golden)
# =============================================================================
ARG DEBIAN_VERSION=trixie-slim
ARG MISE_VERSION=2026.12.0

FROM jdxcode/mise:${MISE_VERSION} AS mise

# --- Select the stacks: only their files reach the final image ---------------
FROM debian:${DEBIAN_VERSION} AS assemble
ARG STACKS=all
COPY lib /src/lib
COPY stacks /src/stacks
COPY images /src/images
RUN bash /src/images/assemble.sh /src /out "$STACKS"

# --- Final image -------------------------------------------------------------
FROM debian:${DEBIAN_VERSION}
ARG STACKS=all

RUN apt-get update \
 && apt-get install -y --no-install-recommends bash ca-certificates git \
 && rm -rf /var/lib/apt/lists/*

COPY --from=mise /usr/local/bin/mise /usr/local/bin/mise

# Tools live in a fixed, world-readable location; the mise state and the
# caches (mise, uv for the Python tasks) go to /tmp so the image also works
# when the CI runs it with a non-root user. HOME is left alone: the Maven and
# npm tasks move it to the temp dir themselves when it isn't writable.
ENV MISE_DATA_DIR=/opt/mise/data \
    MISE_CACHE_DIR=/tmp/mise-cache \
    MISE_STATE_DIR=/tmp/mise-state \
    UV_CACHE_DIR=/tmp/uv-cache \
    PATH=/opt/mise/data/shims:$PATH

COPY --from=assemble /out/ /

# Tools are installed here, at build time, and never at run time.
RUN mise install --yes \
 && mise reshim \
 && rm -rf /tmp/mise-cache \
 && mise ls

LABEL org.opencontainers.image.title="ci-cd-functions" \
      org.opencontainers.image.description="mise tasks and tools of the ci-cd-functions stacks: ${STACKS}" \
      org.opencontainers.image.source="https://github.com/nzuguem/ci-cd-functions" \
      dev.cicdfn.stacks="${STACKS}"

WORKDIR /workspace
CMD ["bash"]
