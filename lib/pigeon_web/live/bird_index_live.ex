defmodule PigeonWeb.BirdIndexLive do
  @moduledoc "`/ui/birds` — reliability ranking and birds that get lost (spec 013)."
  use PigeonWeb, :live_view

  import PigeonWeb.BirdComponents

  alias Pigeon.Club.Birds, as: ClubBirds
  alias Pigeon.Ingest.Notify
  alias Pigeon.Scoring.Birds
  alias PigeonWeb.{Format, Grid, LiveRefresh, RaceComponents}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("races")
    {:ok, socket |> assign(page_title: "Птахи", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_params(params, _uri, socket),
    do: {:noreply, assign(socket, tab: if(params["tab"] == "lost", do: :lost, else: :reliable))}

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}
  def handle_info(:refresh, socket), do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket) do
    birds = ClubBirds.list()
    ranking = Birds.reliability_ranking(birds)
    lost = birds |> Birds.most_lost() |> Enum.take(50)

    assign(socket,
      birds: birds,
      ranking: ranking,
      ranking_rows: ranking |> Enum.with_index(1) |> Enum.map(&ranking_row/1),
      lost_rows: Enum.map(lost, &lost_row/1),
      lost: lost,
      updated_at: DateTime.utc_now()
    )
  end

  defp ranking_row({b, i}) do
    %{
      id: b.ring,
      href: ~p"/ui/birds/#{b.ring}",
      x: [starts_block(b)],
      c: %{
        "rank" => Grid.num(i, to_string(i)),
        "bird" => bird_cell(b),
        "loft" => Grid.cell(b.loft_id),
        "reliability" =>
          Grid.num(b.reliability, percent(b.reliability),
            bar: Decimal.to_float(b.reliability),
            export: percent(b.reliability)
          ),
        "arrived" =>
          Grid.num(b.arrived, "#{b.arrived} з #{b.judged}", export: "#{b.arrived} з #{b.judged}"),
        "speed" => Grid.num(b.avg_speed, Format.speed(b.avg_speed)),
        "place" => Grid.num(b.avg_place, b.avg_place && Decimal.to_string(b.avg_place, :normal))
      }
    }
  end

  defp lost_row(b) do
    %{
      id: b.ring,
      href: ~p"/ui/birds/#{b.ring}",
      x: [starts_block(b)],
      c: %{
        "bird" => bird_cell(b),
        "loft" => Grid.cell(b.loft_id),
        "lost" => Grid.num(b.lost, "#{b.lost} з #{b.judged}", export: "#{b.lost} з #{b.judged}"),
        "share" =>
          Grid.num(b.lost_share, percent(b.lost_share),
            bar: Decimal.to_float(b.lost_share),
            export: percent(b.lost_share)
          )
      }
    }
  end

  defp bird_cell(b) do
    Grid.cell(b.ring,
      href: ~p"/ui/birds/#{b.ring}",
      sub: if(length(b.rings) > 1, do: "зараз #{List.last(b.rings)}")
    )
  end

  defp starts_block(b) do
    %{
      kind: "table",
      title: "Старти сезону",
      cols: [
        %{k: "race", l: "Перегони"},
        %{k: "place", l: "Місце", a: "r"},
        %{k: "speed", l: "Швидкість", a: "r"},
        %{k: "status", l: "Статус"}
      ],
      rows:
        for s <- Enum.reverse(b.starts) do
          %{
            c: %{
              "race" => Grid.cell(s.race_id, href: ~p"/ui/races/#{s.race_id}?#{[ring: s.ring]}"),
              "place" => Grid.cell(s.place && to_string(s.place)),
              "speed" => Grid.cell(Format.speed(s.speed)),
              "status" =>
                RaceComponents.status_cell(if s.status == :arrived, do: :exact, else: s.status)
            }
          }
        end
    }
  end

  defp ranking_columns do
    [
      Grid.col(:rank, "#", type: :place, width: 76),
      Grid.col(:bird, "Птах", type: :ring, width: 210),
      Grid.col(:loft, "Голубʼятня", width: 130, filter: :select),
      Grid.col(:reliability, "Надійність", type: :num, width: 160, tip: definitions()),
      Grid.col(:arrived, "Долетів", type: :num, width: 120),
      Grid.col(:speed, "Сер. швидкість", type: :num, width: 170),
      Grid.col(:place, "Сер. місце", type: :num, width: 130)
    ]
  end

  defp lost_columns do
    [
      Grid.col(:bird, "Птах", type: :ring, width: 210),
      Grid.col(:loft, "Голубʼятня", width: 130, filter: :select),
      Grid.col(:lost, "Не долетів", type: :num, width: 140),
      Grid.col(:share, "Частка", type: :num, width: 160)
    ]
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, ranking_columns: ranking_columns(), lost_columns: lost_columns())

    ~H"""
    <Layouts.app flash={@flash} active={:birds}>
      <Layouts.page_header title="Птахи сезону" updated_at={@updated_at} />

      <div :if={@birds == []} id="no-birds" class="empty-state">
        <strong>Ще немає жодних перегонів із учасниками</strong>
        Статистика птахів з'явиться після перших перегонів.
      </div>

      <Layouts.tabs
        :if={@birds != []}
        id="bird-tabs"
        label="Списки птахів"
        active={@tab}
        tabs={[
          {:reliable, "Найнадійніші", length(@ranking), ~p"/ui/birds"},
          {:lost, "Губляться найчастіше", length(@lost), ~p"/ui/birds?tab=lost"}
        ]}
      />

      <section
        :if={@birds != [] and @tab == :reliable}
        id="reliable"
        class="section"
        role="tabpanel"
        aria-labelledby="bird-tabs-reliable"
      >
        <div :if={@ranking == []} class="empty-state">
          Поки що ні в кого немає достатньо стартів.
        </div>
        <Grid.grid
          :if={@ranking != []}
          id="reliable-grid"
          label="Рейтинг надійності"
          file="nadiinist"
          columns={@ranking_columns}
          rows={@ranking_rows}
        />
      </section>

      <section
        :if={@birds != [] and @tab == :lost}
        id="lost"
        class="section"
        role="tabpanel"
        aria-labelledby="bird-tabs-lost"
      >
        <div :if={@lost == []} class="empty-state">
          Поки що ніхто не губився.
        </div>
        <Grid.grid
          :if={@lost != []}
          id="lost-grid"
          label="Губляться найчастіше"
          file="hubliatsia"
          columns={@lost_columns}
          rows={@lost_rows}
        />
      </section>
    </Layouts.app>
    """
  end
end
