defmodule FrontmanServer.Repo.Migrations.AddWordpressApprovalContinuation do
  use Ecto.Migration

  def change do
    alter table(:wordpress_setup_approvals) do
      add(:continuation, :string)
    end
  end
end
