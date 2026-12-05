defmodule FrontmanServer.Repo.Migrations.CreateWordpressSetupApprovals do
  use Ecto.Migration

  def change do
    create table(:wordpress_setup_approvals, primary_key: false) do
      add(:attempt_hash, :binary, primary_key: true)
      add(:user_id, references(:users, type: :binary_id, on_delete: :delete_all), null: false)
      add(:site, :text, null: false)
      add(:request_hash, :binary, null: false)
      add(:challenge, :binary, null: false)
      add(:expires_at, :bigint, null: false)
      add(:receipt, :binary)

      add(
        :connection_id,
        references(:wordpress_connections, type: :binary_id, on_delete: :nilify_all)
      )
    end

    create(unique_index(:wordpress_setup_approvals, [:request_hash]))
    create(index(:wordpress_setup_approvals, [:expires_at]))
  end
end
