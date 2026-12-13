defmodule PigeonWeb.BirdShowLive do
  @moduledoc "`/ui/birds/:ring` — one bird's season, across ring replacements (spec 013)."
  use PigeonWeb, :live_view

  import PigeonWeb.BirdComponents

  alias Pigeon.Club.Birds
  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, Grid, LiveRefresh, RaceComponents}

  @impl true
  def mount(%{"ring" => ring}, _session, socket) do
    if connected?(socket), do: Notify.subscribe("races")

    {:ok,
     socket |> assign(ring: ring, page_title: "Птах #{ring}", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}
  def handle_info(:refresh, socket), do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket) do
    bird = Birds.get(socket.assigns.ring)

    assign(socket,
      bird: bird,
      rows: if(bird, do: Enum.map(Enum.reverse(bird.starts), &row/1), else: [])
    )
  end

  defp row(s) do
    href = ~p"/ui/races/#{s.race_id}?#{[ring: s.ring]}"

    %{
      id: s.race_id,
      href: href,
      c: %{
        "race" => Grid.cell(s.race_id, href: href),
        "release" => Grid.time(s.release_at),
        "ring" => Grid.cell(s.arrived_ring || s.ring),
        "place" => Grid.num(s.place, s.place && to_string(s.place)),
        "speed" => Grid.num(s.speed, Format.speed(s.speed)),
        "status" =>
          RaceComponents.status_cell(if s.status == :arrived, do: :exact, else: s.status)
      }
    }
  end

  defp columns do
    [
      Grid.col(:race, "Перегони", type: :mono, width: 150),
      Grid.col(:release, "Випуск", type: :time, width: 210),
      Grid.col(:ring, "Кільце", type: :ring, width: 180),
      Grid.col(:place, "Місце", type: :place, width: 100),
      Grid.col(:speed, "Швидкість", type: :num, width: 170),
      Grid.col(:status, "Статус", type: :badge, width: 180)
    ]
  end

  @impl true
  def render(%{bird: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:birds}>
      <Layouts.page_header title={@ring} crumbs={[{"Птахи", ~p"/ui/birds"}]} />
      <div id="not-found" class="empty-state">
        <strong>Птаха не знайдено</strong>
        <span>Кільце <span class="mono">{@ring}</span> не заявлене в жодних перегонах.</span>
      </div>
    </Layouts.app>
    """
  end

  def render(assigns) do
    assigns = assign(assigns, :columns, columns())

    ~H"""
    <Layouts.app flash={@flash} active={:birds}>
      <Layouts.page_header title={@bird.ring} crumbs={[{"Птахи", ~p"/ui/birds"}]}>
        <:subtitle>
          Голубʼятня {@bird.loft_id}.
          <span :if={length(@bird.rings) > 1} id="rings">
            Кільця: <span class="mono">{Enum.join(@bird.rings, " → ")}</span>
            — заміни кільця, той самий птах.
          </span>
        </:subtitle>
      </Layouts.page_header>

      <dl id="metrics" class="kpis">
        <div class="kpi">
          <dt class="kpi-label">Стартів</dt>
          <dd class="kpi-value">{@bird.start_count}</dd>
        </div>
        <div class="kpi">
          <dt class="kpi-label">Надійність</dt>
          <dd class="kpi-value">
            {percent(@bird.reliability)}<small>{@bird.arrived} з {@bird.judged}</small>
          </dd>
        </div>
        <div class="kpi">
          <dt class="kpi-label">Середня швидкість</dt>
          <dd class="kpi-value">{Format.speed(@bird.avg_speed)}</dd>
        </div>
        <div class="kpi">
          <dt class="kpi-label">Медіана</dt>
          <dd class="kpi-value">{Format.speed(@bird.median_speed)}</dd>
        </div>
        <div class="kpi">
          <dt class="kpi-label">Середнє місце</dt>
          <dd class="kpi-value">{@bird.avg_place || "—"}</dd>
        </div>
      </dl>
      <p class="hint"><.definitions /></p>

      <section class="section">
        <div class="section-head">
          <h2 class="section-title">Старти</h2>
          <span class="section-count">новіші зверху</span>
        </div>
        <Grid.grid
          id="starts"
          label={"Старти #{@bird.ring}"}
          file={"starty-#{@bird.ring}"}
          columns={@columns}
          rows={@rows}
        />
      </section>
    </Layouts.app>
    """
  end
end
