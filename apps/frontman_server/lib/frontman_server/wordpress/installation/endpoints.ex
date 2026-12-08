# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.WordPress.Installation.Endpoints do
  @moduledoc false

  alias FrontmanServer.WordPress.Installation.URL

  @tools_route "/frontman/v1/tools"

  def matches_catalog?(canonical_base, catalog_url) do
    matches_route?(canonical_base, catalog_url, @tools_route)
  end

  def matches_call?(canonical_base, call_url) do
    matches_route?(canonical_base, call_url, @tools_route <> "/call")
  end

  defp matches_route?(canonical_base, url, route) do
    with {:ok, origin, path, query} <- URL.parse(url),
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
    case URI.decode(route) do
      ^expected ->
        {:ok, path |> String.replace_suffix("/", "") |> String.replace_suffix("/index.php", "")}

      _ ->
        :error
    end
  end

  defp route_base_path(_path, _query, _expected), do: :error
end
