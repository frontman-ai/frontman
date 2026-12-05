defmodule FrontmanServerWeb.ConnectHandoffHTML do
  use FrontmanServerWeb, :html

  embed_templates "connect_handoff_html/*"

  attr :offers, :list, required: true
  attr :selected, :atom, default: :monthly

  defp plan_choices(assigns) do
    ~H"""
    <fieldset class="space-y-2">
      <legend class="mb-2 text-sm font-medium">Choose billing interval</legend>
      <label
        :for={offer <- @offers}
        class="flex cursor-pointer items-start gap-3 rounded-xl border border-white/10 p-3 text-sm has-[:checked]:border-primary-300"
      >
        <input
          type="radio"
          name="interval"
          id={"checkout-#{offer.interval}"}
          value={offer.interval}
          checked={offer.interval == @selected}
          required
          class="mt-1 accent-primary-300"
        />
        <span>
          <span class="block font-medium">{if offer.interval == :monthly,
            do: "Monthly",
            else: "Yearly"} · {offer.label}</span>
          <span
            :if={offer.trial_days > 0}
            class="mt-1 block text-xs leading-5 text-zinc-400"
          >{offer.trial_days} days free, then {offer.label}. Cancel before the trial ends to avoid a charge.</span>
          <span
            :if={offer.trial_days == 0}
            class="mt-1 block text-xs leading-5 text-zinc-400"
          >Starts at checkout. Renews automatically unless canceled.</span>
        </span>
      </label>
    </fieldset>
    <p class="text-xs leading-5 text-zinc-400">
      Payment method required. Renews automatically unless canceled. Taxes shown at checkout.
    </p>
    """
  end

  defp prices_unavailable(assigns) do
    ~H"""
    <p id="checkout-unavailable" role="status" class="text-sm text-zinc-400">
      Plan prices are temporarily unavailable. Refresh to try again.
    </p>
    """
  end
end
