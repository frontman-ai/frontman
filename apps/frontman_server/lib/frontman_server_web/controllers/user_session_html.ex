# Frontman Server
# Copyright (C) 2025 Frontman AI
#
# Licensed under the AGPL-3.0 — see LICENSE for details.
# Additional terms apply — see AI-SUPPLEMENTARY-TERMS.md

defmodule FrontmanServerWeb.UserSessionHTML do
  use FrontmanServerWeb, :html

  embed_templates "user_session_html/*"

  defp trial_days,
    do: Application.fetch_env!(:frontman_server, :stripe) |> Keyword.fetch!(:trial_days)

  attr :request, :map, default: nil

  def embedded_request(assigns) do
    ~H"""
    <input :if={@request} type="hidden" name="embedded_origin" value={@request["origin"]} />
    <input :if={@request} type="hidden" name="embedded_state" value={@request["state"]} />
    """
  end
end
