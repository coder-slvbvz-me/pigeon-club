defmodule PigeonWeb.TimerIndexLive do
  @moduledoc "`/ui/timers` — every timer with power cuts and anomalies (spec 012)."
  use PigeonWeb, :live_view

  alias Pigeon.Club.Timers
  alias Pigeon.Ingest.Notify
  alias Pigeon.Scoring.Timeline
  alias PigeonWeb.{Format, LiveRefresh}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("events")
    {:ok, socket |> assign(page_title: "Таймери", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}
  def handle_info(:refresh, socket), do: {:noreply, socket |> LiveRefresh.done() |> load()}
  # "events" also carries retries for the journal (spec 014); a repeat changes nothing here
  def handle_info({:event_duplicate, _}, socket), do: {:noreply, socket}

  defp load(socket) do
    now = DateTime.utc_now()

    timers =
      Enum.map(
        Timers.list(),
        &Map.put(&1, :silent?, Timeline.silent?(&1, now, Timers.silence_s()))
      )

    assign(socket, timers: timers, updated_at: now)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:timers}>
      <div class="flex items-baseline justify-between gap-4">
        <h1 class="text-2xl font-semibold">Таймери</h1>
        <p class="text-sm opacity-70">оновлено о {Format.local_time(@updated_at)}</p>
      </div>

      <p :if={@timers == []} id="no-timers" class="rounded border border-base-300 p-6">
        Жоден таймер ще нічого не надіслав.
      </p>

      <div :if={@timers != []} class="overflow-x-auto">
        <table class="w-full text-left" id="timers">
          <caption class="sr-only">Таймери голубʼятень</caption>
          <thead class="border-b border-base-300 text-sm">
            <tr>
              <th scope="col" class="py-2 pr-4">Таймер</th>
              <th scope="col" class="py-2 pr-4 text-right">Подій</th>
              <th scope="col" class="py-2 pr-4 text-right">Заходів</th>
              <th scope="col" class="py-2 pr-4 text-right">Вимкнень світла</th>
              <th scope="col" class="py-2 pr-4 text-right">Аномалій</th>
              <th scope="col" class="py-2 pr-4">Остання подія</th>
            </tr>
          </thead>
          <tbody>
            <tr
              :for={t <- @timers}
              id={"timer-#{t.timer_id}"}
              class="border-b border-base-200 even:bg-base-200/40 hover:bg-base-200"
            >
              <td class="py-2 pr-4">
                <.link
                  navigate={~p"/ui/timers/#{t.timer_id}"}
                  class="text-primary hover:underline font-mono"
                >
                  {t.timer_id}
                </.link>
              </td>
              <td class="py-2 pr-4 text-right tabular-nums">{length(t.events)}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{t.arrivals}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{t.power_cuts}</td>
              <td class="py-2 pr-4 text-right tabular-nums">
                <span class={t.anomalies != [] && "rounded bg-warning/20 px-2"}>
                  {length(t.anomalies)}
                </span>
              </td>
              <td class="py-2 pr-4">
                <.time at={t.last_received_at} />
                <span :if={t.silent?} class="ml-2 rounded bg-error/20 px-2 text-sm">мовчить</span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </Layouts.app>
    """
  end
end
