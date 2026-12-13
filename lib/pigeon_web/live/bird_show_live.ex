defmodule PigeonWeb.BirdShowLive do
  @moduledoc "`/ui/birds/:ring` — one bird's season, across ring replacements (spec 013)."
  use PigeonWeb, :live_view

  import PigeonWeb.BirdComponents

  alias Pigeon.Club.Birds
  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, LiveRefresh}

  @impl true
  def mount(%{"ring" => ring}, _session, socket) do
    if connected?(socket), do: Notify.subscribe("races")

    {:ok,
     socket |> assign(ring: ring, page_title: "Птах #{ring}", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}
  def handle_info(:refresh, socket), do: {:noreply, socket |> LiveRefresh.done() |> load()}

  defp load(socket), do: assign(socket, bird: Birds.get(socket.assigns.ring))

  @impl true
  def render(%{bird: nil} = assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:birds}>
      <nav class="text-sm opacity-70">
        <.link navigate={~p"/ui/birds"} class="hover:underline">Птахи</.link> › {@ring}
      </nav>
      <h1 class="text-2xl font-semibold">Птаха не знайдено</h1>
      <p id="not-found">
        Кільце <span class="font-mono">{@ring}</span> не заявлене в жодних перегонах.
      </p>
    </Layouts.app>
    """
  end

  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:birds}>
      <nav class="text-sm opacity-70">
        <.link navigate={~p"/ui/birds"} class="hover:underline">Птахи</.link> › {@bird.ring}
      </nav>
      <h1 class="text-2xl font-semibold">
        Птах <span class="font-mono">{@bird.ring}</span>
        <span class="text-base font-normal opacity-70">· голубʼятня {@bird.loft_id}</span>
      </h1>
      <p :if={length(@bird.rings) > 1} id="rings" class="text-sm">
        Кільця: <span class="font-mono">{Enum.join(@bird.rings, " → ")}</span>
        (заміни кільця — це той самий птах)
      </p>

      <dl id="metrics" class="grid grid-cols-2 gap-4 sm:grid-cols-4">
        <div>
          <dt class="text-sm opacity-70">Стартів</dt>
          <dd class="text-xl tabular-nums">{@bird.start_count}</dd>
        </div>
        <div>
          <dt class="text-sm opacity-70">Надійність</dt>
          <dd class="text-xl tabular-nums">
            {percent(@bird.reliability)}
            <span class="text-sm opacity-70">({@bird.arrived} з {@bird.judged})</span>
          </dd>
        </div>
        <div>
          <dt class="text-sm opacity-70">Швидкість: середня / медіана</dt>
          <dd class="tabular-nums">
            {Format.speed(@bird.avg_speed)} / {Format.speed(@bird.median_speed)}
          </dd>
        </div>
        <div>
          <dt class="text-sm opacity-70">Середнє місце</dt>
          <dd class="text-xl tabular-nums">{@bird.avg_place || "—"}</dd>
        </div>
      </dl>
      <.definitions />

      <table class="w-full text-left" id="starts">
        <caption class="sr-only">Усі старти птаха в сезоні</caption>
        <thead class="border-b border-base-300 text-sm">
          <tr>
            <th scope="col" class="py-2 pr-4">Перегони</th>
            <th scope="col" class="py-2 pr-4">Випуск</th>
            <th scope="col" class="py-2 pr-4">Кільце</th>
            <th scope="col" class="py-2 pr-4 text-right">Місце</th>
            <th scope="col" class="py-2 pr-4 text-right">Швидкість</th>
            <th scope="col" class="py-2 pr-4">Статус</th>
          </tr>
        </thead>
        <tbody>
          <tr
            :for={s <- Enum.reverse(@bird.starts)}
            id={"start-#{s.race_id}"}
            class="border-b border-base-200 even:bg-base-200/40"
          >
            <td class="py-2 pr-4">
              <.link
                navigate={~p"/ui/races/#{s.race_id}"}
                class="text-primary hover:underline font-mono"
              >
                {s.race_id}
              </.link>
            </td>
            <td class="py-2 pr-4"><.time at={s.release_at} /></td>
            <td class="py-2 pr-4 font-mono">{s.arrived_ring || s.ring}</td>
            <td class="py-2 pr-4 text-right tabular-nums">{s.place || "—"}</td>
            <td class="py-2 pr-4 text-right tabular-nums">{Format.speed(s.speed)}</td>
            <td class="py-2 pr-4">
              <.status status={if s.status == :arrived, do: :exact, else: s.status} />
            </td>
          </tr>
        </tbody>
      </table>
    </Layouts.app>
    """
  end
end
