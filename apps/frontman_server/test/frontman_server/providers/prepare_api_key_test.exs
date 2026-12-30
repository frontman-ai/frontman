defmodule FrontmanServer.Providers.PrepareApiKeyTest do
  @moduledoc "Tests credential resolution, provider request encoding, and streamed tool calls."
  use FrontmanServer.DataCase, async: true

  import FrontmanServer.Test.Fixtures.Accounts

  alias FrontmanServer.Accounts.Scope
  alias FrontmanServer.{Providers, Repo}
  alias FrontmanServer.Providers.OAuthToken
  alias FrontmanServer.Test.HTTPFixture
  alias ReqLLM.Providers.{Anthropic, OpenAICodex}

  setup {Req.Test, :set_req_test_from_context}
  setup {Req.Test, :verify_on_exit!}

  setup do
    %{scope: Scope.for_user(user_fixture())}
  end

  describe "resolve_model_access/2 resolution priority" do
    test "Anthropic prefers OAuth and caches prompts with either credential", %{scope: scope} do
      assert {:error, :no_api_key} = resolve_default(scope, :anthropic)
      :ok = Providers.upsert_api_key(scope, "anthropic", "user-key")
      key = default_opts(scope, :anthropic)
      assert key[:api_key] == "user-key"

      insert_token(scope, :anthropic)
      oauth = default_opts(scope, :anthropic)
      assert oauth[:access_token] == "oauth_access"
      assert oauth[:auth_mode] == :oauth
      assert oauth[:with_claude_subscription]

      for opts <- [key, oauth] do
        assert opts[:anthropic_prompt_cache]
        assert opts[:anthropic_cache_messages] == -1
      end
    end

    test "Codex refresh preserves the account ID", %{scope: scope} do
      insert_token(scope, :openai_codex, :expired)
      expect_refresh(:openai_oauth)
      opts = default_opts(scope, :openai_codex)
      assert opts[:access_token] == "fresh_access"
      assert opts[:auth_mode] == :oauth
      assert opts[:chatgpt_account_id] == "acc-789"
    end

    test "invalid Anthropic refresh deletes the token and falls back to the key", %{scope: scope} do
      insert_token(scope, :anthropic, :expired)
      :ok = Providers.upsert_api_key(scope, "anthropic", "user-key")
      expect_refresh_error(:anthropic_oauth, 400, "invalid_grant")
      assert default_opts(scope, :anthropic)[:api_key] == "user-key"
      refute oauth_token(scope, "anthropic")
    end

    test "transient Anthropic refresh failure keeps the token for retry", %{scope: scope} do
      insert_token(scope, :anthropic, :expired)
      :ok = Providers.upsert_api_key(scope, "anthropic", "user-key")
      expect_refresh_error(:anthropic_oauth, 500, "server_error")
      assert default_opts(scope, :anthropic)[:api_key] == "user-key"
      assert oauth_token(scope, "anthropic")

      expect_refresh(:anthropic_oauth)
      opts = default_opts(scope, :anthropic)
      assert opts[:access_token] == "fresh_access"
      assert opts[:auth_mode] == :oauth
    end

    test "returns :missing_model when no model is provided", %{scope: scope} do
      assert {:error, :missing_model} = Providers.resolve_model_access(scope, nil)
    end

    test "permanent OpenAI refresh failure deletes expired OAuth token", %{scope: scope} do
      insert_token(scope, :openai_codex, :expired)
      expect_refresh_error(:openai_oauth, 400, "invalid_grant")
      assert {:error, :no_api_key} = resolve_default(scope, :openai_codex)
      refute oauth_token(scope, "openai_codex")
    end

    test "openai codex oauth without account id is invalid", %{scope: scope} do
      insert_token(scope, :openai_codex, :valid, %{})
      assert {:error, :invalid_oauth_token} = resolve_default(scope, :openai_codex)
    end
  end

  describe "OAuth availability refresh" do
    test "model config refreshes expired Anthropic token", %{scope: scope} do
      insert_token(scope, :anthropic, :expired)
      expect_refresh(:anthropic_oauth)
      assert [%{id: "anthropic"}] = Providers.available_models(scope).groups
    end

    test "connection status refreshes expired OpenAI token", %{scope: scope} do
      insert_token(scope, :openai_codex, :expired)
      expect_refresh(:openai_oauth)

      assert %{
               connected: true,
               expired: false,
               expires_at: expires_at
             } = Providers.resolve_oauth_connection_status(scope, "openai_codex")

      assert {:ok, refreshed_expires_at, _offset} = DateTime.from_iso8601(expires_at)
      assert DateTime.compare(refreshed_expires_at, DateTime.utc_now()) == :gt
    end
  end

  describe "advertised provider execution" do
    test "Codex uses OAuth and never stores conversations", %{scope: scope} do
      insert_token(scope, :openai_codex)

      for {model, opts} <- advertised_models(scope, :openai_codex) do
        {:ok, request} = OpenAICodex.prepare_request(:chat, model, "Hello", opts)
        body = Jason.decode!(OpenAICodex.encode_body(request).body)
        assert request.options[:base_url] == "https://chatgpt.com/backend-api"
        assert request.url.path == "/codex/responses"
        assert request.headers["authorization"] == ["Bearer oauth_access"]
        assert request.headers["chatgpt-account-id"] == ["acc-789"]
        assert body["model"] == model.id
        assert body["store"] == false
      end
    end

    test "Claude uses OAuth and adaptive thinking when required", %{scope: scope} do
      insert_token(scope, :anthropic)

      for {model, opts} <- advertised_models(scope, :anthropic) do
        adaptive? = ReqLLM.ModelHelpers.adaptive_thinking_required?(model)
        opts = if adaptive?, do: Keyword.put(opts, :reasoning_effort, :high), else: opts
        {:ok, request} = Anthropic.prepare_request(:chat, model, "Hello", opts)
        body = Anthropic.encode_body(request).options[:json] |> Jason.encode!() |> Jason.decode!()
        assert request.headers["authorization"] == ["Bearer oauth_access"]
        assert body["model"] == model.id

        if adaptive? do
          assert body["thinking"]["type"] == "adaptive"
          refute Map.has_key?(body, "temperature")
        end
      end
    end

    for group <- [:nvidia, :fireworks_ai, :openrouter] do
      test "#{group} models send tools and decode streamed tool calls", %{scope: scope} do
        group = unquote(group)
        :ok = Providers.upsert_api_key(scope, to_string(group), "test-key")

        tools = [
          ReqLLM.Tool.new!(
            name: "lookup",
            description: "Look up a query",
            parameter_schema: [q: [type: :string, required: true]],
            callback: fn _ -> {:ok, "ok"} end
          )
        ]

        for {model, opts} <- advertised_models(scope, group) do
          base_url =
            HTTPFixture.start!(%{{"POST", "/v1/chat/completions"} => 1}, fn conn ->
              {:ok, body, conn} = Plug.Conn.read_body(conn)
              body = Jason.decode!(body)
              assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer test-key"]
              assert body["model"] == model.id
              assert body["stream"] == true
              assert body["messages"] == [%{"role" => "user", "content" => "Hello"}]
              assert [%{"function" => %{"name" => "lookup"}}] = body["tools"]

              sse = ~S"""
              data: {"choices":[{"delta":{"content":"Hello"}}]}

              data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"lookup","arguments":"{\"q\":"}}]}}]}

              data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"elixir\"}"}}]}}]}

              data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}

              data: [DONE]

              """

              conn
              |> Plug.Conn.put_resp_header("content-type", "text/event-stream")
              |> Plug.Conn.send_resp(200, sse)
            end)

          opts = Keyword.merge(opts, base_url: "#{base_url}/v1", tools: tools)
          assert {:ok, stream} = ReqLLM.stream_text(model, "Hello", opts)
          assert {:ok, response} = ReqLLM.StreamResponse.to_response(stream)
          assert ReqLLM.Response.text(response) == "Hello"

          assert [%ReqLLM.ToolCall{id: "call_1", function: function}] =
                   ReqLLM.Response.tool_calls(response)

          assert %{name: "lookup", arguments: ~s({"q":"elixir"})} = function
        end
      end
    end
  end

  defp models(provider), do: Application.fetch_env!(:frontman_server, :providers)[provider].models

  defp resolve_default(scope, provider) do
    [{_, id} | _] = models(provider)
    Providers.resolve_model_access(scope, "#{provider}:#{id}")
  end

  defp default_opts(scope, provider) do
    assert {:ok, {%LLMDB.Model{provider: ^provider}, opts}} = resolve_default(scope, provider)
    opts
  end

  defp advertised_models(scope, provider) do
    group = Atom.to_string(provider)
    assert [%{id: ^group, options: [_ | _] = options}] = Providers.available_models(scope).groups
    ids = Enum.map(models(provider), fn {_name, id} -> id end)
    assert Enum.map(options, & &1.value) == Enum.map(ids, &"#{provider}:#{&1}")
    assert Enum.uniq(ids) == ids

    catalog = if provider == :openai_codex, do: :openai, else: provider

    for id <- ids do
      assert {:ok, model} = LLMDB.model(catalog, id)
      refute LLMDB.Model.deprecated?(model), id
      assert :text in model.modalities.input
      assert :text in model.modalities.output

      assert %{chat: true, tools: %{enabled: true}, streaming: %{tool_calls: true}} =
               model.capabilities

      assert {:ok, {%LLMDB.Model{provider: ^provider, id: ^id}, _} = access} =
               Providers.resolve_model_access(scope, "#{provider}:#{id}")

      access
    end
  end

  defp expect_refresh(client) do
    Req.Test.expect(client, fn conn ->
      Req.Test.json(conn, %{
        "access_token" => "fresh_access",
        "refresh_token" => "fresh_refresh",
        "expires_in" => 3600
      })
    end)
  end

  defp expect_refresh_error(client, status, error) do
    Req.Test.expect(client, fn conn ->
      conn |> Plug.Conn.put_status(status) |> Req.Test.json(%{"error" => error})
    end)
  end

  defp insert_token(scope, provider, expiration \\ :valid, metadata \\ nil) do
    account = if provider == :openai_codex, do: %{"account_id" => "acc-789"}, else: %{}

    %OAuthToken{user_id: scope.user.id}
    |> OAuthToken.changeset(%{
      provider: to_string(provider),
      access_token: "oauth_access",
      refresh_token: "refresh",
      expires_at: oauth_expiration(expiration),
      metadata: metadata || account
    })
    |> Repo.insert!()
  end

  defp oauth_token(scope, provider) do
    OAuthToken |> OAuthToken.for_user_and_provider(scope.user.id, provider) |> Repo.one()
  end

  defp oauth_expiration(:valid), do: DateTime.add(DateTime.utc_now(), 3600, :second)
  defp oauth_expiration(:expired), do: DateTime.add(DateTime.utc_now(), -60, :second)
end
