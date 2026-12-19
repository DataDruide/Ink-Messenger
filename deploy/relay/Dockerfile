FROM rust:1.99-bookworm AS build
WORKDIR /workspace
COPY . .
RUN cargo build --locked --release -p shadowspeak-relay

FROM debian:bookworm-slim
RUN useradd --system --uid 10001 --no-create-home relay
COPY --from=build --chown=10001:10001 \
  /workspace/target/release/shadowspeak-relay /usr/local/bin/shadowspeak-relay
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/shadowspeak-relay"]
