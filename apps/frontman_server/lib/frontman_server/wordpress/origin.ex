# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.WordPress.Origin do
  @moduledoc false

  @doc """
  Reads a connection using its original, permissive URI syntax. A saved catalog
  need not identify a matchable installation.
  """
  def parse_connection(url), do: URI.parse(url)

  def key(%{scheme: scheme, host: host} = uri)
      when is_binary(scheme) and is_binary(host) and byte_size(host) > 0 do
    with "https" <- String.downcase(scheme),
         nil <- Map.get(uri, :userinfo),
         nil <- Map.get(uri, :fragment) do
      {:ok, {String.downcase(host), Map.get(uri, :port, 443)}}
    else
      _ -> {:error, :invalid_url}
    end
  end

  def key(_uri), do: {:error, :invalid_url}
end
