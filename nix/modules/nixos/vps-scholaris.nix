{ inputs, pkgs, ... }:
{
  imports = [ inputs.scholaris.nixosModules.scholaris ];

  services.scholaris = {
    enable = true;
    domain = "scholaris.arifinoid.web.id";
    adminEmail = "rohmadarifin007@gmail.com";

    # The host already runs PostgreSQL 17 for the other apps. The module's own
    # instance would fight over the package and overwrite pg_hba, so declare
    # only this app's role and database below instead.
    enablePostgres = false;

    # Local MinIO for user documents (the alternative is Cloudflare R2).
    enableMinio = true;
    storageProvider = "minio";

    # 8080 is taken by ask-api on this host (eng-geek is on 8083).
    # Check docs/port-map.md before picking a port.
    port = 8085;
  };

  services.postgresql = {
    ensureDatabases = [ "scholaris" ];
    ensureUsers = [
      {
        name = "scholaris";
        # Own the database so migrations can create tables in `public`.
        ensureDBOwnership = true;
      }
    ];
  };

  # This host's pg_hba asks for a password on loopback connections, and
  # ensureUsers only creates a role that is missing — it would never set (or
  # rotate) the password, so a rebuilt host could not authenticate. Apply it
  # from the sops secret on every activation instead. Idempotent.
  systemd.services.scholaris-pg-password = {
    description = "Apply the Scholaris PostgreSQL role password";
    after = [ "postgresql.service" ];
    requires = [ "postgresql.service" ];
    before = [
      "scholaris-api.service"
      "scholaris-queue.service"
      "scholaris-migrate.service"
    ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "scholaris-pg-password" ''
        set -euo pipefail
        password=$(cat /run/secrets/scholaris/db_password)
        [ -n "$password" ] || { echo "scholaris/db_password is empty"; exit 1; }
        # psql's :'var' interpolation is not available here, so quote the
        # value in the shell: sed's & is the matched quote, so this doubles it.
        quoted=$(printf '%s' "$password" | sed "s/'/&&/g")
        ${pkgs.util-linux}/bin/runuser -u postgres -- \
          ${pkgs.postgresql_17}/bin/psql -v ON_ERROR_STOP=1 \
          -c "ALTER ROLE scholaris WITH PASSWORD '$quoted'"
      '';
    };
  };
}
