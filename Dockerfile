ARG ALPINE_VERSION=latest\
    NODE_VERSION

FROM debian:13-slim AS cc

RUN apt-get update \
    && apt-get install -y --no-install-recommends libatomic1 libstdc++6

FROM tundrasoft/alpine:${ALPINE_VERSION} AS sym

# Triple COPY pattern for glibc compatibility:
# This pattern extracts glibc and loader libraries from Debian to ensure
# proper compatibility with Node's pre-built binaries which depend on glibc.
# Step 1: Extract ld-linux from Debian (dynamic linker)
COPY --from=cc --chown=root:root --chmod=755 /usr/lib/*-linux-gnu/ld-linux-* /usr/local/lib/

RUN mkdir -p /tmp/lib \
    && ln -s /usr/local/lib/ld-linux-* /tmp/lib/

FROM tundrasoft/alpine:${ALPINE_VERSION}

LABEL maintainer="Abhinav A V <36784+abhai2k@users.noreply.github.com>" \
      org.opencontainers.image.title="Node.js Runtime on Alpine Linux" \
      org.opencontainers.image.description="Lightweight Node.js runtime image built on Alpine Linux with S6 overlay, npm, and developer-friendly utilities" \
      org.opencontainers.image.vendor="TundraSoft" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.url="https://github.com/TundraSoft/node" \
      org.opencontainers.image.documentation="https://github.com/TundraSoft/node/blob/main/README.md" \
      org.opencontainers.image.source="https://github.com/TundraSoft/node.git"

ARG NODE_VERSION \
  TARGETPLATFORM

ENV NODE_VERSION=${NODE_VERSION}\
    NODE_ENV=production\
    NODE_OPTIONS=\
    NPM_CONFIG_CACHE=/npm-cache\
    NPM_CONFIG_UPDATE_NOTIFIER=false\
    DEBUG=\
    WATCH=\
    S6_CMD_WAIT_FOR_SERVICES_MAXTIME=0\
    S6_KILL_FINISH_MAXTIME=5000\
    FILE=\
    SCRIPT=\
    LD_LIBRARY_PATH="/usr/local/lib:/lib:/lib64"

# Service Supervision Configuration (S6 Overlay):
# S6_CMD_WAIT_FOR_SERVICES_MAXTIME=0: Infinite startup wait time - prevents premature service timeout.
# S6_KILL_FINISH_MAXTIME=5000: Grace period (milliseconds) for graceful shutdown before hard kill.

# Only these: the folder can also have OpenSSL and zlib for glibc, which would
# hide the musl ones that apk and wget use, through LD_LIBRARY_PATH. Node is C++
# and needs libstdc++, and since version 26 libatomic.
COPY --from=cc --chown=root:root --chmod=755 \
  /usr/lib/*-linux-gnu/ld-linux-* \
  /usr/lib/*-linux-gnu/libanl.so.1 \
  /usr/lib/*-linux-gnu/libc.so.6 \
  /usr/lib/*-linux-gnu/libdl.so.2 \
  /usr/lib/*-linux-gnu/libgcc_s.so.1 \
  /usr/lib/*-linux-gnu/libm.so.6 \
  /usr/lib/*-linux-gnu/libmvec.so.1 \
  /usr/lib/*-linux-gnu/libnsl.so.1 \
  /usr/lib/*-linux-gnu/libnss_*.so.2 \
  /usr/lib/*-linux-gnu/libpthread.so.0 \
  /usr/lib/*-linux-gnu/libresolv.so.2 \
  /usr/lib/*-linux-gnu/librt.so.1 \
  /usr/lib/*-linux-gnu/libutil.so.1 \
  /usr/lib/*-linux-gnu/libatomic.so.1* \
  /usr/lib/*-linux-gnu/libstdc++.so.6* \
  /usr/local/lib/
COPY --from=sym --chown=root:root --chmod=755 /tmp/lib /lib
COPY --from=sym --chown=root:root --chmod=755 /tmp/lib /lib64

# The base image is as old as the release archive of Alpine, so bring in the fixes since.
RUN set -eux; \
  apk upgrade --no-cache; \
  case "${TARGETPLATFORM}" in \
  "linux/amd64"|"linux/x86_64") export NODE_ARCH="x64" ;; \
  "linux/arm64"|"linux/arm/v8") export NODE_ARCH="arm64" ;; \
  "linux/arm/v7") echo "ERROR: This image does not support 32-bit ARM (armv7). Only x86_64 and arm64 are supported." && exit 1 ;; \
  *) echo "Unsupported platform: ${TARGETPLATFORM}" ; exit 1 ;; \
  esac; \
  wget -qO /tmp/node.tar.xz https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz; \
  tar -xJf /tmp/node.tar.xz -C /tmp; \
  NODE_SRC="/tmp/node-v${NODE_VERSION}-linux-${NODE_ARCH}"; \
  mv ${NODE_SRC}/bin/node /usr/local/bin/node; \
  mkdir -p /usr/local/lib/node_modules; \
  mv ${NODE_SRC}/lib/node_modules/npm /usr/local/lib/node_modules/npm; \
  ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm; \
  ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx; \
  mkdir -p ${NPM_CONFIG_CACHE}; \
  chmod 0755 /usr/local/bin/node; \
  setgroup /usr/local/bin/node ${NPM_CONFIG_CACHE}; \
  rm -rf /tmp/*;


COPY /rootfs /

# nosemgrep: dockerfile.security.missing-user.missing-user
HEALTHCHECK --interval=60s --timeout=10s --start-period=30s CMD ["/usr/bin/healthcheck.sh"]

WORKDIR /app
