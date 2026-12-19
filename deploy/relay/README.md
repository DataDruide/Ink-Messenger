# Self-hosted HTTPS relay

This deployment template terminates HTTPS/WSS in Caddy and keeps the
unencrypted relay listener on a private Compose network. It is a starting
point for self-hosting, not a production security certification or a live
deployment.

## Requirements

- Docker Engine with the Compose plugin
- A public DNS `A`/`AAAA` record for the relay domain pointing to the host
- Inbound TCP ports 80 and 443 allowed; UDP 443 is optional for HTTP/3
- A host firewall and operating-system update policy

## Start

From this directory, copy `.env.example` to `.env` and set a real domain and
ACME contact email. Do not commit `.env`. Then run:

```sh
docker compose up --build -d
docker compose logs -f
```

Caddy provisions and renews certificates automatically. The relay has no
published host port; only Caddy is exposed. Do not publish port 8080 or connect
other untrusted services to `relay_net`: the relay trusts forwarded client IPs
only because the supplied Compose topology places it behind Caddy.

The relay limits channel creation to 10 accepted requests per client IP per
minute, tracks at most 4096 client IPs, and caps request bodies at 1 KiB.
These are basic abuse controls, not a substitute for upstream DDoS protection,
monitoring, backups of operational configuration, or incident response.
Channel creation remains unauthenticated.

## Configure the app

Set the endpoint in each release build:

```sh
flutter build apk --dart-define=SHADOWSPEAK_RELAY_URL=https://relay.example.org
```

Use the equivalent `flutter build ios` command for iOS. Release builds reject
non-HTTPS relay URLs and no longer silently target localhost. Debug builds
retain the existing Android-emulator and local-machine defaults.

The relay retains channel and frame data in process memory, but the host and
proxy can observe client IPs, connection times, traffic size and frequency.
Review logs, host security, firewall rules, domain ownership, monitoring and
the current [threat model](../../docs/THREAT_MODEL.md) before using real data.
