FROM rust:1-slim-bookworm AS builder
WORKDIR /src
COPY Cargo.toml Cargo.lock baseCharts.json ./
RUN mkdir -p src && printf 'fn main() {}\n' > src/main.rs \
    && cargo build --release \
    && rm -rf src
COPY src ./src
RUN touch src/main.rs && cargo build --release

FROM debian:bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=builder /src/target/release/uli-online-server /usr/local/bin/uli-online-server
ENV PORT=2567 DATA_DIR=/app/data
EXPOSE 2567
CMD ["uli-online-server"]
