# Docker Ansible Deployment

This directory contains Ansible scripts to install Docker on target hosts.

## Overview

Installs Docker Engine (Community) from the official Docker APT repository, along with the Docker CLI, containerd, Buildx and Compose plugins. The playbook configures the daemon (`/etc/docker/daemon.json`) and adds the specified users to the `docker` group so they can run Docker without sudo.

It also deploys **PostgreSQL**, **Papercut SMTP** and **Keycloak** (HTTPS with a self-signed certificate) as containers.

## Features

- Installs Docker Engine from the **official Docker repository** (not the older Ubuntu `docker.io` package)
- Installs Docker CLI, containerd, Buildx and Compose plugins
- Configures the Docker daemon via a templated `daemon.json` (log rotation, extensible with extra options)
- Adds configured users to the `docker` group
- Enables and starts the `docker` service
- Deploys PostgreSQL, Papercut SMTP and Keycloak as containers
- Generates a 5-year self-signed TLS certificate for Keycloak
- **Idempotent**: GPG key and repository are only added when missing

## Directory Structure

```
docker/
├── playbook.yml                  # Main playbook
├── requirements.yml              # Required Ansible collections
├── inventory/
│   └── hosts.yml                 # Inventory file
├── roles/
│   ├── docker/
│   │   ├── tasks/
│   │   │   └── main.yml          # Main installation tasks
│   │   ├── handlers/
│   │   │   └── main.yml          # Service handlers
│   │   ├── templates/
│   │   │   ├── daemon.json.j2    # Docker daemon configuration template
│   │   │   └── docker-api.conf.j2 # systemd drop-in for TCP API listeners
│   │   ├── vars/
│   │   │   └── main.yml          # Environment-specific variables
│   │   └── defaults/
│   │       └── main.yml          # Default variables
│   ├── postgres/
│   │   ├── tasks/main.yml        # PostgreSQL container
│   │   ├── handlers/main.yml
│   │   └── defaults/main.yml
│   ├── papercut_smtp/
│   │   ├── tasks/main.yml        # Papercut SMTP container
│   │   ├── handlers/main.yml
│   │   └── defaults/main.yml
│   └── keycloak/
│       ├── tasks/main.yml        # Keycloak container + TLS certificate
│       ├── handlers/main.yml
│       └── defaults/main.yml
├── vars-examples/
│   ├── development.yml           # Development environment example
│   └── production.yml            # Production environment example
├── ansible.cfg                   # Ansible configuration
├── install.sh                    # Installation script
├── validate.sh                   # Validation script
├── uninstall.sh                  # Uninstallation script
├── uninstall.yml                 # Uninstallation playbook
└── README.md                     # This file
```

## Prerequisites

- Ansible Core 2.15+ installed on the control machine (tested with 2.18)
- Ansible collections `community.docker`, `community.general` and `community.crypto`
  (`./install.sh` installs them automatically; otherwise run
  `ansible-galaxy collection install -r requirements.yml`)
- Target hosts running Ubuntu/Debian (tested on Ubuntu 20.04+)
- SSH access to target hosts with sudo privileges
- Python 3 installed on target hosts
- Internet access from the target hosts (to reach `download.docker.com`)

## Quick Start

1. **Configure Inventory**: Edit `inventory/hosts.yml` with your server details:
   ```yaml
   all:
     children:
       docker_servers:
         hosts:
           docker-server:
             ansible_host: 192.168.56.10
   ```

2. **Test Connectivity**:
   ```bash
   ansible -i inventory/hosts.yml docker_servers -m ping
   ```

3. **Install Docker**:
   ```bash
   ./install.sh
   # or directly:
   ansible-playbook -i inventory/hosts.yml playbook.yml
   ```

4. **Verify Installation**:
   ```bash
   ssh user@192.168.56.10 'docker --version && docker run hello-world'
   ```

## Configuration

### Common Configuration Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `docker_repo_url` | "https://download.docker.com/linux/ubuntu" | Docker APT repository URL |
| `docker_gpg_key_url` | "https://download.docker.com/linux/ubuntu/gpg" | Docker GPG key URL |
| `docker_apt_arch` | auto-detected | Package architecture (amd64/arm64) |
| `docker_users` | ["user"] | Users added to the docker group |
| `docker_log_driver` | "json-file" | Default log driver |
| `docker_log_max_size` | "10m" | Max size of a container log file |
| `docker_log_max_file` | "3" | Number of rotated log files |
| `docker_extra_config` | "" | Extra raw JSON merged into daemon.json |
| `docker_api_hosts` | [] | Daemon `-H` listeners (e.g. `tcp://0.0.0.0:2375`); empty = unix socket only |
| `docker_api_firewall_sources` | [] | ufw source CIDRs allowed to reach the Docker API |
| `docker_firewall_allow_ports` | [] | Extra ufw allowances for published container ports (e.g. `5432/tcp`) |

### Remote Docker API access

By default the daemon only listens on the local unix socket. To use the API from
another machine (e.g. your host against a VirtualBox VM), enable a TCP listener:

```yaml
docker_api_hosts:
  - "unix:///var/run/docker.sock"
  - "tcp://0.0.0.0:2375"
docker_api_firewall_sources:
  - "192.168.56.0/24"   # restrict to trusted networks
```

The role installs a systemd drop-in (`/etc/systemd/system/docker.service.d/docker-api.conf`)
that overrides `ExecStart` with the configured `-H` flags, and opens port 2375 in
ufw **only** for the listed source CIDRs.

> **Warning:** port 2375 is unauthenticated and unencrypted — anyone who can reach it has
> root-equivalent control over the host. Only use it on trusted/isolated networks
> (lab VMs, host-only adapters). For anything shared, use 2376 with TLS
> (`dockerd --tlsverify` + CA/client certs) instead.

Verify from your machine:

```bash
nc -vz 192.168.56.10 2375
curl http://192.168.56.10:2375/version
```

### Customization

Override default variables in `roles/docker/vars/main.yml` or pass them during playbook execution:

```bash
ansible-playbook -i inventory/hosts.yml playbook.yml \
  -e "docker_log_max_size=50m" \
  -e 'docker_users=["user","deploy"]'
```

To add extra daemon options (registry mirrors, insecure registries, ...), use `docker_extra_config` — the value is inserted raw into the JSON, so include the leading comma:

```yaml
docker_extra_config: ', "registry-mirrors": ["https://mirror.example.com"], "insecure-registries": ["192.168.56.10:5000"]'
```

## PostgreSQL

The playbook also deploys a PostgreSQL container (role `postgres`) that is published on all host interfaces, so it is reachable from your machine at `192.168.56.10:5432`.

| Variable | Default | Description |
|----------|---------|-------------|
| `postgres_image` | "postgres:17" | Container image |
| `postgres_container_name` | "postgres" | Container name |
| `postgres_port` | 5432 | Host port to publish |
| `postgres_bind_address` | "0.0.0.0" | Address to bind the published port |
| `postgres_db` | "appdb" | Database created on first start |
| `postgres_user` | "postgres" | Superuser name |
| `postgres_password` | "postgres" | Superuser password |
| `postgres_data_dir` | "/opt/postgres/data" | Host directory for data persistence |
| `postgres_restart_policy` | "unless-stopped" | Container restart policy |

Override credentials/ports the same way as Docker variables:

```bash
ansible-playbook -i inventory/hosts.yml playbook.yml \
  -e 'postgres_password=secret' -e postgres_port=5433
```

Connect from your machine (e.g. with `psql`):

```bash
psql -h 192.168.56.10 -p 5432 -U postgres -d appdb
```

Data survives container restarts and reboots via the bind mount at `/opt/postgres/data`.

## Papercut SMTP

The playbook also deploys a [Papercut SMTP](https://www.papercut-smtp.com/) container (role `papercut_smtp`) — a development SMTP server that catches outgoing emails and displays them in a web console, never delivering them anywhere. The console is published on all host interfaces, so it is reachable from your machine at `http://192.168.56.10:8080`.

| Variable | Default | Description |
|----------|---------|-------------|
| `papercut_smtp_image` | "changemakerstudiosus/papercut-smtp:latest" | Container image |
| `papercut_smtp_container_name` | "papercut-smtp" | Container name |
| `papercut_smtp_console_port` | 8080 | Host port for the web console |
| `papercut_smtp_smtp_port` | 2525 | Host port for the SMTP listener |
| `papercut_smtp_bind_address` | "0.0.0.0" | Address to bind the published ports |
| `papercut_smtp_restart_policy` | "unless-stopped" | Container restart policy |

Point your application's SMTP settings at `192.168.56.10:2525` and open the console at:

```
http://192.168.56.10:8080
```

Override ports the same way as Docker variables:

```bash
ansible-playbook -i inventory/hosts.yml playbook.yml \
  -e papercut_smtp_console_port=8081 -e papercut_smtp_smtp_port=2526
```

### Using Papercut SMTP from your applications

Papercut is a **catch-all dev SMTP server**: any email your app sends to it is captured and shown in the web console — it is **never delivered** to real recipients. That makes it safe to use with any from/to addresses, including fake ones.

**Connection settings** (no authentication, no TLS — plain SMTP):

| Setting | Value |
|---------|-------|
| Host | `192.168.56.10` (the docker server) |
| Port | `2525` |
| Username | *(empty — no auth required)* |
| Password | *(empty — no auth required)* |
| Encryption / SSL | None / plain SMTP (do **not** enable SSL or STARTTLS) |
| From / To addresses | Anything — emails are never delivered |

**Environment variables** (the most common way to wire it up):

```bash
SMTP_HOST=192.168.56.10
SMTP_PORT=2525
SMTP_USER=            # leave empty
SMTP_PASSWORD=        # leave empty
SMTP_TLS=none         # or SMTP_SECURE=false, depending on your framework
```

**Spring Boot** (`application.yml`):

```yaml
spring:
  mail:
    host: 192.168.56.10
    port: 2525
    username:        # not needed
    password:        # not needed
    properties:
      mail:
        smtp:
          auth: false
          starttls:
            enable: false
```

**Node.js (Nodemailer):**

```js
const transporter = nodemailer.createTransport({
  host: "192.168.56.10",
  port: 2525,
  secure: false,      // no TLS
  // no auth needed
});
```

**Python (smtplib):**

```python
import smtplib
from email.message import EmailMessage

msg = EmailMessage()
msg["From"] = "dev@example.com"
msg["To"] = "test@example.com"
msg["Subject"] = "Hello Papercut"
msg.set_content("Test email")

with smtplib.SMTP("192.168.56.10", 2525) as smtp:
    smtp.send_message(msg)
```

**.NET (`appsettings.json`):**

```json
{
  "Smtp": {
    "Host": "192.168.56.10",
    "Port": 2525,
    "Username": "",
    "Password": ""
  }
}
```

**PHP (php.ini / Symfony Mailer / Laravel):**

```ini
SMTP = 192.168.56.10
smtp_port = 2525
sendmail_from = dev@example.com
```

```yaml
# Laravel .env
MAIL_MAILER=smtp
MAIL_HOST=192.168.56.10
MAIL_PORT=2525
MAIL_USERNAME=null
MAIL_PASSWORD=null
MAIL_ENCRYPTION=null
```

**Quick manual test** from your machine:

```bash
printf 'EHLO test\r\nMAIL FROM:<dev@example.com>\r\nRCPT TO:<you@example.com>\r\nDATA\r\nSubject: Test\r\n\r\nHello!\r\n.\r\nQUIT\r\n' \
  | nc -w 5 192.168.56.10 2525
```

Then open the console at `http://192.168.56.10:8080` — the message appears instantly. The console also exposes a JSON API for automated checks:

```bash
curl http://192.168.56.10:8080/api/messages
```

> **Note:** Papercut is for development only. Emails are stored in the container's memory/disk and never relayed anywhere — do not use it as a production mail server.

## Keycloak

The playbook deploys [Keycloak](https://www.keycloak.org/) (role `keycloak`) over **HTTPS only**,
using a self-signed certificate generated on the target. The console is published on all host
interfaces at `https://192.168.56.10:8443`.

| Variable | Default | Description |
|----------|---------|-------------|
| `keycloak_image` | "quay.io/keycloak/keycloak:26.8.2" | Container image |
| `keycloak_container_name` | "keycloak" | Container name |
| `keycloak_https_port` | 8443 | Host port for HTTPS |
| `keycloak_http_enabled` | false | Also serve plain HTTP |
| `keycloak_http_port` | 8080 | Host port for HTTP (when enabled) |
| `keycloak_bind_address` | "0.0.0.0" | Address to bind the published ports |
| `keycloak_hostname` | `https://<server-ip>:8443` | Public URL for issuer/redirect URLs (`""` = derive from the request) |
| `keycloak_admin_user` | "admin" | Bootstrap admin username |
| `keycloak_admin_password` | "admin" | Bootstrap admin password |
| `keycloak_data_dir` | "/opt/keycloak/data" | Host directory for the embedded H2 database |
| `keycloak_certs_dir` | "/opt/keycloak/certs" | Host directory for the TLS material |
| `keycloak_tls_validity_days` | 1825 | Certificate validity in days (5 years) |
| `keycloak_tls_key_size` | 4096 | RSA key size |
| `keycloak_tls_common_name` | server IP | Certificate `commonName` |
| `keycloak_tls_organization` | "Staging" | Certificate `organizationName` |
| `keycloak_tls_country` | "FR" | Certificate `countryName` |
| `keycloak_tls_alt_names` | localhost + all host IPs | Subject Alternative Names |
| `keycloak_tls_extra_alt_names` | [] | Extra SANs (e.g. `DNS:keycloak.lab`) |
| `keycloak_tls_force_regenerate` | false | Regenerate key + certificate on the next run |
| `keycloak_env_extra` | {} | Extra environment variables merged into the container |
| `keycloak_restart_policy` | "unless-stopped" | Container restart policy |

Override credentials/ports like the other roles:

```bash
ansible-playbook -i inventory/hosts.yml playbook.yml \
  -e keycloak_admin_password=secret -e keycloak_https_port=9443
```

### Self-signed TLS certificate

The role generates the TLS material on the target with `community.crypto`:

- `/opt/keycloak/certs/tls.key` — RSA 4096 private key, owned by uid/gid 1000 (the container user)
- `/opt/keycloak/certs/tls.crt` — self-signed certificate, **valid 1825 days (5 years)**
- `/opt/keycloak/certs/tls.csr` — the signing request (no secret, kept for reference)

The SANs include `localhost`, the inventory hostname and **every IPv4 address of the host**, so
the certificate is valid whether you reach Keycloak through the host-only, NAT or loopback
interface. Generation is idempotent: the certificate is only recreated when its properties
(subject, SANs, key size, ...) change — not on every playbook run.

To force a brand-new certificate (e.g. renewal before expiry):

```bash
ansible-playbook -i inventory/hosts.yml playbook.yml -e keycloak_tls_force_regenerate=true
```

Check the certificate on the target:

```bash
openssl x509 -in /opt/keycloak/certs/tls.crt -noout -subject -dates -ext subjectAltName
```

### Using the certificate from your machine

Download it and trust it for a single request (the SAN includes the server IP, so no
`--resolve` trick is needed):

```bash
scp user@192.168.56.10:/opt/keycloak/certs/tls.crt ./keycloak.crt
curl --cacert ./keycloak.crt https://192.168.56.10:8443/realms/master
```

Browsers keep warning until you import `keycloak.crt` into the trust store; for a quick dev check
use `curl -k` or "Advanced → Proceed". The admin console is at:

```
https://192.168.56.10:8443/admin
```

### Persistence and database

Keycloak uses its embedded H2 `dev-file` database stored in `/opt/keycloak/data`, so realms,
users and clients survive container restarts and reboots. That is fine for staging, not for
production. To reuse the PostgreSQL container deployed by this playbook, point Keycloak at it
with `keycloak_env_extra` (the database must already exist):

```yaml
keycloak_env_extra:
  KC_DB: postgres
  KC_DB_URL: "jdbc:postgresql://192.168.56.10:5432/keycloak"
  KC_DB_USERNAME: postgres
  KC_DB_PASSWORD: postgres
```

> Keycloak must be able to reach the host address from inside its container; with the default
> bridge network the published host port is the simplest route.

## Network Ports

The PostgreSQL container publishes port **5432** on all host interfaces (`0.0.0.0:5432 -> 5432`). The Papercut SMTP container publishes **8080** (web console) and **2525** (SMTP) on all host interfaces. The Keycloak container publishes **8443** (HTTPS) on all host interfaces. Other published container ports (`-p` / `ports:`) should be opened in the firewall as needed.

## Service Management

```bash
# Check status
sudo systemctl status docker

# Restart
sudo systemctl restart docker

# Logs
journalctl -u docker -f
```

### Verify Docker works

```bash
# Run without sudo (requires membership in the docker group; re-login after first playbook run)
docker run hello-world
```

## Troubleshooting

1. **`permission denied` on docker CLI**: the user must be in the `docker` group — log out and back in after the playbook ran (`groups` to verify).
2. **Repository GPG errors**: check `/etc/apt/keyrings/docker.asc` exists and `apt update` succeeds on the target.
3. **Old docker.io installed**: the playbook installs `docker-ce` from Docker's repo; remove `docker.io` manually if it conflicts.

### Verification Commands

```bash
docker --version
docker compose version
sudo systemctl status docker
docker info | grep -A2 "Log Driver"
```

## Support

For issues related to:
- **Ansible deployment**: Check this README and Ansible documentation
- **Docker configuration**: Refer to [Docker Documentation](https://docs.docker.com/engine/install/ubuntu/)

## License

This Ansible configuration is provided under the Apache License 2.0, same as the main repository.
