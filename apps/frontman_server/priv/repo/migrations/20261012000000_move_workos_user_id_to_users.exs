defmodule FrontmanServer.Repo.Migrations.MoveWorkosUserIdToUsers do
  @moduledoc """
  The old blue/green slot still writes provider_id on method rows. Keep that
  column in sync until all deployments and rollbacks use the owner on users.
  """
  use Ecto.Migration

  def up do
    lock_ownership_tables()

    alter table(:users) do
      add :workos_user_id, :string
    end

    create unique_index(:users, [:workos_user_id])

    create constraint(:users, :users_workos_user_id_not_blank,
             check: "workos_user_id ~ '[^[:space:]]'"
           )

    execute """
    UPDATE users SET workos_user_id = (
      SELECT DISTINCT provider_id FROM user_identities WHERE user_id = users.id
    )
    WHERE id IN (SELECT user_id FROM user_identities)
    """

    execute """
    CREATE FUNCTION reject_workos_reassignment() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      RAISE EXCEPTION 'Cannot replace or clear an existing WorkOS subject';
    END $$;
    """

    execute """
    CREATE TRIGGER reject_workos_reassignment BEFORE UPDATE OF workos_user_id ON users
    FOR EACH ROW WHEN (OLD.workos_user_id IS NOT NULL AND
                       OLD.workos_user_id IS DISTINCT FROM NEW.workos_user_id)
    EXECUTE FUNCTION reject_workos_reassignment()
    """

    execute """
    CREATE FUNCTION sync_legacy_workos_method() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN
      IF NEW.provider_id IS NULL THEN
        SELECT workos_user_id INTO STRICT NEW.provider_id FROM users WHERE id = NEW.user_id;
      ELSE
        UPDATE users SET workos_user_id = NEW.provider_id
        WHERE id = NEW.user_id AND (workos_user_id IS NULL OR workos_user_id = NEW.provider_id);
        IF NOT FOUND THEN
          RAISE unique_violation;
        END IF;
      END IF;
      RETURN NEW;
    EXCEPTION WHEN unique_violation THEN
      RAISE unique_violation USING CONSTRAINT = 'user_identities_provider_provider_id_index',
        MESSAGE = 'WorkOS subject already claimed';
    END $$;
    """

    execute """
    CREATE TRIGGER sync_legacy_workos_method
    BEFORE INSERT OR UPDATE OF user_id, provider_id ON user_identities
    FOR EACH ROW EXECUTE FUNCTION sync_legacy_workos_method()
    """
  end

  def down do
    lock_ownership_tables()

    execute """
    DO $$
    BEGIN
      IF EXISTS (
        SELECT 1 FROM users
        WHERE workos_user_id IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM user_identities WHERE user_id = users.id)
      ) THEN
        RAISE EXCEPTION 'Cannot roll back: a WorkOS owner has no authentication method';
      END IF;
    END $$;
    """

    execute "DROP TRIGGER sync_legacy_workos_method ON user_identities"
    execute "DROP FUNCTION sync_legacy_workos_method()"
    execute "DROP TRIGGER reject_workos_reassignment ON users"
    execute "DROP FUNCTION reject_workos_reassignment()"

    alter table(:users) do
      remove :workos_user_id
    end
  end

  defp lock_ownership_tables do
    execute "LOCK TABLE users, user_identities IN ACCESS EXCLUSIVE MODE"
  end
end
