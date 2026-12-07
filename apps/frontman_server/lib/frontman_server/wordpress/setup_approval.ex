defmodule FrontmanServer.WordPress.SetupApproval do
  @moduledoc false

  use Ecto.Schema
  import Ecto.Query

  alias FrontmanServer.Accounts.{Scope, User}
  alias FrontmanServer.Repo
  alias FrontmanServer.WordPress.Installation

  @primary_key {:attempt_hash, :binary, redact: true}
  @foreign_key_type :binary_id
  schema "wordpress_setup_approvals" do
    belongs_to(:user, FrontmanServer.Accounts.User)
    field(:site, :string)
    field(:request_hash, :binary, redact: true)
    field(:challenge, :binary, redact: true)
    field(:expires_at, :integer)
    field(:receipt, :binary, redact: true)
    field(:connection_id, :binary_id)
    field(:continuation, :string)
  end

  @invalid {:error, :invalid_approval}
  @returns %{
    "assistant" => :assistant,
    "monthly" => {:checkout, :monthly},
    "yearly" => {:checkout, :yearly}
  }
  @choices Map.keys(@returns)
  @stored Map.put(Map.new(@returns, fn {stored, next} -> {next, stored} end), :standard, nil)

  def begin(
        %Scope{user: %User{id: user_id}},
        attempt,
        site,
        challenge,
        deadline,
        next,
        prove
      )
      when is_binary(user_id) and is_binary(attempt) and byte_size(attempt) in 16..512 and
             is_integer(deadline) do
    now = System.system_time(:second)

    with true <- deadline > now,
         {:ok, continuation} <- Map.fetch(@stored, next),
         {:ok, ^site} <- Installation.from_input(site),
         {:ok, digest} <- decode_secret(challenge) do
      request = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)

      row = %{
        attempt_hash: hash(attempt),
        user_id: user_id,
        site: site,
        request_hash: hash(request),
        challenge: digest,
        expires_at: min(deadline, now + 600),
        continuation: continuation
      }

      # Keep receipts past the lifetime of the parent handoff, even if the grant expires first.
      Repo.delete_all(from(a in __MODULE__, where: a.expires_at < ^(now - 86_400)))

      # Reserve before contacting WP: a concurrent launch/revocation must win even
      # if the previous site's proof arrives late. Only the digest is stored.
      case reserve(row) do
        {1, _} -> issue(request, prove.(site, challenge))
        _ -> @invalid
      end
    else
      _ -> @invalid
    end
  end

  def begin(_scope, _attempt, _site, _challenge, _deadline, _continuation, _prove), do: @invalid

  # A webhook or saved site alone is not consent for this return. Claim the continuation
  # on the matching approved grant, once, before asking Stripe to open a checkout.
  def consume_return(%Scope{user: %User{id: user_id}}, attempt, site)
      when is_binary(user_id) and is_binary(attempt) and is_binary(site) do
    query =
      from(a in __MODULE__,
        where: a.attempt_hash == ^hash(attempt) and a.user_id == ^user_id and a.site == ^site,
        where: not is_nil(a.receipt) and not is_nil(a.connection_id),
        where: a.continuation in @choices
      )

    with_live_lock(query, fn approval ->
      approval |> Ecto.Changeset.change(continuation: "returned") |> Repo.update!(log: false)
      {:ok, Map.fetch!(@returns, approval.continuation)}
    end)
  end

  def consume_return(_scope, _attempt, _site), do: @invalid

  def revoke(%Scope{} = scope, attempt) when is_binary(attempt) do
    from(a in __MODULE__,
      where: a.attempt_hash == ^hash(attempt) and a.user_id == ^Scope.user_id(scope),
      where: is_nil(a.receipt)
    )
    |> Repo.delete_all(log: false)

    :ok
  end

  def authenticate(request, site_url, verifier)
      when is_binary(request) and byte_size(request) == 43 do
    with {:ok, _} <- decode_secret(verifier),
         {:ok, site} <- Installation.site_base(site_url),
         %__MODULE__{} = approval <-
           from(a in __MODULE__,
             join: u in assoc(a, :user),
             preload: [user: u],
             where: a.request_hash == ^hash(request) and a.challenge == ^hash(verifier),
             where: is_nil(a.receipt) or not is_nil(a.connection_id),
             where: a.site == ^site
           )
           |> live()
           |> Repo.one(log: false) do
      {:ok, approval}
    else
      _ -> @invalid
    end
  end

  def authenticate(_request, _site, _verifier), do: @invalid

  def status(%__MODULE__{receipt: nil}), do: :pending
  def status(%__MODULE__{}), do: :approved

  # Use a keyed receipt, not a stored hash that could be used to guess an application password.
  def receipt(verifier, connection) do
    fields = [
      connection.catalog_url,
      connection.call_url,
      connection.username,
      connection.password
    ]

    :crypto.mac(:hmac, :sha256, verifier, :erlang.term_to_binary(fields))
  end

  def finish(approval, receipt, candidate) do
    with_live_lock(where(__MODULE__, request_hash: ^approval.request_hash), fn
      %{receipt: ^receipt, connection_id: id} when is_binary(id) -> {:ok, id}
      %{receipt: nil} = pending -> persist(pending, receipt, candidate)
      _ -> @invalid
    end)
    |> case do
      {:ok, :rejected} -> {:error, :connection_failed}
      result -> result
    end
  end

  defp with_live_lock(query, fun) do
    Repo.transact(fn ->
      row = Repo.one(lock(query, "FOR UPDATE"), log: false)
      # Read the clock after obtaining the lock: a waiting request may have expired.
      now = System.system_time(:second)

      case row do
        %{expires_at: expiry} when expiry > now -> fun.(row)
        _ -> @invalid
      end
    end)
  end

  defp persist(approval, receipt, {:ok, changeset}) do
    connection = Repo.insert!(changeset, log: false)

    approval
    |> Ecto.Changeset.change(receipt: receipt, connection_id: connection.id)
    |> Repo.update!(log: false)

    {:ok, connection.id}
  end

  # A failed probe can race another worker's successful probe. Only after committing this
  # deletion under lock can WP be told it's safe to revoke the new application password.
  defp persist(approval, _receipt, {:error, :connection_failed}) do
    Repo.delete!(approval, log: false)
    {:ok, :rejected}
  end

  defp issue(request, proven?) do
    reservation = where(__MODULE__, request_hash: ^hash(request))

    if proven? and Repo.exists?(live(reservation), log: false) do
      {:ok, request}
    else
      Repo.delete_all(reservation, log: false)
      @invalid
    end
  end

  defp reserve(row) do
    replace =
      from(a in __MODULE__,
        where: is_nil(a.receipt) and a.user_id == ^row.user_id,
        update: [
          set: [
            site: ^row.site,
            request_hash: ^row.request_hash,
            challenge: ^row.challenge,
            continuation: ^row.continuation,
            expires_at: ^row.expires_at
          ]
        ]
      )

    Repo.insert_all(__MODULE__, [row],
      conflict_target: :attempt_hash,
      on_conflict: replace,
      log: false
    )
  end

  defp live(query), do: where(query, [a], a.expires_at > ^System.system_time(:second))
  defp hash(value), do: :crypto.hash(:sha256, value)

  defp decode_secret(encoded) when is_binary(encoded) and byte_size(encoded) == 43 do
    with {:ok, <<_::256>> = bytes} <- Base.url_decode64(encoded, padding: false),
         ^encoded <- Base.url_encode64(bytes, padding: false) do
      {:ok, bytes}
    else
      _ -> :error
    end
  end

  defp decode_secret(_encoded), do: :error
end
