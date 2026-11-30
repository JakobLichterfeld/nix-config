{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.postgresql;
  # pg_upgrade needs every extension library of the old cluster in the new bindir too.
  newPostgres = pkgs.postgresql_18.withPackages cfg.extensions;
in
{
  # One-off major upgrade of the cluster, see NixOS manual: PostgreSQL > Upgrading.
  # Remove once services.postgresql runs on the new version.
  environment.systemPackages = lib.optionals cfg.enable [
    (pkgs.writeShellScriptBin "upgrade-pg-cluster" ''
      set -eux
      # pg_upgrade --check runs against the live old server, only the real run needs it stopped.
      case " $* " in
        *" --check "* | *" -c "*) ;;
        *) systemctl stop postgresql ;;
      esac

      export NEWDATA="/var/lib/postgresql/${newPostgres.psqlSchema}"
      export NEWBIN="${newPostgres}/bin"
      export OLDDATA="${cfg.dataDir}"
      export OLDBIN="${cfg.finalPackage}/bin"

      # Initialise only once, so a --check run can precede the real one.
      # PostgreSQL 18's initdb enables data checksums by default, pg_upgrade requires
      # them to match the old cluster (off); ZFS already checksums every block.
      if [ ! -e "$NEWDATA/PG_VERSION" ]; then
        install -d -m 0700 -o postgres -g postgres "$NEWDATA"
        sudo -u postgres "$NEWBIN/initdb" -D "$NEWDATA" --no-data-checksums ${lib.escapeShellArgs cfg.initdbArgs}
      fi

      cd "$NEWDATA"
      # The new cluster starts with initdb's default postgresql.conf, vchord refuses to load without preload.
      sudo -u postgres "$NEWBIN/pg_upgrade" \
        --old-datadir "$OLDDATA" --new-datadir "$NEWDATA" \
        --old-bindir "$OLDBIN" --new-bindir "$NEWBIN" \
        --new-options "-c shared_preload_libraries=${cfg.settings.shared_preload_libraries}" \
        "$@"
    '')
  ];
}
