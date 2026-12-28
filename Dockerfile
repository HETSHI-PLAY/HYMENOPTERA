# ---- Build stage ----
FROM rust:1-bookworm AS builder

WORKDIR /app

RUN apt-get update && \
    apt-get install -y --no-install-recommends lld clang && \
    rm -rf /var/lib/apt/lists/*
ENV RUSTFLAGS="-C linker=clang -C link-arg=-fuse-ld=lld" \
    CARGO_PROFILE_RELEASE_DEBUG=0 \
    CARGO_INCREMENTAL=0
ARG RUST_BUILD_JOBS=""

# Step A: Compile & cache third-party dependencies separately from app source
COPY Cargo.toml Cargo.lock ./
RUN mkdir -p src && \
    printf 'fn main() {}\n' > src/main.rs && \
    printf '' > src/lib.rs && \
    env ${RUST_BUILD_JOBS:+CARGO_BUILD_JOBS="$RUST_BUILD_JOBS"} cargo build --release --locked && \
    rm -rf src target/release/hymenoptera target/release/deps/libapp* target/release/deps/hymenoptera* target/release/.fingerprint/hymenoptera-* target/release/.fingerprint/app-*

# Step B: Compile only app & hymenoptera using cached dependencies
COPY src ./src
COPY database ./database
RUN touch src/main.rs src/lib.rs && \
    env ${RUST_BUILD_JOBS:+CARGO_BUILD_JOBS="$RUST_BUILD_JOBS"} cargo build --release --locked && \
    cp target/release/hymenoptera /tmp/hymenoptera

# ---- Runtime stage ----
FROM debian:bookworm-slim

RUN apt-get update && \
    apt-get install -y --no-install-recommends ca-certificates curl && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY --from=builder /tmp/hymenoptera /usr/local/bin/hymenoptera
COPY public ./public

ENV APP_NAME="HYMENOPTERA" \
    APP_ENV=production \
    APP_DEBUG=false \
    HOST=0.0.0.0 \
    PORT=9999 \
    SERVER_HOST=0.0.0.0 \
    SERVER_PORT=9999 \
    DATA_DIR=/app/data

RUN chmod 0755 /usr/local/bin/hymenoptera && mkdir -p /app/data && chown -R nobody:nogroup /app

USER nobody
EXPOSE 9999

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:9999/healthz || exit 1

CMD ["hymenoptera"]
