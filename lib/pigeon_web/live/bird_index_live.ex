defmodule PigeonWeb.BirdIndexLive do
  @moduledoc "`/ui/birds` — reliability ranking and birds that get lost (spec 013)."
  use PigeonWeb, :live_view

  import PigeonWeb.BirdComponents

  alias Pigeon.Club.Birds, as: ClubBirds
  alias Pigeon.Ingest.Notify
  alias Pigeon.Scoring.Birds
  alias PigeonWeb.{Format, LiveRefresh}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("races")
    {:ok, socket |> assign(page_title: "Птахи", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}
  def handle_info(:refresh, socket), do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket) do
    birds = ClubBirds.list()

    assign(socket,
      birds: birds,
      ranking: Birds.reliability_ranking(birds),
      lost: birds |> Birds.most_lost() |> Enum.take(10),
      updated_at: DateTime.utc_now()
    )
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:birds}>
      <div class="flex items-baseline justify-between gap-4">
        <h1 class="text-2xl font-semibold">Птахи сезону</h1>
        <p class="text-sm opacity-70">оновлено о {Format.local_time(@updated_at)}</p>
      </div>
      <.definitions />

      <p :if={@birds == []} id="no-birds" class="rounded border border-base-300 p-6">
        Ще немає жодних перегонів із учасниками.
      </p>

      <section :if={@birds != []} id="reliable" class="space-y-2">
        <h2 class="text-lg font-semibold">Найнадійніші</h2>
        <p :if={@ranking == []} class="opacity-70">
          Поки що ні в кого немає достатньо стартів.
        </p>
        <table :if={@ranking != []} class="w-full text-left">
          <caption class="sr-only">Рейтинг надійності</caption>
          <thead class="border-b border-base-300 text-sm">
            <tr>
              <th scope="col" class="py-2 pr-4 text-right">#</th>
              <th scope="col" class="py-2 pr-4">Птах</th>
              <th scope="col" class="py-2 pr-4">Голубʼятня</th>
              <th scope="col" class="py-2 pr-4 text-right">Надійність</th>
              <th scope="col" class="py-2 pr-4 text-right">Долетів</th>
              <th scope="col" class="py-2 pr-4 text-right">Сер. швидкість</th>
              <th scope="col" class="py-2 pr-4 text-right">Сер. місце</th>
            </tr>
          </thead>
          <tbody>
            <tr
              :for={{b, i} <- Enum.with_index(@ranking, 1)}
              id={"reliable-#{b.ring}"}
              class="border-b border-base-200 even:bg-base-200/40"
            >
              <td class="py-2 pr-4 text-right tabular-nums">{i}</td>
              <td class="py-2 pr-4"><.bird_link bird={b} /></td>
              <td class="py-2 pr-4">{b.loft_id}</td>
              <td class="py-2 pr-4 text-right tabular-nums font-medium">{percent(b.reliability)}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{b.arrived} з {b.judged}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{Format.speed(b.avg_speed)}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{b.avg_place || "—"}</td>
            </tr>
          </tbody>
        </table>
      </section>

      <section :if={@lost != []} id="lost" class="space-y-2">
        <h2 class="text-lg font-semibold">Губляться найчастіше</h2>
        <table class="w-full text-left">
          <caption class="sr-only">Птахи, що не долетіли, найчастіше першими</caption>
          <thead class="border-b border-base-300 text-sm">
            <tr>
              <th scope="col" class="py-2 pr-4">Птах</th>
              <th scope="col" class="py-2 pr-4">Голубʼятня</th>
              <th scope="col" class="py-2 pr-4 text-right">Не долетів</th>
              <th scope="col" class="py-2 pr-4 text-right">Частка</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={b <- @lost} id={"lost-#{b.ring}"} class="border-b border-base-200">
              <td class="py-2 pr-4"><.bird_link bird={b} /></td>
              <td class="py-2 pr-4">{b.loft_id}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{b.lost} з {b.judged}</td>
              <td class="py-2 pr-4 text-right tabular-nums">{percent(b.lost_share)}</td>
            </tr>
          </tbody>
        </table>
      </section>
    </Layouts.app>
    """
  end

  attr :bird, :map, required: true

  defp bird_link(assigns) do
    ~H"""
    <.link navigate={~p"/ui/birds/#{@bird.ring}"} class="text-primary hover:underline font-mono">
      {@bird.ring}
    </.link>
    <span :if={length(@bird.rings) > 1} class="text-sm opacity-70">
      (зараз {List.last(@bird.rings)})
    </span>
    """
  end
end
