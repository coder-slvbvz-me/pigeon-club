defmodule PigeonWeb.ResultBreakdown do
  @moduledoc """
  Where a bird's result comes from (spec 011): every arrival with the reason
  it was counted or ignored, the clock correction, the ring chain and the
  speed formula with the numbers filled in. Only renders what
  `Pigeon.Scoring` returned.
  """
  use Phoenix.Component
  use PigeonWeb, :verified_routes

  import PigeonWeb.RaceComponents
  alias PigeonWeb.Format

  @notes %{
    counted: "зараховано",
    before_release: "до випуску — не враховується",
    repeat: "повторний захід — враховується лише перший",
    unknown_time: "час невідомий: світло вимикали, звірки годинника ще немає",
    not_first: "міг бути не першим: раніше є захід з невідомим часом"
  }

  attr :bird, :map, required: true, doc: "a ranked or unranked bird from `Scoring.Result`"
  attr :release_at, DateTime, required: true

  def breakdown(assigns) do
    ~H"""
    <div class="space-y-3 py-3 text-sm" id={"breakdown-#{@bird.ring}"}>
      <dl class="grid grid-cols-[max-content_1fr] gap-x-4 gap-y-1">
        <dt class="opacity-70">Птах</dt>
        <dd>
          <.link navigate={~p"/ui/birds/#{@bird.ring}"} class="text-primary hover:underline">
            історія сезону
          </.link>
        </dd>
        <dt class="opacity-70">Голубʼятня</dt>
        <dd>{@bird.loft_id}</dd>
        <dt class="opacity-70">Відстань</dt>
        <dd>
          {if @bird.distance_m,
            do: Format.integer(@bird.distance_m) <> " м",
            else: "немає в перегонах"}
        </dd>
        <dt class="opacity-70">Випуск</dt>
        <dd><.time at={@release_at} /></dd>
      </dl>

      <p :if={@bird.arrivals == []} class="opacity-70">Таймери не надсилали заходів цього птаха.</p>

      <table :if={@bird.arrivals != []} class="w-full text-left">
        <caption class="sr-only">Усі заходи птаха в цих перегонах</caption>
        <thead class="border-b border-base-300">
          <tr>
            <th scope="col" class="py-1 pr-3">Таймер · seq</th>
            <th scope="col" class="py-1 pr-3">Кільце</th>
            <th scope="col" class="py-1 pr-3">Годинник таймера</th>
            <th scope="col" class="py-1 pr-3">Справжній час</th>
            <th scope="col" class="py-1 pr-3">Висновок</th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={a <- @bird.arrivals}
            id={"arrival-#{a.timer_id}-#{a.seq}"}
            class={["border-b border-base-200", a.counted? && "font-semibold"]}
          >
            <td class="py-1 pr-3 font-mono">
              <.link navigate={~p"/ui/timers/#{a.timer_id}"} class="text-primary hover:underline">
                {a.timer_id}
              </.link>
              · #{a.seq}
            </td>
            <td class="py-1 pr-3 font-mono">{Enum.join(a.ring_chain, " → ")}</td>
            <td class="py-1 pr-3 tabular-nums">{Format.clock(a.clock)}</td>
            <td class="py-1 pr-3">
              <.time at={a.true_time} approx={a.clock_status == :corrected} />
              <div :if={a.clock_status == :corrected} class="text-xs opacity-80">
                світло вимкнули (power_on #{a.power_on_seq}), годинник звірено (clock_check #{a.check_seq}),
                поправка {Format.offset(a.offset_us)}
              </div>
              <div :if={a.clock_status == :unverified} class="text-xs opacity-80">
                світло вимкнули (power_on #{a.power_on_seq}), звірки ще немає
              </div>
            </td>
            <td class="py-1 pr-3">{note(a.note)}</td>
          </tr>
        </tbody>
      </table>

      <p :if={Map.get(@bird, :speed)} id={"formula-#{@bird.ring}"} class="tabular-nums">
        Швидкість = відстань ÷ хвилини польоту = {Format.integer(@bird.distance_m)} м ÷ ({Format.seconds(
          @bird.flight_us
        )} с ÷ 60) = <strong>{Format.speed(@bird.speed)}</strong>
        <span class="opacity-70">(округлення до сотих, половина — вгору)</span>
      </p>
      <p :if={Map.get(@bird, :reason)}>
        <.status status={@bird.reason} /> {reason_text(@bird.reason)}
      </p>
    </div>
    """
  end

  defp note(key), do: Map.fetch!(@notes, key)
end
