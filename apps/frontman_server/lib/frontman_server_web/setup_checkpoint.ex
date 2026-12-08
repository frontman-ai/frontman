defmodule FrontmanServerWeb.SetupCheckpoint do
  @moduledoc false

  alias FrontmanServer.{Billing, WordPress}

  def load(scope, target, selection) do
    {has_sites?, sites} = sites_for_target(scope, target)
    access = Billing.subscription_access(scope)
    selected = select(sites, selection)

    %{
      sites: sites,
      has_sites?: has_sites?,
      selected: selected,
      access: access,
      target: target,
      blocker: blocker(sites, selected, access),
      revision:
        {scope.user.id, has_sites?, sites, access, target}
        |> :erlang.term_to_binary()
        |> then(&:crypto.hash(:sha256, &1))
        |> Base.url_encode64(padding: false)
    }
  end

  defp sites_for_target(scope, nil) do
    sites = WordPress.list_sites(scope)
    {sites != [], sites}
  end

  defp sites_for_target(scope, target) do
    case WordPress.connection_status_for_installation(scope, target) do
      :no_connected_sites -> {false, []}
      :installation_not_connected -> {true, []}
      {:connected, site} -> {true, [site]}
    end
  end

  defp select([site], {:display, _}), do: site
  defp select([site], {:submitted, id}) when id in [nil, ""], do: site
  defp select(sites, {_source, id}), do: Enum.find(sites, &(&1.id == id))

  defp blocker([], _, _), do: :site_required
  defp blocker(_, nil, _), do: :site_selection_required
  defp blocker(_, _, :none), do: :subscription_required
  defp blocker(_, _, {:inactive, _}), do: :subscription_inactive
  defp blocker(_, _, {:allowed, _}), do: :none
end
