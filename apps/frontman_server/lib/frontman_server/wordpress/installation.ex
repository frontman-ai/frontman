# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.WordPress.Installation do
  @moduledoc "Identifies a WordPress installation by its HTTPS origin and installation path."

  @tools_route "/frontman/v1/tools"
  @max_url_bytes 2048
  @dns_label ~r/\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i
  @numeric_label ~r/\A(?:[0-9]+|0x[0-9a-f]*)\z/i

  def matches_catalog?(canonical_base, catalog_url) do
    with {:ok, origin, path, query} <- parse_url(catalog_url),
         {:ok, base_path} <- catalog_base_path(path, query) do
      canonical_base == origin <> base_path
    else
      _ -> false
    end
  end

  defp catalog_base_path(path, nil) do
    suffixes = ["/index.php/wp-json" <> @tools_route, "/wp-json" <> @tools_route]

    case Enum.find(suffixes, &String.ends_with?(path, &1)) do
      nil -> :error
      suffix -> {:ok, String.replace_suffix(path, suffix, "")}
    end
  end

  defp catalog_base_path(path, "rest_route=" <> route) do
    case URI.decode(route) do
      @tools_route ->
        {:ok, path |> String.replace_suffix("/", "") |> String.replace_suffix("/index.php", "")}

      _ ->
        :error
    end
  end

  defp catalog_base_path(_path, _query), do: :error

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
    decoded = URI.decode(segment)

    with true <- String.valid?(decoded),
         false <- decoded in ["", ".", ".."] do
      not Regex.match?(~r{[%/\\?#\x00-\x1f\x7f]}, decoded)
    else
      _ -> false
    end
  end
end
