# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.WordPress.Installation do
  @moduledoc "Identifies a WordPress installation by its HTTPS origin and installation path."

  @tools_route "/frontman/v1/tools"
  @max_url_bytes 2048
  # Leave room for the rest of the signed browser session when saving a launch target.
  @max_launch_bytes 512
  @dns_label ~r/\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i
  @numeric_label ~r/\A(?:[0-9]+|0x[0-9a-f]*)\z/i

  @spec from_input(term()) :: {:ok, String.t()} | :error
  def from_input(value) when is_binary(value) and byte_size(value) <= @max_launch_bytes do
    case parse_url(value) do
      {:ok, origin, path, nil} ->
        base_path =
          path
          |> String.replace_suffix("/", "")
          |> String.replace(~r{/wp-admin(?:/.*)?$|/frontman$}, "")
          |> String.replace_suffix("/index.php", "")

        {:ok, origin <> base_path}

      _ ->
        :error
    end
  end

  def from_input(_value), do: :error

  @doc "Reads an installation base (not an admin or editor launch URL) reported by WordPress."
  def site_base(value) do
    case parse_url(value) do
      {:ok, origin, path, nil} -> {:ok, origin <> String.replace_suffix(path, "/", "")}
      _ -> :error
    end
  end

  @doc "Builds a dashboard destination from the canonical base returned by `from_input/1`."
  @spec dashboard_url(String.t(), String.t()) :: String.t()
  def dashboard_url(base, "install") do
    base <>
      "/wp-admin/plugin-install.php" <>
      "?tab=plugin-information&plugin=frontman-agentic-ai-editor"
  end

  def dashboard_url(base, "open") do
    base <> "/wp-admin/admin.php?page=frontman&frontman_intent=assistant"
  end

  @spec matches_catalog?(String.t(), term()) :: boolean()
  def matches_catalog?(canonical_base, catalog_url) do
    matches_route?(canonical_base, catalog_url, @tools_route)
  end

  def matches_call?(canonical_base, call_url) do
    matches_route?(canonical_base, call_url, @tools_route <> "/call")
  end

  defp matches_route?(canonical_base, url, route) do
    with {:ok, origin, path, query} <- parse_url(url),
         {:ok, base_path} <- route_base_path(path, query, route) do
      canonical_base == origin <> base_path
    else
      _ -> false
    end
  end

  defp route_base_path(path, nil, route) do
    suffixes = ["/index.php/wp-json" <> route, "/wp-json" <> route]

    case Enum.find(suffixes, &String.ends_with?(path, &1)) do
      nil -> :error
      suffix -> {:ok, String.replace_suffix(path, suffix, "")}
    end
  end

  defp route_base_path(path, "rest_route=" <> route, expected) do
    # Match the entire query rather than collapsing duplicate route parameters into a map.
    case URI.decode(route) do
      ^expected ->
        {:ok, path |> String.replace_suffix("/", "") |> String.replace_suffix("/index.php", "")}

      _ ->
        :error
    end
  end

  defp route_base_path(_path, _query, _expected), do: :error

  defp parse_url(value) when is_binary(value) and byte_size(value) in 1..@max_url_bytes do
    with true <- String.valid?(value),
         %{scheme: scheme, host: host, path: path} = uri <- :uri_string.parse(value),
         "https" <- String.downcase(scheme),
         nil <- uri[:userinfo],
         nil <- uri[:fragment],
         port when port in 1..65_535 <- Map.get(uri, :port, 443),
         {:ok, host} <- canonical_host(host),
         true <- safe_path?(path) do
      origin = URI.to_string(%URI{scheme: "https", host: host, port: port})
      {:ok, origin, path, uri[:query]}
    else
      _ -> :error
    end
  end

  defp parse_url(_value), do: :error

  defp canonical_host(host) do
    case :inet.parse_strict_address(String.to_charlist(host)) do
      {:ok, address} ->
        {:ok, to_string(:inet.ntoa(address))}

      {:error, :einval} ->
        labels = String.split(host, ".")

        with true <- byte_size(host) <= 253,
             true <- Enum.all?(labels, &Regex.match?(@dns_label, &1)),
             false <- Regex.match?(@numeric_label, List.last(labels)) do
          {:ok, String.downcase(host)}
        else
          _ -> :error
        end
    end
  end

  defp safe_path?(path) when path in ["", "/"], do: true

  defp safe_path?("/" <> path) do
    path |> String.replace_suffix("/", "") |> String.split("/") |> Enum.all?(&safe_segment?/1)
  end

  defp safe_segment?(segment) do
    # A browser or server can reinterpret an encoded separator or dot segment.
    decoded = URI.decode(segment)

    with true <- String.valid?(decoded),
         false <- decoded in ["", ".", ".."] do
      not Regex.match?(~r{[%/\\?#\x00-\x1f\x7f]}, decoded)
    else
      _ -> false
    end
  end
end
