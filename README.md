# Tracecat SOAR SOC Lab

A security-focused preparation toolkit for setting up an
isolated Tracecat SOAR environment on Ubuntu.

## Project Goals

- Prepare an isolated Tracecat installation environment.
- Pin the deployment to a verified upstream Tracecat commit.
- Generate independent deployment secrets automatically.
- Configure security-focused Docker Compose port bindings.
- Keep databases and internal services private.
- Avoid modifying existing Docker projects and volumes.

## Supported Environment

- Ubuntu 22.04 LTS or newer
- Docker Engine
- Docker Compose plugin
- Git, curl and Python 3
- Recommended RAM: 8 GiB or more
- Recommended free disk: 30 GiB or more

## Installation

Run the preparation installer:

```bash
chmod +x setup.sh
./setup.sh
```

The installer prepares an isolated installation directory,
clones the pinned Tracecat source, generates a private
environment configuration and installs the selected
security-focused Compose override.

**This preparation milestone does not start or modify
Docker containers.**

## Security

- Generated secrets must never be committed.
- Internal services should bind to localhost.
- Public access should be restricted to the selected host IP.
- Existing Docker projects, containers and volumes must be preserved.
- The installer must not overwrite an existing installation directory.

## Project Status

Preparation milestone.

Actual container deployment, health checks, update workflows
and maintenance automation are not yet implemented.

## License

MIT
