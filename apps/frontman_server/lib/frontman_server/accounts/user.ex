# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.Accounts.User do
  @moduledoc """
  Schema for user accounts with email-based authentication.
  """

  use Ecto.Schema
  import Ecto.Changeset
  import Ecto.Query

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "users" do
    field(:email, :string)
    field(:workos_user_id, :string)
    field(:name, :string)
    field(:password, :string, virtual: true, redact: true)
    field(:hashed_password, :string, redact: true)
    field(:confirmed_at, :utc_datetime)
    field(:last_signed_in_at, :utc_datetime)
    field(:first_message_at, :utc_datetime)
    field(:authenticated_at, :utc_datetime, virtual: true)

    has_many(:memberships, FrontmanServer.Organizations.Membership)
    has_many(:organizations, through: [:memberships, :organization])
    has_many(:identities, FrontmanServer.Accounts.UserIdentity)
    has_one(:billing_customer, FrontmanServer.Billing.Customer)
    has_one(:billing_subscription, through: [:billing_customer, :subscription])

    timestamps(type: :utc_datetime)
  end

  def for_workos_update(id, expected_subject, email \\ nil) do
    query = from(user in __MODULE__, where: user.id == ^id, select: user)

    query =
      case expected_subject do
        nil -> where(query, [user], is_nil(user.workos_user_id))
        subject -> where(query, [user], user.workos_user_id == ^subject)
      end

    case email do
      nil -> query
      email -> where(query, [user], user.email == ^email)
    end
  end

  def without_first_message(user_id) do
    from(user in __MODULE__, where: user.id == ^user_id and is_nil(user.first_message_at))
  end

  @doc """
  A user changeset for registration.

  Validates email, name, and optionally password.
  """
  def registration_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email, :name, :password])
    |> validate_required([:name])
    |> validate_length(:name, min: 1, max: 255)
    |> validate_registration_email(opts)
    |> maybe_hash_password(opts)
  end

  @doc """
  A user changeset for OAuth registration.

  Creates a user from OAuth provider data. No password required since
  authentication happens via the provider. Sets confirmed_at immediately
  since the provider has already verified the email.
  """
  def oauth_registration_changeset(user, attrs) do
    now = DateTime.utc_now(:second)

    user
    |> cast(attrs, [:email, :name])
    |> validate_required([:email, :name])
    |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
      message: "must have the @ sign and no spaces"
    )
    |> validate_length(:email, max: 160)
    |> validate_length(:name, min: 1, max: 255)
    |> unsafe_validate_unique(:email, FrontmanServer.Repo)
    |> unique_constraint(:email)
    |> unique_constraint(:workos_user_id)
    |> check_constraint(:workos_user_id, name: :users_workos_user_id_not_blank)
    |> put_change(:confirmed_at, now)
    |> put_change(:last_signed_in_at, now)
  end

  defp validate_registration_email(changeset, opts) do
    changeset
    |> validate_required([:email])
    |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
      message: "must have the @ sign and no spaces"
    )
    |> validate_length(:email, max: 160)
    |> maybe_validate_unique_email(opts)
  end

  defp maybe_validate_unique_email(changeset, opts) do
    if Keyword.get(opts, :validate_unique, true) do
      changeset
      |> unsafe_validate_unique(:email, FrontmanServer.Repo)
      |> unique_constraint(:email)
    else
      changeset
    end
  end

  @doc """
  A user changeset for registering or changing the email.

  It requires the email to change otherwise an error is added.

  ## Options

    * `:validate_unique` - Set to false if you don't want to validate the
      uniqueness of the email, useful when displaying live validations.
      Defaults to `true`.
  """
  def email_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email])
    |> validate_email(opts)
  end

  defp validate_email(changeset, opts) do
    changeset =
      changeset
      |> validate_required([:email])
      |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
        message: "must have the @ sign and no spaces"
      )
      |> validate_length(:email, max: 160)

    if Keyword.get(opts, :validate_unique, true) do
      changeset
      |> unsafe_validate_unique(:email, FrontmanServer.Repo)
      |> unique_constraint(:email)
      |> validate_email_changed()
    else
      changeset
    end
  end

  defp validate_email_changed(changeset) do
    if get_field(changeset, :email) && get_change(changeset, :email) == nil do
      add_error(changeset, :email, "did not change")
    else
      changeset
    end
  end

  @doc """
  A user changeset for changing the password.

  It is important to validate the length of the password, as long passwords may
  be very expensive to hash for certain algorithms.

  ## Options

    * `:hash_password` - Hashes the password so it can be stored securely
      in the database and ensures the password field is cleared to prevent
      leaks in the logs. If password hashing is not needed and clearing the
      password field is not desired (like when using this changeset for
      validations on a LiveView form), this option can be set to `false`.
      Defaults to `true`.
  """
  def password_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:password])
    |> validate_confirmation(:password, message: "does not match password")
    |> validate_password(opts)
  end

  defp validate_password(changeset, opts) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 12, max: 72)
    |> maybe_hash_password(opts)
  end

  defp maybe_hash_password(changeset, opts) do
    hash_password? = Keyword.get(opts, :hash_password, true)
    password = get_change(changeset, :password)

    if hash_password? && password && changeset.valid? do
      changeset
      |> validate_length(:password, max: 72, count: :bytes)
      |> put_change(:hashed_password, Bcrypt.hash_pwd_salt(password))
      |> delete_change(:password)
    else
      changeset
    end
  end

  @doc """
  Confirms the account by setting `confirmed_at`.
  """
  def confirm_changeset(user) do
    now = DateTime.utc_now(:second)
    change(user, confirmed_at: now)
  end

  @doc """
  Verifies the password.

  If there is no user or the user doesn't have a password, we call
  `Bcrypt.no_user_verify/0` to avoid timing attacks.
  """
  def valid_password?(%FrontmanServer.Accounts.User{hashed_password: hashed_password}, password)
      when is_binary(hashed_password) and byte_size(password) > 0 do
    Bcrypt.verify_pass(password, hashed_password)
  end

  def valid_password?(_, _) do
    Bcrypt.no_user_verify()
    false
  end
end
