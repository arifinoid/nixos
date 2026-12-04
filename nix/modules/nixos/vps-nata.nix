{ config, pkgs, ... }:
let
  # Deploy job (nata) uploads each commit to releases/<sha> and flips the
  # `current` symlink. nginx serves the static Next export straight from disk;
  # only the Rust API is a systemd service.
  nataRoot = "/srv/nata";

  apiPort = 3001;

  # nginx drops parent add_header directives as soon as a location defines its
  # own, so every location that adds headers repeats these.
  securityHeaders = ''
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;
  '';

  # Same-origin API, namespaced under /api so it can never shadow a static
  # route: the browser calls /api/dashboard while the app page lives at
  # /dashboard. The trailing slash on proxyPass makes nginx strip the prefix.
  apiLocation = {
    proxyPass = "http://127.0.0.1:${toString apiPort}";
    extraConfig = ''
      proxy_connect_timeout 10s;
      proxy_send_timeout 30s;
      proxy_read_timeout 30s;
    '';
  };

  apiPrefixLocation = apiLocation // {
    proxyPass = "http://127.0.0.1:${toString apiPort}/";
  };
in
{
  # Rendered at activation from sops: the API, the migration unit and the
  # alert job all read the same file, and nothing is hand-edited on the host.
  sops.templates."nata-env" = {
    path = "/etc/nata.env";
    mode = "0400";
    content = ''
      DATABASE_URL=${config.sops.placeholder.nata_database_url}
      MIGRATE_DATABASE_URL=${config.sops.placeholder.nata_migrate_database_url}
      NATA_APP_PASSWORD=${config.sops.placeholder.nata_app_password}
      JWT_SECRET=${config.sops.placeholder.nata_jwt_secret}
      PORT=${toString apiPort}
      RUST_LOG=info,tower_http=info
      JWT_TTL_SECONDS=86400
      EMAIL_FROM_NAME=Nata
      EMAIL_FROM=rohmadarifin007@gmail.com
      BREVO_API_KEY=${config.sops.placeholder.nata_brevo_api_key}
      APP_URL=https://nata.arifinoid.web.id
      EMAIL_PROVIDER=brevo
      OTP_TTL_SECONDS=300
      FONNTE_TOKEN=${config.sops.placeholder.nata_fonnte_token}
      WHATSAPP_PROVIDER=fonnte
      # Empty means no gateway: the API ignores an empty key and billing stays
      # manual. Production keys only — this host is not the sandbox.
      MIDTRANS_SERVER_KEY=${config.sops.placeholder.nata_midtrans_server_key}
      MIDTRANS_SANDBOX=false
    '';
  };

  services.nginx.virtualHosts."nata.arifinoid.web.id" = {
    serverName = "nata.arifinoid.web.id";
    forceSSL = true;
    enableACME = true;
    root = "${nataRoot}/current/out";

    extraConfig = securityHeaders;

    # Next `output: "export"` writes route/index.html, so a pretty URL maps to
    # a directory instead of a file.
    locations."/" = {
      tryFiles = "$uri $uri/index.html =404";
    };

    locations."/_next/static/".extraConfig = ''
      ${securityHeaders}
      add_header Cache-Control "public, max-age=31536000, immutable" always;
    '';

    # `= /me` stays exact: a prefix `/me` would also swallow `/members`.
    # /api/* -> 127.0.0.1:3001/* (prefix stripped). Everything else stays
    # static, so /dashboard/, /stock/ and /login/ can never collide with the
    # API routes of the same name.
    locations."/api/" = apiPrefixLocation;

    # Kept at the root for the deploy health check and uptime monitors.
    locations."/healthz" = apiLocation;
    locations."/api-docs/" = apiLocation;
  };

  security.acme.certs."nata.arifinoid.web.id" = {
    email = "rohmadarifin007@gmail.com";
    domain = "nata.arifinoid.web.id";
  };

  # Static system user because the service path is fixed; no writable state is
  # needed yet (Neon owns the database).
  users.users.nata = {
    isSystemUser = true;
    group = "nata";
    home = "/var/lib/nata";
  };
  users.groups.nata = { };

  systemd.services.nata-api = {
    description = "Nata API (Rust)";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    wantedBy = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = [
      "${nataRoot}/current"
      "/etc/nata.env"
    ];
    environment = {
      PORT = toString apiPort;
      RUST_LOG = "info,tower_http=info";
      SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
    };
    serviceConfig = {
      ExecStart = "${nataRoot}/current/bin/nata-api";
      WorkingDirectory = "${nataRoot}/current";
      # DATABASE_URL, JWT_SECRET and the rest live here, rendered from sops at
      # activation (see the nata-env template above).
      EnvironmentFile = "/etc/nata.env";
      Restart = "on-failure";
      RestartSec = 5;

      User = "nata";
      Group = "nata";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      LockPersonality = true;
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
      ];
    };
  };

  # Forward-only migrations, run by the deploy job before restarting the API.
  # Not wantedBy anything: a failed migration must stop the deploy instead of
  # letting the API serve a half-migrated schema. Migrations run as the owner
  # role; grant.sql then creates/refreshes the least-privilege runtime role.
  systemd.services.nata-migrate = {
    description = "Nata database migrations and grants";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    unitConfig.ConditionPathExists = [
      "${nataRoot}/current"
      "/etc/nata.env"
    ];
    serviceConfig = {
      Type = "oneshot";
      WorkingDirectory = "${nataRoot}/current";
      EnvironmentFile = "/etc/nata.env";
      Environment = "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt";
      ExecStart = pkgs.writeShellScript "nata-migrate" ''
        set -euo pipefail

        ${pkgs.sqlx-cli}/bin/sqlx migrate run \
          --source migrations \
          --database-url "$MIGRATE_DATABASE_URL"

        ${pkgs.postgresql_17}/bin/psql "$MIGRATE_DATABASE_URL" \
          -v ON_ERROR_STOP=1 \
          -v app_password="$NATA_APP_PASSWORD" \
          -f deploy/vps/grant.sql
      '';
      User = "nata";
      Group = "nata";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
    };
  };

  # Daily alert job: fills and resolves alerts, then sends one digest per
  # tenant. It walks every tenant, so it uses the owner role; DATABASE_URL is
  # the RLS-bound runtime role and would only ever see one tenant. Delivery
  # state lives in the alerts table, so a failed send is retried on the next
  # run instead of being lost.
  systemd.services.nata-alert-job = {
    description = "Nata daily alert job";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    unitConfig.ConditionPathExists = [
      "${nataRoot}/current"
      "/etc/nata.env"
    ];
    serviceConfig = {
      Type = "oneshot";
      WorkingDirectory = "${nataRoot}/current";
      EnvironmentFile = "/etc/nata.env";
      Environment = "SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt";
      ExecStart = pkgs.writeShellScript "nata-alert-job" ''
        set -euo pipefail

        export DATABASE_URL="$MIGRATE_DATABASE_URL"
        exec ${nataRoot}/current/bin/alert_job
      '';
      User = "nata";
      Group = "nata";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
    };
  };

  systemd.timers.nata-alert-job = {
    description = "Daily Nata alert job";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # 00:10 UTC is 07:10 WIB. The job compares expiry against the UTC date,
      # so running earlier would alert on yesterday's date.
      OnCalendar = "*-*-* 00:10:00 UTC";
      RandomizedDelaySec = "5m";
      # Catch up after downtime instead of skipping the day.
      Persistent = true;
    };
  };

  # Release directories written by the deploy job over ssh.
  systemd.tmpfiles.rules = [
    "d ${nataRoot} 0755 root root -"
    "d ${nataRoot}/releases 0755 root root -"
    "d /var/lib/nata 0750 nata nata -"
  ];
}
