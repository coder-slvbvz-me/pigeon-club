defmodule PigeonWeb.TimerIndexLive do
  @moduledoc "`/ui/timers` — every timer with power cuts and anomalies (spec 012)."
  use PigeonWeb, :live_view

  alias Pigeon.Club.Timers
  alias Pigeon.Ingest.Notify
  alias Pigeon.Scoring.Timeline
  alias PigeonWeb.{Format, Grid, LiveRefresh}

  import PigeonWeb.TimerComponents, only: [anomaly_text: 1]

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

    assign(socket, timers: timers, rows: Enum.map(timers, &row/1), updated_at: now)
  end

  defp row(t) do
    href = ~p"/ui/timers/#{t.timer_id}"
    n = length(t.anomalies)

    %{
      id: t.timer_id,
      href: href,
      tone: if(t.silent?, do: "bad"),
      x:
        if(n > 0,
          do: [%{kind: "list", title: "Аномалії", items: Enum.map(t.anomalies, &anomaly_text/1)}]
        ),
      c: %{
        "timer" => Grid.cell(t.timer_id, href: href),
        "events" => Grid.num(length(t.events), Format.integer(length(t.events))),
        "arrivals" => Grid.num(t.arrivals, Format.integer(t.arrivals)),
        "cuts" =>
          if(t.power_cuts > 0,
            do: Grid.cell("⚡ #{t.power_cuts}", sort: t.power_cuts),
            else: Grid.cell("—", sort: 0)
          ),
        "anomalies" =>
          if(n > 0,
            do: Grid.cell("#{n}", badge: :warn, sort: n),
            else: Grid.cell("—", sort: 0)
          ),
        "last" => Grid.time(t.last_received_at),
        "state" =>
          if(t.silent?,
            do: Grid.cell("мовчить", badge: :bad, tip: "Давно нічого не надсилав"),
            else: Grid.cell("на зв'язку", badge: :ok)
          )
      }
    }
  end

  defp columns do
    [
      Grid.col(:timer, "Таймер", type: :mono, width: 170),
      Grid.col(:events, "Подій", type: :num, width: 110),
      Grid.col(:arrivals, "Заходів", type: :num, width: 120),
      Grid.col(:cuts, "Вимкнень світла", type: :num, width: 160),
      Grid.col(:anomalies, "Аномалії", type: :badge, width: 130),
      Grid.col(:last, "Остання подія", type: :time, width: 210),
      Grid.col(:state, "Стан", type: :badge, width: 150)
    ]
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :columns, columns())

    ~H"""
    <Layouts.app flash={@flash} active={:timers}>
      <Layouts.page_header title="Таймери" updated_at={@updated_at}>
        <:subtitle>
          Таймери голубʼятень: скільки надіслали, коли вимикали світло і що в їхній історії підозріле.
        </:subtitle>
      </Layouts.page_header>

      <div :if={@timers == []} id="no-timers" class="empty-state">
        <strong>Жоден таймер ще нічого не надіслав</strong>
        Щойно перший таймер надішле подію, він з'явиться тут.
      </div>

      <Grid.grid
        :if={@timers != []}
        id="timers"
        label="Таймери"
        file="taimery"
        columns={@columns}
        rows={@rows}
      />
    </Layouts.app>
    """
  end
end
