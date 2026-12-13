defmodule PigeonWeb.RaceIndexLive do
  @moduledoc "`/ui/races` — all races, newest first, updated live (spec 010)."
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, Grid, LiveRefresh}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("races")
    {:ok, socket |> assign(page_title: "Перегони", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket) do
    races =
      Pigeon.Club.list_races!(load: [:entries])
      |> Enum.sort_by(& &1.release_at, {:desc, DateTime})
      |> Enum.map(fn race ->
        result = Pigeon.Club.race_results!(race.race_id)

        %{
          race_id: race.race_id,
          release_at: race.release_at,
          entries: length(race.entries),
          ranked: length(result.ranked),
          unverified: Enum.count(result.unranked, &(&1.reason == :unverified_clock)),
          anomalies: length(result.anomalies),
          leader: List.first(result.ranked)
        }
      end)

    assign(socket, races: races, rows: Enum.map(races, &row/1), updated_at: DateTime.utc_now())
  end

  defp row(r) do
    href = ~p"/ui/races/#{r.race_id}"

    %{
      id: r.race_id,
      href: href,
      c: %{
        "race" => Grid.cell(r.race_id, href: href),
        "release" => Grid.time(r.release_at),
        "entries" => Grid.num(r.entries, Format.integer(r.entries)),
        "ranked" =>
          Grid.num(r.ranked, Format.integer(r.ranked),
            bar: if(r.entries > 0, do: r.ranked / r.entries),
            sub: "з #{r.entries}"
          ),
        "unverified" =>
          if(r.unverified > 0,
            do:
              Grid.cell("#{r.unverified} не підтверджено",
                badge: :bad,
                sort: r.unverified,
                tip: "Годинник таймера скидався, звірки ще немає"
              ),
            else: Grid.cell("—", sort: 0)
          ),
        "anomalies" =>
          if(r.anomalies > 0,
            do: Grid.cell("#{r.anomalies}", badge: :warn, sort: r.anomalies),
            else: Grid.cell("—", sort: 0)
          ),
        "leader" =>
          if(r.leader,
            do: Grid.cell(r.leader.ring, href: ~p"/ui/birds/#{r.leader.ring}"),
            else: Grid.blank()
          ),
        "speed" =>
          if(r.leader,
            do: Grid.num(r.leader.speed, Format.speed(r.leader.speed)),
            else: Grid.blank()
          )
      }
    }
  end

  defp columns do
    [
      Grid.col(:race, "Перегони", type: :mono, width: 150),
      Grid.col(:release, "Випуск", type: :time),
      Grid.col(:entries, "Учасників", type: :num, width: 120),
      Grid.col(:ranked, "Долетіло", type: :num, width: 140),
      Grid.col(:unverified, "Не підтверджено", type: :badge, width: 180),
      Grid.col(:anomalies, "Аномалії", type: :badge, width: 120),
      Grid.col(:leader, "Переможець", type: :ring, width: 170),
      Grid.col(:speed, "Швидкість переможця", type: :num, width: 190)
    ]
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :columns, columns())

    ~H"""
    <Layouts.app flash={@flash} active={:races}>
      <Layouts.page_header title="Перегони" updated_at={@updated_at}>
        <:subtitle>
          Усі перегони сезону, новіші зверху. Клацніть рядок, щоб побачити результати.
        </:subtitle>
      </Layouts.page_header>

      <div :if={@races == []} id="no-races" class="empty-state">
        <strong>Подій ще немає</strong>
        Симулятор надсилає їх після <code>docker compose up</code>; щойно клуб оголосить перегони, вони з'являться тут.
      </div>

      <Grid.grid
        :if={@races != []}
        id="races"
        label="Перегони"
        file="perehony"
        columns={@columns}
        rows={@rows}
      />
    </Layouts.app>
    """
  end
end
