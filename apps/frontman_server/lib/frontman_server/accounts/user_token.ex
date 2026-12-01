# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.Accounts.UserToken do
  @moduledoc """
  Schema and functions for user authentication tokens (session, magic link, email change).
  """

  use Ecto.Schema
  import Ecto.Query
  alias FrontmanServer.Accounts.{User, UserToken}

  @hash_algorithm :sha256
  @rand_size 32

  @magic_link_validity_in_minutes 15
  @change_email_validity_in_days 7
  @session_validity_in_days 14
  @embedded_client_validity_in_days 90
  @seconds_per_day 86_400
  @embedded_client_context "embedded_client"

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "users_tokens" do
    field :token, :binary
    field :context, :string
    field :sent_to, :string
    field :authenticated_at, :utc_datetime
    field :approved_origin, :string
    field :expires_at, :utc_datetime
    field :last_used_at, :utc_datetime
    belongs_to :user, FrontmanServer.Accounts.User

    timestamps(type: :utc_datetime, updated_at: false)
  end

  @doc """
  Generates a token that will be stored in a signed place,
  such as session or cookie. As they are signed, those
  tokens do not need to be hashed.

  The reason why we store session tokens in the database, even
  though Phoenix already provides a session cookie, is because
  Phoenix' default session cookies are not persisted, they are
  simply signed and potentially encrypted. This means they are
  valid indefinitely, unless you change the signing/encryption
  salt.

  Therefore, storing them allows individual user
  sessions to be expired. The token system can also be extended
  to store additional data, such as the device used for logging in.
  You could then use this information to display all valid sessions
  and devices in the UI and allow users to explicitly expire any
  session they deem invalid.
  """
  def build_session_token(user) do
    token = :crypto.strong_rand_bytes(@rand_size)
    dt = user.authenticated_at || DateTime.utc_now(:second)
    {token, %UserToken{token: token, context: "session", user_id: user.id, authenticated_at: dt}}
  end

  @doc """
  Checks if the token is valid and returns its underlying lookup query.

  The query returns the user found by the token, if any, along with the token's creation time.

  The token is valid if it matches the value in the database and it has
  not expired (after @session_validity_in_days).
  """
  def verify_session_token_query(token) do
    query =
      from token in by_token_and_context_query(token, "session"),
        join: user in assoc(token, :user),
        where: token.inserted_at > ago(@session_validity_in_days, "day"),
        select: {%{user | authenticated_at: token.authenticated_at}, token.inserted_at}

    {:ok, query}
  end

  @doc """
  Builds a token and its hash to be delivered to the user's email.

  The non-hashed token is sent to the user email while the
  hashed part is stored in the database. The original token cannot be reconstructed,
  which means anyone with read-only access to the database cannot directly use
  the token in the application to gain access. Furthermore, if the user changes
  their email in the system, the tokens sent to the previous email are no longer
  valid.

  Users can easily adapt the existing code to provide other types of delivery methods,
  for example, by phone numbers.
  """
  def build_email_token(user, context) do
    build_hashed_token(user, context, user.email)
  end

  @doc """
  Builds an opaque bearer token for an embedded client origin.

  The raw token is returned once and only its SHA-256 hash is stored.
  """
  def build_embedded_client_token(%User{} = user, approved_origin)
      when is_binary(approved_origin) do
    raw_token = :crypto.strong_rand_bytes(@rand_size)
    hashed_token = :crypto.hash(@hash_algorithm, raw_token)

    {Base.url_encode64(raw_token, padding: false),
     %UserToken{
       token: hashed_token,
       context: @embedded_client_context,
       user_id: user.id,
       approved_origin: approved_origin,
       expires_at:
         DateTime.add(
           DateTime.utc_now(:second),
           @embedded_client_validity_in_days * @seconds_per_day,
           :second
         )
     }}
  end

  defp build_hashed_token(user, context, sent_to) do
    token = :crypto.strong_rand_bytes(@rand_size)
    hashed_token = :crypto.hash(@hash_algorithm, token)

    {Base.url_encode64(token, padding: false),
     %UserToken{
       token: hashed_token,
       context: context,
       sent_to: sent_to,
       user_id: user.id
     }}
  end

  @doc """
  Checks if the token is valid and returns its underlying lookup query.

  If found, the query returns a tuple of the form `{user, token}`.

  The given token is valid if it matches its hashed counterpart in the
  database. This function also checks if the token is being used within
  15 minutes. The context of a magic link token is always "login".
  """
  def verify_magic_link_token_query(token) do
    case Base.url_decode64(token, padding: false) do
      {:ok, decoded_token} ->
        hashed_token = :crypto.hash(@hash_algorithm, decoded_token)

        query =
          from token in by_token_and_context_query(hashed_token, "login"),
            join: user in assoc(token, :user),
            where: token.inserted_at > ago(^@magic_link_validity_in_minutes, "minute"),
            where: token.sent_to == user.email,
            select: {user, token}

        {:ok, query}

      :error ->
        :error
    end
  end

  @doc """
  Checks if the token is valid and returns its underlying lookup query.

  The query returns the user_token found by the token, if any.

  This is used to validate requests to change the user
  email.
  The given token is valid if it matches its hashed counterpart in the
  database and if it has not expired (after @change_email_validity_in_days).
  The context must always start with "change:".
  """
  def verify_change_email_token_query(token, "change:" <> _ = context) do
    case Base.url_decode64(token, padding: false) do
      {:ok, decoded_token} ->
        hashed_token = :crypto.hash(@hash_algorithm, decoded_token)

        query =
          from token in by_token_and_context_query(hashed_token, context),
            where: token.inserted_at > ago(@change_email_validity_in_days, "day")

        {:ok, query}

      :error ->
        :error
    end
  end

  @doc """
  Checks if the embedded client token is valid and returns its lookup query.

  If found, the query returns a tuple of the form `{user, token}`.
  """
  def verify_embedded_client_token_query(token, approved_origin)
      when is_binary(token) and is_binary(approved_origin) do
    case Base.url_decode64(token, padding: false) do
      {:ok, decoded_token} ->
        hashed_token = :crypto.hash(@hash_algorithm, decoded_token)

        query =
          from token in by_token_and_context_query(hashed_token, @embedded_client_context),
            join: user in assoc(token, :user),
            where: token.approved_origin == ^approved_origin,
            where: token.expires_at > ^DateTime.utc_now(:second),
            select: {user, token}

        {:ok, query}

      :error ->
        :error
    end
  end

  def by_user_and_context(query \\ __MODULE__, user_id, context) do
    from(t in query, where: t.user_id == ^user_id and t.context == ^context)
  end

  def by_user(query \\ __MODULE__, user_id) do
    from(t in query, where: t.user_id == ^user_id)
  end

  def by_embedded_client_user(query \\ __MODULE__, user_id) do
    by_user_and_context(query, user_id, @embedded_client_context)
  end

  def by_embedded_client_id(query \\ __MODULE__, id) do
    from(t in query, where: t.id == ^id and t.context == @embedded_client_context)
  end

  def by_embedded_client_id_and_user(query \\ __MODULE__, id, user_id) do
    query
    |> by_embedded_client_id(id)
    |> where([t], t.user_id == ^user_id)
  end

  def by_ids(query \\ __MODULE__, ids) when is_list(ids) do
    from(t in query, where: t.id in ^ids)
  end

  def by_token_and_context(query \\ __MODULE__, token, context) do
    from(t in query, where: t.token == ^token and t.context == ^context)
  end

  defp by_token_and_context_query(token, context) do
    by_token_and_context(token, context)
  end
end
