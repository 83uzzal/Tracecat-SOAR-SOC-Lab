# Tracecat SOAR SOC Lab

A portable deployment toolkit for running Tracecat as a
Security Orchestration, Automation and Response (SOAR)
platform in a security lab.

## Project Goals

- Simplify Tracecat deployment on Ubuntu.
- Generate deployment secrets automatically.
- Apply secure Docker port bindings.
- Keep PostgreSQL, Redis and internal services private.
- Support isolated Tracecat cluster deployments.
- Avoid modifying existing Docker projects and volumes.
- Provide setup, status, logs and maintenance scripts.

## Supported Environment

- Ubuntu 22.04 LTS or newer
- Docker Engine
- Docker Compose plugin
- Git, curl, OpenSSL and Python 3
- Recommended RAM: 8 GiB or more
- Recommended free disk: 30 GiB or more

## Installation


Run the preparation installer:

```bash
chmod +x setup.sh
./setup.sh
```

## Security

- Generated secrets must never be committed.
- Internal services should bind to localhost.
- Public access should be restricted to the selected host IP.
- Existing Docker projects and volumes must be preserved.

## Project Status

Installer preparation milestone. Container deployment,
health checks and maintenance workflows are not yet implemented.

## License

MIT
