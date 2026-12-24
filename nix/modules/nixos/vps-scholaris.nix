{ inputs, ... }:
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

    # 8080 is taken by the eng-geek uvicorn app on this host.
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
}
