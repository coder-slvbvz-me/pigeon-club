defmodule PigeonWeb.RaceShowLive do
  @moduledoc "`/ui/races/:race_id` — results of one race, updated live (spec 010)."
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, ResultBreakdown}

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
  def handle_info({:event_ingested, _}, %{assigns: %{refresh_queued: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:event_ingested, _}, socket) do
    schedule_refresh(debounce_ms())
    {:noreply, assign(socket, refresh_queued: true)}
  end

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> assign(refresh_queued: false) |> load()}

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
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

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
    do: "Годинник таймера виправлено за clock_check: зсув #{Format.duration(abs(offset))}"

  defp corrected_title(_), do: nil

  defp schedule_refresh(0), do: send(self(), :refresh)
  defp schedule_refresh(ms), do: Process.send_after(self(), :refresh, ms)

  # Many events arrive in bursts; refresh at most once per interval.
  defp debounce_ms, do: Application.get_env(:pigeon, :ui_refresh_debounce_ms, 500)
end
