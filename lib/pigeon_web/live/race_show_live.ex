defmodule PigeonWeb.RaceShowLive do
  @moduledoc """
  `/ui/races/:race_id` — results of one race, updated live (spec 010).
  Each row expands into where its result comes from (spec 011);
  `?ring=` opens a row expanded, so the link can be shared.
  """
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, Grid, LiveRefresh, RaceComponents, ResultBreakdown, TimerComponents}

  @impl true
  def mount(%{"race_id" => race_id}, _session, socket) do
    # Ring replacements and clock checks can change any race, so listen to all.
    if connected?(socket), do: Notify.subscribe("races")

    {:ok,
     socket
     |> assign(race_id: race_id, page_title: race_id, refresh_queued: false)
     |> load()}
  end

  @impl true
  def handle_params(params, _uri, socket),
    do: {:noreply, assign(socket, open: List.wrap(params["ring"]))}

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket) do
    result = Pigeon.Club.race_results!(socket.assigns.race_id)

    socket
    |> assign(result: result, updated_at: DateTime.utc_now())
    |> assign_rows(result)
  end

  defp assign_rows(socket, nil), do: socket

  defp assign_rows(socket, result) do
    best = with %{speed: s} <- List.first(result.ranked), do: Decimal.to_float(s)

    assign(socket,
      ranked_rows: Enum.map(result.ranked, &ranked_row(&1, result, best)),
      unranked_rows: Enum.map(result.unranked, &unranked_row(&1, result)),
      outside_rows: Enum.map(result.not_entered, &outside_row/1)
    )
  end

  defp ranked_row(r, result, best) do
    replaced = r.arrival.ring != r.ring

    %{
      id: r.ring,
      tone: if(r.arrival.clock_status == :corrected, do: "warn"),
      x: ResultBreakdown.blocks(r, result.release_at),
      c: %{
        "place" => Grid.num(r.place, to_string(r.place)),
        "ring" =>
          Grid.cell(r.ring,
            sub: if(replaced, do: "→ #{r.arrival.ring} (замінено)"),
            tip: "Звідки цей результат — розгорніть рядок"
          ),
        "loft" => Grid.cell(r.loft_id),
        "distance" =>
          Grid.num(r.distance_m, Format.distance(r.distance_m),
            tip: Format.integer(r.distance_m) <> " м",
            export: Format.distance(r.distance_m)
          ),
        "arrival" =>
          Grid.time(r.arrival.true_time,
            approx: r.arrival.clock_status == :corrected,
            same_day: result.release_at
          ),
        "flight" =>
          Grid.num(r.flight_us, Format.hms(r.flight_us),
            tip: Format.duration(r.flight_us),
            export: Format.hms(r.flight_us)
          ),
        "speed" =>
          Grid.num(r.speed, Format.speed(r.speed),
            bar: if(best && best > 0, do: Decimal.to_float(r.speed) / best)
          ),
        "status" =>
          RaceComponents.status_cell(r.arrival.clock_status, tip: corrected_title(r.arrival))
      }
    }
  end

  defp unranked_row(u, result) do
    %{
      id: u.ring,
      tone: if(u.reason == :unverified_clock, do: "bad"),
      x: ResultBreakdown.blocks(u, result.release_at),
      c: %{
        "ring" => Grid.cell(u.ring),
        "loft" => Grid.cell(u.loft_id),
        "status" => RaceComponents.status_cell(u.reason),
        "reason" =>
          Grid.cell(RaceComponents.reason_text(u.reason),
            tip: RaceComponents.reason_text(u.reason)
          )
      }
    }
  end

  defp outside_row(a) do
    %{
      id: "#{a.timer_id}-#{a.seq}",
      c: %{
        "ring" => Grid.cell(a.ring),
        "timer" => Grid.cell(a.timer_id, href: ~p"/ui/timers/#{a.timer_id}"),
        "seq" => Grid.num(a.seq, to_string(a.seq)),
        "time" => Grid.time(a.true_time, approx: a.clock_status == :corrected),
        "reason" =>
          if(a.reason == :not_entered,
            do: RaceComponents.status_cell(:not_entered),
            else: Grid.cell(entry_error(a.reason), badge: :bad)
          )
      }
    }
  end

  defp ranked_columns do
    [
      Grid.col(:place, "Місце", type: :place, width: 92),
      Grid.col(:ring, "Кільце", type: :ring, width: 170),
      Grid.col(:loft, "Голубʼятня", width: 124, filter: :select),
      Grid.col(:distance, "Відстань", type: :num, width: 116),
      Grid.col(:arrival, "Захід", type: :time, width: 124),
      Grid.col(:flight, "Політ", type: :num, width: 104, tip: "Від випуску до заходу"),
      Grid.col(:speed, "Швидкість", type: :num, width: 160),
      Grid.col(:status, "Статус", type: :badge, width: 150)
    ]
  end

  defp unranked_columns do
    [
      Grid.col(:ring, "Кільце", type: :ring, width: 200),
      Grid.col(:loft, "Голубʼятня", width: 130, filter: :select),
      Grid.col(:status, "Статус", type: :badge, width: 180),
      Grid.col(:reason, "Причина", width: 560)
    ]
  end

  defp outside_columns do
    [
      Grid.col(:ring, "Кільце", type: :ring, width: 180),
      Grid.col(:timer, "Таймер", type: :mono, width: 150),
      Grid.col(:seq, "seq", type: :num, width: 90),
      Grid.col(:time, "Час", type: :time, width: 200),
      Grid.col(:reason, "Чому не зараховано", type: :badge, width: 420)
    ]
  end

  @impl true
  def render(%{result: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:races}>
      <Layouts.page_header title={@race_id} crumbs={[{"Перегони", ~p"/ui/races"}]} />
      <div id="not-found" class="empty-state">
        <strong>Перегони не знайдено</strong>
        <span>
          Клуб ще не оголошував перегони <span class="mono">{@race_id}</span>.
          Якщо таймери вже надсилають заходи, результати з'являться, щойно прийде подія <code>race</code>.
        </span>
      </div>
    </Layouts.app>
    """
  end

  def render(assigns) do
    assigns =
      assign(assigns,
        ranked_columns: ranked_columns(),
        unranked_columns: unranked_columns(),
        outside_columns: outside_columns()
      )

    ~H"""
    <Layouts.app flash={@flash} active={:races}>
      <Layouts.page_header
        title={@race_id}
        crumbs={[{"Перегони", ~p"/ui/races"}]}
        updated_at={@updated_at}
      />

      <dl class="kpis" id="race-stats">
        <div class="kpi">
          <dt class="kpi-label">Випуск</dt>
          <dd class="kpi-value">
            <RaceComponents.time at={@result.release_at} />
          </dd>
        </div>
        <div class="kpi">
          <dt class="kpi-label">Долетіло</dt>
          <dd class="kpi-value">
            {length(@result.ranked)}<small>з {length(@result.ranked) + length(@result.unranked)}</small>
          </dd>
        </div>
        <div :if={@result.ranked != []} class="kpi">
          <dt class="kpi-label">Найшвидший</dt>
          <dd class="kpi-value">{Format.speed(hd(@result.ranked).speed)}</dd>
        </div>
        <div :if={@result.anomalies != []} class="kpi">
          <dt class="kpi-label">Аномалії</dt>
          <dd class="kpi-value">{length(@result.anomalies)}</dd>
        </div>
      </dl>

      <div :if={@result.ranked == []} id="nobody-yet" class="empty-state">
        <strong>Ще ніхто не долетів</strong>
        Результати з'являться тут, щойно таймери надішлють перші заходи після випуску.
      </div>

      <section :if={@result.ranked != []} class="section">
        <div class="section-head">
          <h2 class="section-title">Результати</h2>
          <span class="section-count">від найшвидшого; ▸ — звідки взялася швидкість</span>
        </div>
        <Grid.grid
          id="results"
          label={"Результати #{@race_id}"}
          file={"rezultaty-#{@race_id}"}
          columns={@ranked_columns}
          rows={@ranked_rows}
          open={@open}
        />
      </section>

      <section :if={@result.unranked != []} id="unranked" class="section">
        <div class="section-head">
          <h2 class="section-title">Не класифіковано</h2>
          <span class="section-count">{length(@result.unranked)}</span>
        </div>
        <Grid.grid
          id="unranked-grid"
          label={"Не класифіковано #{@race_id}"}
          file={"ne-klasyfikovano-#{@race_id}"}
          columns={@unranked_columns}
          rows={@unranked_rows}
          open={@open}
        />
      </section>

      <section :if={@result.not_entered != []} id="not-entered" class="section">
        <div class="section-head">
          <h2 class="section-title">Заходи поза заявкою</h2>
          <span class="section-count">{length(@result.not_entered)}</span>
        </div>
        <p class="hint">
          Таймери зафіксували ці кільця, але їх немає в заявці і їх не вдалося звести до заявки через заміну кільця.
        </p>
        <Grid.grid
          id="not-entered-grid"
          label={"Поза заявкою #{@race_id}"}
          columns={@outside_columns}
          rows={@outside_rows}
        />
      </section>

      <section :if={@result.anomalies != []} id="anomalies" class="callout" data-tone="warn">
        <p class="callout-title">
          Аномалії <span class="count">{length(@result.anomalies)}</span>
        </p>
        <p class="hint">
          Те, що могло вплинути на результат і варто перевірити. Розрахунок за протоколом це вже врахував.
        </p>
        <ul>
          <li :for={a <- Enum.take(@result.anomalies, 5)}><.race_anomaly anomaly={a} /></li>
        </ul>
        <details :if={length(@result.anomalies) > 5}>
          <summary>Ще {length(@result.anomalies) - 5}</summary>
          <ul>
            <li :for={a <- Enum.drop(@result.anomalies, 5)}><.race_anomaly anomaly={a} /></li>
          </ul>
        </details>
      </section>
    </Layouts.app>
    """
  end

  attr :anomaly, :any, required: true

  defp race_anomaly(%{anomaly: {:timer, id, a}} = assigns) do
    assigns = assign(assigns, timer_id: id, text: TimerComponents.anomaly_text(a))

    ~H"""
    Таймер <.link navigate={~p"/ui/timers/#{@timer_id}"} class="mono">{@timer_id}</.link>: {@text}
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

  defp entry_error(:ambiguous), do: "кільце вказане як заміна для кількох птахів"
  defp entry_error(:cycle), do: "заміни кілець утворюють коло"

  defp entry_error(:ring_conflict),
    do: "кільце заявлене за одним птахом і водночас є заміною іншого"

  defp corrected_title(%{clock_status: :corrected, offset_us: offset}),
    do:
      "Годинник таймера скидався; час виправлено за clock_check, поправка #{Format.offset(offset)}"

  defp corrected_title(_), do: nil
end
