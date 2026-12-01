# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.Accounts.UserIdentity do
  @moduledoc """
  Records the authentication methods linked to a user and their provider metadata.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query

  @providers ~w(github google email)

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "user_identities" do
    field :provider, :string
    field :provider_email, :string
    field :provider_name, :string
    field :provider_avatar_url, :string
    field :last_signed_in_at, :utc_datetime

    belongs_to :user, FrontmanServer.Accounts.User

    timestamps(type: :utc_datetime)
  end

  @doc """
  Changeset for creating a new user identity.
  """
  def changeset(identity, attrs) do
    identity
    |> cast(attrs, [
      :provider,
      :provider_email,
      :provider_name,
      :provider_avatar_url,
      :user_id
    ])
    |> validate_required([:provider, :user_id])
    |> validate_inclusion(:provider, @providers)
    |> unique_constraint([:user_id, :provider],
      message: "you have already connected this provider"
    )
  end

  def for_user(query \\ __MODULE__, user_id) do
    from(i in query, where: i.user_id == ^user_id)
  end

  def for_user_and_provider(query \\ __MODULE__, user_id, provider) do
    from(i in query, where: i.user_id == ^user_id and i.provider == ^provider)
  end
end
