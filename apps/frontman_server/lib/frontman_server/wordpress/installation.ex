# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServer.WordPress.Installation do
  @moduledoc "Identifies a WordPress installation by its HTTPS origin and installation path."

  alias FrontmanServer.WordPress.Installation.URL

  @max_launch_bytes 512

  def from_input(value) when is_binary(value) and byte_size(value) <= @max_launch_bytes do
    case URL.parse(value) do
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
    case URL.parse(value) do
      {:ok, origin, path, nil} -> {:ok, origin <> String.replace_suffix(path, "/", "")}
      _ -> :error
    end
  end

  @doc "Builds a dashboard destination from the canonical base returned by `from_input/1`."
  def dashboard_url(base, "install") do
    base <>
      "/wp-admin/plugin-install.php" <>
      "?tab=plugin-information&plugin=frontman-agentic-ai-editor"
  end

  def dashboard_url(base, "open") do
    base <> "/wp-admin/admin.php?page=frontman&frontman_intent=assistant"
  end
end
