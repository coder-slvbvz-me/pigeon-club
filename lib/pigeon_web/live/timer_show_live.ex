defmodule PigeonWeb.TimerShowLive do
  @moduledoc "`/ui/timers/:timer_id` — events of one timer in `seq` order (spec 012)."
  use PigeonWeb, :live_view

  import PigeonWeb.TimerComponents

  alias Pigeon.Club.Timers
  alias Pigeon.Ingest.Notify
  alias Pigeon.Scoring.Timeline
  alias PigeonWeb.{Format, Grid, LiveRefresh}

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
      rows: if(timeline, do: Enum.map(timeline.events, &row(&1, timeline.segments)), else: []),
      silent?: timeline != nil and Timeline.silent?(timeline, now, Timers.silence_s()),
      updated_at: now
    )
  end

  defp row(e, segments) do
    %{
      id: to_string(e.seq),
      tone: if(e.gap_after, do: "warn"),
      c: %{
        "seq" => Grid.num(e.seq, to_string(e.seq)),
        "segment" => segment_cell(Enum.find(segments, &(&1.index == e.segment))),
        "type" => Grid.cell(type_label(e.type), badge: type_tone(e.type)),
        "clock" =>
          Grid.cell(Format.clock(e.clock), sort: DateTime.to_unix(e.clock, :microsecond)),
        "true" =>
          if(e.status == :unverified,
            do: Grid.cell("невідомо", badge: :bad, tip: "Годинник скинуто, звірки ще немає"),
            else: Grid.time(e.true_time, approx: e.status == :corrected)
          ),
        "ring" =>
          if(e.ring, do: Grid.cell(e.ring, href: ~p"/ui/birds/#{e.ring}"), else: Grid.blank()),
        "race" =>
          if(e.race_id,
            do: Grid.cell(e.race_id, href: ~p"/ui/races/#{e.race_id}"),
            else: Grid.blank()
          ),
        "details" => details(e)
      }
    }
  end

  defp segment_cell(%{index: 0}), do: Grid.cell("до вимкнень", sort: 0)
  defp segment_cell(%{index: i}), do: Grid.cell("після №#{i}", sort: i)

  defp details(%{gap_after: gap}) when not is_nil(gap),
    do: Grid.cell("далі " <> String.downcase(gap_text(gap)), badge: :warn)

  defp details(%{type: :clock_check, check_true_time: t}) when not is_nil(t),
    do: Grid.cell("справжній час " <> Format.local(t), tip: "UTC: " <> Format.utc(t))

  defp details(_), do: Grid.blank()

  defp type_tone(:arrival), do: :ok
  defp type_tone(:power_on), do: :warn
  defp type_tone(:clock_check), do: :info

  defp columns do
    [
      Grid.col(:seq, "seq", type: :num, width: 90),
      Grid.col(:segment, "Відрізок", width: 140, filter: :select),
      Grid.col(:type, "Подія", type: :badge, width: 200),
      Grid.col(:clock, "Годинник таймера", type: :mono, width: 200),
      Grid.col(true, "Справжній час", type: :time, width: 210),
      Grid.col(:ring, "Кільце", type: :ring, width: 170),
      Grid.col(:race, "Перегони", type: :mono, width: 140),
      Grid.col(:details, "Деталі", width: 280)
    ]
  end

  @impl true
  def render(%{timeline: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:timers}>
      <Layouts.page_header title={@timer_id} crumbs={[{"Таймери", ~p"/ui/timers"}]} />
      <div id="not-found" class="empty-state">
        <strong>Таймер не знайдено</strong>
        <span>Таймер <span class="mono">{@timer_id}</span> ще нічого не надсилав.</span>
      </div>
    </Layouts.app>
    """
  end

  def render(assigns) do
    assigns = assign(assigns, :columns, columns())

    ~H"""
    <Layouts.app flash={@flash} active={:timers}>
      <Layouts.page_header
        title={@timer_id}
        crumbs={[{"Таймери", ~p"/ui/timers"}]}
        updated_at={@updated_at}
      />

      <p :if={@silent?} id="silent" role="status" class="callout" data-tone="bad">
        Таймер мовчить з <.time at={@timeline.last_received_at} />.
      </p>

      <section class="section" aria-label="Відрізки годинника">
        <div class="segments">
          <div
            :for={seg <- @timeline.segments}
            id={"segment-#{seg.index}"}
            class="segment"
            data-tone={segment_tone(seg)}
            style={"flex-grow: #{max(Enum.count(@timeline.events, &(&1.segment == seg.index)), 1)}"}
          >
            <p class="segment-title">
              <span>{segment_title(seg)}</span>
              <span class="section-count">
                {Enum.count(@timeline.events, &(&1.segment == seg.index))} под.
              </span>
            </p>
            <p>{segment_clock(seg)}</p>
          </div>
        </div>
      </section>

      <section
        :if={@timeline.anomalies != []}
        id="anomalies"
        class="callout"
        data-tone="warn"
      >
        <p class="callout-title">
          Аномалії <span class="count">{length(@timeline.anomalies)}</span>
        </p>
        <ul>
          <li :for={a <- Enum.take(@timeline.anomalies, 5)}>{anomaly_text(a)}</li>
        </ul>
        <details :if={length(@timeline.anomalies) > 5}>
          <summary>Ще {length(@timeline.anomalies) - 5}</summary>
          <ul>
            <li :for={a <- Enum.drop(@timeline.anomalies, 5)}>{anomaly_text(a)}</li>
          </ul>
        </details>
      </section>

      <section class="section">
        <div class="section-head">
          <h2 class="section-title">Події</h2>
          <span class="section-count">у порядку seq</span>
        </div>
        <Grid.grid
          id="timer-events"
          label={"Події таймера #{@timer_id}"}
          file={"taimer-#{@timer_id}"}
          columns={@columns}
          rows={@rows}
        />
      </section>
    </Layouts.app>
    """
  end

  defp segment_tone(%{index: 0}), do: nil
  defp segment_tone(%{status: :corrected}), do: "warn"
  defp segment_tone(%{status: :unverified}), do: "bad"
  defp segment_tone(_), do: nil

  defp segment_title(%{index: 0}), do: "До першого вимкнення світла"
  defp segment_title(%{index: i, first_seq: seq}), do: "⚡ Після вимкнення №#{i} (seq #{seq})"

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
