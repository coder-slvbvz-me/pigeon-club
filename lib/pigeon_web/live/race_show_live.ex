defmodule PigeonWeb.RaceShowLive do
  @moduledoc "`/ui/races/:race_id` — results of one race, updated live (spec 010)."
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.LiveRefresh
  alias PigeonWeb.{Format, ResultBreakdown, TimerComponents}

  @impl true
  def mount(%{"race_id" => race_id}, _session, socket) do
    # Ring replacements and clock checks can change any race, so listen to all.
    if connected?(socket), do: Notify.subscribe("races")

    {:ok,
     socket
     |> assign(race_id: race_id, page_title: race_id, refresh_queued: false, open: MapSet.new())
     |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> LiveRefresh.done() |> load()}

  @impl true
  def handle_event("toggle", %{"ring" => ring}, socket) do
    open = socket.assigns.open

    open =
      if MapSet.member?(open, ring), do: MapSet.delete(open, ring), else: MapSet.put(open, ring)

    {:noreply, assign(socket, open: open)}
  end

  defp load(socket) do
    assign(socket,
      result: Pigeon.Club.race_results!(socket.assigns.race_id),
      updated_at: DateTime.utc_now()
    )
  end

  @impl true
  def render(%{result: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <nav class="text-sm opacity-70">
        <.link navigate={~p"/ui/races"} class="hover:underline">Перегони</.link> › {@race_id}
      </nav>
      <h1 class="text-2xl font-semibold">Перегони не знайдено</h1>
      <p id="not-found">
        Клуб ще не оголошував перегони <span class="font-mono">{@race_id}</span>.
        Якщо таймери вже надсилають заходи, результати з'являться, щойно прийде подія <code>race</code>.
      </p>
    </Layouts.app>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <nav class="text-sm opacity-70">
        <.link navigate={~p"/ui/races"} class="hover:underline">Перегони</.link> › {@race_id}
      </nav>

      <div class="flex flex-wrap items-baseline justify-between gap-4">
        <h1 class="text-2xl font-semibold">
          Перегони <span class="font-mono">{@race_id}</span>
        </h1>
        <p class="text-sm opacity-70">
          Випуск <.time at={@result.release_at} /> · оновлено о {Format.local_time(@updated_at)}
        </p>
      </div>

      <p :if={@result.ranked == []} id="nobody-yet" class="rounded border border-base-300 p-6">
        Ще ніхто не долетів.
      </p>

      <div :if={@result.ranked != []} class="overflow-x-auto">
        <table class="w-full text-left" id="results">
          <caption class="sr-only">Результати: від найшвидшого до найповільнішого</caption>
          <thead class="border-b border-base-300 text-sm">
            <tr>
              <th scope="col" class="py-2 pr-4 text-right">Місце</th>
              <th scope="col" class="py-2 pr-4">Кільце</th>
              <th scope="col" class="py-2 pr-4">Голубʼятня</th>
              <th scope="col" class="py-2 pr-4 text-right">Відстань</th>
              <th scope="col" class="py-2 pr-4">Захід</th>
              <th scope="col" class="py-2 pr-4 text-right">Час польоту</th>
              <th scope="col" class="py-2 pr-4 text-right">Швидкість</th>
              <th scope="col" class="py-2 pr-4">Статус</th>
            </tr>
          </thead>
          <tbody :for={r <- @result.ranked}>
            <tr
              id={"ring-#{r.ring}"}
              class="border-b border-base-200 even:bg-base-200/40 hover:bg-base-200"
            >
              <td class="py-2 pr-4 text-right tabular-nums">{r.place}</td>
              <td class="py-2 pr-4 font-mono">
                <.toggle ring={r.ring} open={MapSet.member?(@open, r.ring)} />
                <span :if={r.arrival.ring != r.ring} class="text-sm opacity-80">
                  → {r.arrival.ring} (замінено)
                </span>
              </td>
              <td class="py-2 pr-4">{r.loft_id}</td>
              <td class="py-2 pr-4 text-right tabular-nums" title={"#{r.distance_m} м"}>
                {Format.distance(r.distance_m)}
              </td>
              <td class="py-2 pr-4">
                <.time at={r.arrival.true_time} approx={r.arrival.clock_status == :corrected} />
              </td>
              <td class="py-2 pr-4 text-right tabular-nums">{Format.duration(r.flight_us)}</td>
              <td class="py-2 pr-4 text-right tabular-nums font-medium">{Format.speed(r.speed)}</td>
              <td class="py-2 pr-4">
                <.status status={r.arrival.clock_status} title={corrected_title(r.arrival)} />
              </td>
            </tr>
            <tr :if={MapSet.member?(@open, r.ring)} class="bg-base-200/30">
              <td colspan="8" class="px-4">
                <ResultBreakdown.breakdown bird={r} release_at={@result.release_at} />
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <section :if={@result.unranked != []} id="unranked">
        <h2 class="text-lg font-semibold">Не класифіковано</h2>
        <table class="w-full text-left">
          <caption class="sr-only">Учасники без результату і причина</caption>
          <thead class="border-b border-base-300 text-sm">
            <tr>
              <th scope="col" class="py-2 pr-4">Кільце</th>
              <th scope="col" class="py-2 pr-4">Голубʼятня</th>
              <th scope="col" class="py-2 pr-4">Статус</th>
              <th scope="col" class="py-2 pr-4">Причина</th>
            </tr>
          </thead>
          <tbody :for={u <- @result.unranked}>
            <tr id={"ring-#{u.ring}"} class="border-b border-base-200">
              <td class="py-2 pr-4 font-mono">
                <.toggle ring={u.ring} open={MapSet.member?(@open, u.ring)} />
              </td>
              <td class="py-2 pr-4">{u.loft_id}</td>
              <td class="py-2 pr-4"><.status status={u.reason} /></td>
              <td class="py-2 pr-4 text-sm">{reason_text(u.reason)}</td>
            </tr>
            <tr :if={MapSet.member?(@open, u.ring)} class="bg-base-200/30">
              <td colspan="4" class="px-4">
                <ResultBreakdown.breakdown bird={u} release_at={@result.release_at} />
              </td>
            </tr>
          </tbody>
        </table>
      </section>

      <section :if={@result.not_entered != []} id="not-entered">
        <h2 class="text-lg font-semibold">Заходи поза заявкою</h2>
        <p class="text-sm opacity-70">
          Таймери зафіксували ці кільця, але їх немає в заявці і їх не вдалося звести до заявки через заміну кільця.
        </p>
        <ul class="mt-2 space-y-1 text-sm">
          <li :for={a <- @result.not_entered}>
            <span class="font-mono">{a.ring}</span>
            · таймер <span class="font-mono">{a.timer_id}</span>
            #{a.seq} · <.time at={a.true_time} approx={a.clock_status == :corrected} />
            <.status status={:not_entered} />
            <span :if={a.reason != :not_entered} class="opacity-80">{entry_error(a.reason)}</span>
          </li>
        </ul>
      </section>

      <section :if={@result.anomalies != []} id="anomalies" class="rounded bg-warning/20 p-3">
        <h2 class="font-semibold">Аномалії</h2>
        <p class="text-sm opacity-80">
          Те, що могло вплинути на результат і варто перевірити. Розрахунок за протоколом це вже врахував.
        </p>
        <ul class="mt-1 list-disc pl-5 text-sm">
          <li :for={a <- @result.anomalies}>
            <.race_anomaly anomaly={a} />
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  attr :anomaly, :any, required: true

  defp race_anomaly(%{anomaly: {:timer, id, a}} = assigns) do
    assigns = assign(assigns, timer_id: id, text: TimerComponents.anomaly_text(a))

    ~H"""
    Таймер <.link
      navigate={~p"/ui/timers/#{@timer_id}"}
      class="text-primary hover:underline font-mono"
    >
      {@timer_id}
    </.link>: {@text}
    """
  end

  defp race_anomaly(%{anomaly: {:rings, a}} = assigns) do
    assigns = assign(assigns, text: ring_anomaly_text(a))

    ~H"""
    Заміни кілець: {@text}
    """
  end

  defp ring_anomaly_text({:branching, old, news}),
    do:
      "кільце #{old} замінювали кілька разів (#{Enum.join(news, ", ")}). Заходи з будь-яким із них зараховуються птахові #{old}."

  defp ring_anomaly_text({:merge, new, olds}),
    do:
      "нове кільце #{new} указане для кількох птахів (#{Enum.join(olds, ", ")}). Його заходи нікому не зараховано."

  defp ring_anomaly_text({:cycle, rings}),
    do:
      "заміни утворюють коло (#{Enum.join(rings, " → ")}). Заходи з цими кільцями не зараховано."

  defp entry_error(:ambiguous), do: "— кільце вказане як заміна для кількох птахів"
  defp entry_error(:cycle), do: "— заміни кілець утворюють коло"

  defp entry_error(:ring_conflict),
    do: "— кільце заявлене за одним птахом і водночас є заміною іншого"

  attr :ring, :string, required: true
  attr :open, :boolean, required: true

  defp toggle(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="toggle"
      phx-value-ring={@ring}
      aria-expanded={to_string(@open)}
      aria-controls={"breakdown-#{@ring}"}
      title="Звідки цей результат"
      class="text-primary hover:underline"
    >
      <span aria-hidden="true">{if @open, do: "▾", else: "▸"}</span> {@ring}
    </button>
    """
  end

  defp corrected_title(%{clock_status: :corrected, offset_us: offset}),
    do:
      "Годинник таймера скидався; час виправлено за clock_check, поправка #{Format.offset(offset)}"

  defp corrected_title(_), do: nil
end
