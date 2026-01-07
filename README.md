# Traefik + Laravel Sail Multi-Project Setup

Run multiple Laravel Sail projects simultaneously without port conflicts using Traefik as a reverse proxy.

## Features

- Multiple projects on standard HTTP/HTTPS ports (80/443)
- Automatic HTTPS with locally-trusted certificates (mkcert)
- HTTP to HTTPS redirect
- Centralized port and domain management
- Mailpit, Vite HMR, and Laravel Reverb support
- Isolated databases per project (no DNS collision)

## Four easy steps
1. Pull and start Traefik from this repo 
2. Add a project by running `traefik.sh`
3. Add generated variables to project's environment
4. Add compose.override.yaml to project

No editing Laravel Sail's generated files, safe to update Sail as needed.

## Prerequisites

- Docker & Docker Compose
- [mkcert](https://github.com/FiloSottile/mkcert) for local HTTPS

```bash
brew install mkcert
mkcert -install
```

## Initial Setup

### 1. Setup Traefik

```bash
git clone git@github.com:michaelsluijmer/sail-with-traefik.git
cd traefik-with-sail
docker network create traefik
docker compose up -d
```

### 2. Verify

- Dashboard: http://localhost:8080

## Project Management

Use `traefik.sh` to manage projects, ports, and domains.

### Add a new project

```bash
# With default domain (project.test)
./traefik.sh add myproject

# With custom domains
./traefik.sh add myproject myproject.test api.myproject.test
```

### List all projects

```bash
./traefik.sh list
```

### Show project details

```bash
./traefik.sh show myproject
```

### Add/remove domains

```bash
./traefik.sh domain add myproject admin.myproject.test
./traefik.sh domain remove myproject admin.myproject.test
```

### Remove a project

```bash
./traefik.sh remove myproject
```

### Regenerate certificates

```bash
./traefik.sh certs
```

## Per-Project Configuration

### 1. Update `.env`

Add the forwarded ports from `./traefik.sh show <project>`:

```env
FORWARD_DB_PORT=3307
FORWARD_REDIS_PORT=6380
```

Configure trusted proxy (for HTTPS detection):

Add to `bootstrap/app.php`:

```php
$middleware->trustProxies(at: env('APP_ENV') === 'local' ? '*' : '127.0.0.1');

# Keep in mind any other trusted proxies you may have configured for production.
```

For Vite HMR:

```env
VITE_HOST=PROJECTNAME.test
VITE_PORT=5173
```

For Laravel Reverb:

```env
REVERB_HOST=PROJECTNAME.test
REVERB_PORT=6001
REVERB_SCHEME=https

VITE_REVERB_APP_KEY="${REVERB_APP_KEY}"
VITE_REVERB_HOST="${REVERB_HOST}"
VITE_REVERB_PORT="${REVERB_PORT}"
VITE_REVERB_SCHEME="${REVERB_SCHEME}"
```

### 2. Create `compose.override.yaml`

The latest versions of Docker use `compose.yaml` and thus you should use `compose.override.yaml`. If you're still rocking an older version with `docker-compose.yaml`, you can use `docker-compose.override.yaml` instead.

#### Basic (app + mailpit):

```yaml
services:
  laravel.test:
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.PROJECTNAME.rule=Host(`PROJECTNAME.test`)"
      - "traefik.http.routers.PROJECTNAME.tls=true"
      - "traefik.http.routers.PROJECTNAME.entrypoints=websecure"
      - "traefik.http.routers.PROJECTNAME.service=PROJECTNAME"
      - "traefik.http.services.PROJECTNAME.loadbalancer.server.port=80"
      - "traefik.docker.network=traefik"
    networks:
      - traefik
    ports: !reset []

  mailpit:
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.PROJECTNAME-mail.rule=Host(`PROJECTNAME.test`)"
      - "traefik.http.routers.PROJECTNAME-mail.tls=true"
      - "traefik.http.routers.PROJECTNAME-mail.entrypoints=mailpit"
      - "traefik.http.routers.PROJECTNAME-mail.service=PROJECTNAME-mail"
      - "traefik.http.services.PROJECTNAME-mail.loadbalancer.server.port=8025"
      - "traefik.docker.network=traefik"
    networks:
      - traefik
    ports: !reset []

networks:
  traefik:
    external: true
```

#### Full (app + mailpit + Vite + Reverb):

Note: when multiple services are defined on one container, you must explicitly link each router to its service.

```yaml
services:
  laravel.test:
    labels:
      - "traefik.enable=true"
      # Main app
      - "traefik.http.routers.PROJECTNAME.rule=Host(`PROJECTNAME.test`)"
      - "traefik.http.routers.PROJECTNAME.tls=true"
      - "traefik.http.routers.PROJECTNAME.entrypoints=websecure"
      - "traefik.http.routers.PROJECTNAME.service=PROJECTNAME"
      - "traefik.http.services.PROJECTNAME.loadbalancer.server.port=80"
      # Vite HMR
      - "traefik.http.routers.PROJECTNAME-vite.rule=Host(`PROJECTNAME.test`)"
      - "traefik.http.routers.PROJECTNAME-vite.tls=true"
      - "traefik.http.routers.PROJECTNAME-vite.entrypoints=vite"
      - "traefik.http.routers.PROJECTNAME-vite.service=PROJECTNAME-vite"
      - "traefik.http.services.PROJECTNAME-vite.loadbalancer.server.port=5173"
      # Reverb WebSockets
      - "traefik.http.routers.PROJECTNAME-reverb.rule=Host(`PROJECTNAME.test`)"
      - "traefik.http.routers.PROJECTNAME-reverb.tls=true"
      - "traefik.http.routers.PROJECTNAME-reverb.entrypoints=reverb"
      - "traefik.http.routers.PROJECTNAME-reverb.service=PROJECTNAME-reverb"
      - "traefik.http.services.PROJECTNAME-reverb.loadbalancer.server.port=8080"
      - "traefik.docker.network=traefik"
    networks:
      - traefik
    ports: !reset []

  mailpit:
    labels:
      - "traefik.enable=true"
      - "traefik.http.routers.PROJECTNAME-mail.rule=Host(`PROJECTNAME.test`)"
      - "traefik.http.routers.PROJECTNAME-mail.tls=true"
      - "traefik.http.routers.PROJECTNAME-mail.entrypoints=mailpit"
      - "traefik.http.services.PROJECTNAME-mail.loadbalancer.server.port=8025"
      - "traefik.docker.network=traefik"
    networks:
      - traefik
    ports: !reset []

networks:
  traefik:
    external: true
```

Replace `PROJECTNAME` with your project identifier.

> **Note**: The `.service=` labels explicitly link each router to its service. While technically optional when a container has only one service, we include them in both examples for consistency and to make upgrading from Basic to Full seamless.

### 3. Add DNS entry

Add to `/etc/hosts`:

```
127.0.0.1 PROJECTNAME.test
```

### 4. Start the project

```bash
sail up -d
```

## Ports Overview

| Port | Service | Entrypoint |
|------|---------|------------|
| 80 | HTTP (redirects to 443) | web |
| 443 | HTTPS | websecure |
| 5173 | Vite HMR | vite |
| 6001 | Laravel Reverb | reverb |
| 8025 | Mailpit | mailpit |
| 8080 | Traefik Dashboard | - |

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                       traefik network                           │
├─────────────────────────────────────────────────────────────────┤
│  traefik (reverse proxy)                                        │
│    :443  (websecure) ──► laravel.test :80                       │
│    :5173 (vite)      ──► laravel.test :5173                     │
│    :6001 (reverb)    ──► laravel.test :8080                     │
│    :8025 (mailpit)   ──► mailpit :8025                          │
└─────────────────────────────────────────────────────────────────┘
                                │
        ┌───────────────────────┼───────────────────────┐
        ▼                       ▼                       ▼
┌──────────────────┐ ┌──────────────────┐ ┌──────────────────┐
│  streamgap_sail  │ │  medvak_sail     │ │  rbgeo_sail      │
├──────────────────┤ ├──────────────────┤ ├──────────────────┤
│  laravel.test    │ │  laravel.test    │ │  laravel.test    │
│  mysql (isolated)│ │  mysql (isolated)│ │  mysql (isolated)│
│  redis (isolated)│ │  redis (isolated)│ │  redis (isolated)│
│  mailpit         │ │  mailpit         │ │  mailpit         │
└──────────────────┘ └──────────────────┘ └──────────────────┘

Each project's internal services are isolated on their own sail network.
Only laravel.test and mailpit join both networks (sail + traefik).
```

## Access

| Service | URL |
|---------|-----|
| App | https://PROJECTNAME.test |
| Vite | https://PROJECTNAME.test:5173 |
| Reverb | wss://PROJECTNAME.test:6001 |
| Mailpit | https://PROJECTNAME.test:8025 |
| Traefik Dashboard | http://localhost:8080 |
| MySQL | localhost:FORWARD_DB_PORT |
| Redis | localhost:FORWARD_REDIS_PORT |

## File Structure

```
~/traefik/
├── compose.yaml        # Traefik container configuration
├── traefik.yml         # Traefik static configuration
├── dynamic/
│   └── tls.yml         # TLS certificate configuration
├── certs/
│   ├── wildcard.pem    # Generated certificate
│   └── wildcard-key.pem
├── ports.yml           # Project registry (ports + domains)
├── traefik.sh            # Management script
└── README.md
```

## Troubleshooting

### Certificate not trusted

Ensure mkcert CA is installed:

```bash
mkcert -install
```

Then regenerate certificates:

```bash
./traefik.sh certs
```

### Port already in use

Check which project is using the port:

```bash
./traefik.sh list
docker ps --format "table {{.Names}}\t{{.Ports}}"
```

### Container can't connect to traefik network

Ensure the network exists:

```bash
docker network ls | grep traefik
```

### Database connection issues

Each project should use its own isolated `sail` network for internal services. Verify the override only adds `laravel.test` and `mailpit` to the `traefik` network - not `mysql` or `redis`.

### Mixed content / HTTP URLs on HTTPS site

Laravel needs to trust the Traefik proxy. Add to `bootstrap/app.php`:

```php
$middleware->trustProxies(at: env('APP_ENV') === 'local' ? '*' : '127.0.0.1');
```

### Vite HMR not working

Ensure your `vite.config.js` has the correct server configuration:

```js
export default defineConfig({
    server: {
        host: '0.0.0.0',
        hmr: {
            host: 'PROJECTNAME.test',
        },
    },
});
```

And in `.env`:

```env
VITE_HOST=PROJECTNAME.test
VITE_PORT=5173
```

### Reverb WebSocket connection failed

Check that Reverb is configured for HTTPS:

```env
REVERB_HOST=PROJECTNAME.test
REVERB_PORT=6001
REVERB_SCHEME=https
```

### Changes not reflecting

Restart the project:

```bash
sail down && sail up -d
```

For Traefik config changes:

```bash
cd ~/traefik && docker compose restart
```

---

## Got Ideas? Found a Bug? Let's Chat!

This setup was born out of my own frustration with juggling multiple Laravel Sail projects. If it helped you too, that's awesome!

But hey, I'm sure there's room for improvement. So if you:

- Found a bug that's driving you crazy
- Have an idea that would make this even better
- Discovered a neat trick worth sharing
- Just want to say hi

Don't be a stranger! Open an issue, submit a PR, or reach out directly. I'd love to hear from you.

Happy coding! 🚀

— Michael
