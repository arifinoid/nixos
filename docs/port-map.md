# VPS Port Map

Host: `vps` (Sumopod/Hermes, Tencent Cloud) — public IP `43.173.26.172`.
Last verified live: **2026-12-27** (`ss -tlnp` on the host, cross-checked against
`nix/modules/nixos/vps-*.nix`).

This is the single place to check before choosing a port for a new app or
service. Picking a port without checking here is what made the Scholaris deploy
crash-loop (see [Known pitfalls](#known-pitfalls)).

## Listening ports

| Port | Bind | Service | Domain / path | Defined in |
|---|---|---|---|---|
| 22 | 0.0.0.0 | sshd | — | `vps-ssh.nix` |
| 80 | 0.0.0.0 | nginx | all vhosts | `vps-web.nix`, others |
| 443 | 0.0.0.0 | nginx | all vhosts | `vps-web.nix`, others |
| 3000 | 0.0.0.0 | jobhooker (Bun) | `jobhooker.arifinoid.web.id` | `vps-web.nix` |
| 3001 | 0.0.0.0 | nata-api | `nata.arifinoid.web.id` | `vps-nata.nix` |
| 3002 | * | adl-web (Next.js) | `adl.arifinoid.web.id/` | `vps-adl.nix` |
| 3998 | * | icm-sync-api | `icm.arifinoid.web.id` | `vps-icm-sync.nix` |
| 5432 | 127.0.0.1 | PostgreSQL 17 | local only | `vps-enggeek.nix`, `vps-scholaris.nix` |
| 8000 | 0.0.0.0 | adl-api (Bun) | `adl.arifinoid.web.id/api` | `vps-adl.nix` |
| 8080 | 127.0.0.1 | ask-api (uvicorn) | `arifinoid.web.id/{health,v1,docs}` | `vps-ask-api.nix` |
| 8081 | 0.0.0.0 | adl-file-service | — | `vps-adl.nix` |
| 8082 | 127.0.0.1 | goatcounter | stats host | `vps-aksaraku.nix` |
| 8083 | * | eng-geek (Go) | `enggeek.arifinoid.web.id` | `vps-enggeek.nix` |
| 8085 | 127.0.0.1 | scholaris-api | `scholaris.arifinoid.web.id` | `vps-scholaris.nix` |
| 9000 | 127.0.0.1 | MinIO API | scholaris storage (not proxied) | `scholaris` flake module |
| 9001 | 127.0.0.1 | MinIO console | local only (not proxied) | `scholaris` flake module |
| 20128 | 127.0.0.1 | nine-router (next-server) | LLM gateway (not proxied) | `vps-packages.nix` |

`*` = both IPv4 and IPv6, all interfaces.

### Not in the table

- `scholaris-queue` / `scholaris-migrate` / `*-migrate` / backup units are
  oneshot workers — no listener.
- Agent CLIs (opencode, etc.) may open ephemeral local ports; they are not
  service ports and do not need allocation.
- Anything deployed imperatively (outside the flake) will not appear in the
  Nix modules. Always confirm with `ss` on the host before trusting this table.

## Firewall

`networking.firewall.allowedTCPPorts` is **22, 80, 443 only**
(`vps-networking.nix`). Everything else is unreachable from the public
internet even when bound to `0.0.0.0`. Prefer `127.0.0.1` binds plus an nginx
vhost anyway — it keeps the public surface minimal and gives you TLS/ACME.

## Allocation rules

1. **Check this table, then check the live host** (see below). A port absent
   from the table may still be taken by an imperative service.
2. New app ports: use the `8xxx` range and pick a gap. `8080`–`8085` are all
   taken; `8086`+ is free as of the last verification.
3. Web frontends currently use `3000`–`3002`; APIs use `8000`/`8080`–`8085`.
   Keep new picks clear of both ranges unless there is a reason.
4. Do **not** reuse: `22`, `80`, `443`, `5432`, `9000`, `9001`, `20128`,
   `3000`–`3002`, `3998`, `8000`, `8080`–`8085`.
5. Bind to `127.0.0.1` unless the app must be reached directly (then it still
   needs a firewall port). Put it behind nginx like the others.

## Before picking a port

```bash
# 1. What is actually listening on the host right now?
ssh root@43.173.26.172 'ss -tlnp'

# 2. What do the Nix modules declare?
grep -rn --include="*.nix" -E 'port *=|PORT|proxyPass' nix/modules/nixos/

# 3. Any nginx vhost already pointing at that port?
grep -rn --include="*.nix" -E 'virtualHosts|proxyPass' nix/modules/nixos/
```

If all three are clear, the port is free. Update this file in the same change
that introduces the service.

## Known pitfalls

- **The 8080 conflict (Scholaris, 2026-12-24).** `vps-scholaris.nix` shipped
  with the comment “8080 is taken by the eng-geek uvicorn app”. That was wrong:
  **ask-api** owns `127.0.0.1:8080`; eng-geek is on `8083` and is a Go binary,
  not uvicorn. The comment has been corrected. Lesson: verify with `ss`, not
  with code comments.
- **Process name ≠ service name.** `nine-router` shows up as
  `next-server (v16.3.4)` in `ss`; eng-geek shows up as `server`. Match by
  port, not by process name.
- **Config comments rot.** This file is the source of truth; if it and a code
  comment disagree, trust `ss` and this table, then fix the comment.
