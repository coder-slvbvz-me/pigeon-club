defmodule PigeonWeb.RaceIndexLive do
  @moduledoc "`/ui/races` — all races, newest first, updated live (spec 010)."
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.Format

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("races")
    {:ok, socket |> assign(page_title: "Перегони", refresh_queued: false) |> load()}
  end

  @impl true
  def handle_info({:event_ingested, _}, %{assigns: %{refresh_queued: true}} = socket),
    do: {:noreply, socket}

  def handle_info({:event_ingested, _}, socket) do
    schedule_refresh(debounce_ms())
    {:noreply, assign(socket, refresh_queued: true)}
  end

  def handle_info(:refresh, socket),
    do: {:noreply, socket |> assign(refresh_queued: false) |> load()}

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
          leader: List.first(result.ranked)
        }
      end)

    assign(socket, races: races, updated_at: DateTime.utc_now())
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:races}>
      <div class="flex items-baseline justify-between gap-4">
        <h1 class="text-2xl font-semibold">Перегони</h1>
        <p class="text-sm opacity-70">оновлено о {Format.local_time(@updated_at)}</p>
      </div>

      <p :if={@races == []} id="no-races" class="rounded border border-base-300 p-6">
        Подій ще немає. Симулятор надсилає їх після <code>docker compose up</code>;
        щойно клуб оголосить перегони, вони з'являться тут.
      </p>

      <div :if={@races != []} class="overflow-x-auto">
        <table class="w-full text-left" id="races">
          <caption class="sr-only">Усі перегони, новіші зверху</caption>
          <thead class="border-b border-base-300 text-sm">
            <tr>
              <th scope="col" class="py-2 pr-4">Перегони</th>
              <th scope="col" class="py-2 pr-4">Випуск</th>
              <th scope="col" class="py-2 pr-4 text-right">Учасників</th>
              <th scope="col" class="py-2 pr-4 text-right">Долетіло</th>
              <th scope="col" class="py-2 pr-4">Переможець</th>
            </tr>
          </thead>
          <tbody>
            <tr
              :for={race <- @races}
              id={"race-#{race.race_id}"}
              class="border-b border-base-200 even:bg-base-200/40 hover:bg-base-200"
            >
              <td class="py-2 pr-4">
                <.link
                  navigate={~p"/ui/races/#{race.race_id}"}
                  class="text-primary hover:underline font-mono"
                >
                  {race.race_id}
                </.link>
              </td>
              <td class="py-2 pr-4"><.time at={race.release_at} /></td>
              <td class="py-2 pr-4 text-right tabular-nums">{race.entries}</td>
              <td class="py-2 pr-4 text-right tabular-nums">
                {race.ranked}
                <span :if={race.unverified > 0} class="text-sm">
                  (+{race.unverified} <.status status={:unverified_clock} />)
                </span>
              </td>
              <td class="py-2 pr-4">
                <span :if={race.leader} class="font-mono">{race.leader.ring}</span>
                <span :if={race.leader} class="tabular-nums opacity-80">
                  · {Format.speed(race.leader.speed)}
                </span>
                <span :if={!race.leader} class="opacity-60">—</span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </Layouts.app>
    """
  end

  defp schedule_refresh(0), do: send(self(), :refresh)
  defp schedule_refresh(ms), do: Process.send_after(self(), :refresh, ms)

  # Many events arrive in bursts; refresh at most once per interval.
  defp debounce_ms, do: Application.get_env(:pigeon, :ui_refresh_debounce_ms, 500)
end
