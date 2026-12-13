defmodule PigeonWeb.TimerShowLive do
  @moduledoc "`/ui/timers/:timer_id` — events of one timer in `seq` order (spec 012)."
  use PigeonWeb, :live_view

  import PigeonWeb.TimerComponents

  alias Pigeon.Club.Timers
  alias Pigeon.Ingest.Notify
  alias Pigeon.Scoring.Timeline
  alias PigeonWeb.{Format, LiveRefresh}

  @impl true
  def mount(%{"timer_id" => timer_id}, _session, socket) do
    if connected?(socket), do: Notify.subscribe("timer:#{timer_id}")

    {:ok,
     socket
     |> assign(timer_id: timer_id, page_title: "Таймер #{timer_id}", refresh_queued: false)
     |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}
  def handle_info(:refresh, socket), do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket) do
    now = DateTime.utc_now()
    timeline = Timers.get(socket.assigns.timer_id)

    assign(socket,
      timeline: timeline,
      silent?: timeline != nil and Timeline.silent?(timeline, now, Timers.silence_s()),
      updated_at: now
    )
  end

  @impl true
  def render(%{timeline: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:timers}>
      <nav class="text-sm opacity-70">
        <.link navigate={~p"/ui/timers"} class="hover:underline">Таймери</.link> › {@timer_id}
      </nav>
      <h1 class="text-2xl font-semibold">Таймер не знайдено</h1>
      <p id="not-found">
        Таймер <span class="font-mono">{@timer_id}</span> ще нічого не надсилав.
      </p>
    </Layouts.app>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:timers}>
      <nav class="text-sm opacity-70">
        <.link navigate={~p"/ui/timers"} class="hover:underline">Таймери</.link> › {@timer_id}
      </nav>

      <div class="flex flex-wrap items-baseline justify-between gap-4">
        <h1 class="text-2xl font-semibold">Таймер <span class="font-mono">{@timer_id}</span></h1>
        <p class="text-sm opacity-70">оновлено о {Format.local_time(@updated_at)}</p>
      </div>

      <p :if={@silent?} id="silent" role="status" class="rounded bg-error/20 p-3">
        Таймер мовчить з <.time at={@timeline.last_received_at} />.
      </p>

      <section :if={@timeline.anomalies != []} id="anomalies" class="rounded bg-warning/20 p-3">
        <h2 class="font-semibold">Аномалії</h2>
        <ul class="mt-1 list-disc pl-5 text-sm">
          <li :for={a <- @timeline.anomalies}>{anomaly_text(a)}</li>
        </ul>
      </section>

      <section
        :for={seg <- @timeline.segments}
        id={"segment-#{seg.index}"}
        class="space-y-2"
      >
        <h2 class="text-lg font-semibold">
          {segment_title(seg)}
        </h2>
        <p class="text-sm opacity-80">{segment_clock(seg)}</p>
        <table class="w-full text-left text-sm">
          <caption class="sr-only">Події відрізка {seg.index}</caption>
          <thead class="border-b border-base-300">
            <tr>
              <th scope="col" class="py-1 pr-3 text-right">seq</th>
              <th scope="col" class="py-1 pr-3">Подія</th>
              <th scope="col" class="py-1 pr-3">Годинник таймера</th>
              <th scope="col" class="py-1 pr-3">Справжній час</th>
              <th scope="col" class="py-1 pr-3">Деталі</th>
            </tr>
          </thead>
          <tbody :for={e <- Enum.filter(@timeline.events, &(&1.segment == seg.index))}>
            <tr id={"event-#{e.seq}"} class="border-b border-base-200">
              <td class="py-1 pr-3 text-right tabular-nums">{e.seq}</td>
              <td class="py-1 pr-3">{type_label(e.type)}</td>
              <td class="py-1 pr-3 tabular-nums">{Format.clock(e.clock)}</td>
              <td class="py-1 pr-3">
                <.time at={e.true_time} approx={e.status == :corrected} />
                <span :if={e.status == :unverified} class="opacity-70">невідомо</span>
              </td>
              <td class="py-1 pr-3">
                <span :if={e.type == :arrival}>
                  <span class="font-mono">{e.ring}</span>
                  ·
                  <.link
                    navigate={~p"/ui/races/#{e.race_id}"}
                    class="text-primary hover:underline font-mono"
                  >
                    {e.race_id}
                  </.link>
                </span>
                <span :if={e.type == :clock_check}>
                  справжній час <.time at={e.check_true_time} />
                </span>
              </td>
            </tr>
            <tr :if={e.gap_after} id={"gap-after-#{e.seq}"} class="bg-warning/20">
              <td colspan="5" class="py-1 pr-3 text-center">
                {gap_text(e.gap_after)}
              </td>
            </tr>
          </tbody>
        </table>
      </section>
    </Layouts.app>
    """
  end

  defp segment_title(%{index: 0}), do: "До першого вимкнення світла"
  defp segment_title(%{index: i, first_seq: seq}), do: "Після вимкнення світла №#{i} (seq #{seq})"

  defp segment_clock(%{index: 0}), do: "Годинник показує справжній час."

  defp segment_clock(%{status: :corrected, offset_us: offset, check_seq: seq}) do
    "Годинник скинуто. Звірка seq #{seq} дає поправку #{Format.offset(offset)} " <>
      "до кожного показу в цьому відрізку."
  end

  defp segment_clock(%{status: :unverified}),
    do: "Годинник скинуто, звірки ще немає: справжній час подій невідомий."

  defp gap_text({same, same}), do: "Пропущено seq #{same}"
  defp gap_text({from, to}), do: "Пропущено seq #{from}–#{to}"
end
