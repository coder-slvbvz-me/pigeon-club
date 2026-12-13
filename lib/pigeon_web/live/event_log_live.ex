defmodule PigeonWeb.EventLogLive do
  @moduledoc """
  `/ui/events` — raw protocol events as they arrived, newest first (spec 014).
  Filters live in the URL; new events appear at the top without a reload and
  the retry counter of an event updates in place.
  """
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, LiveRefresh}

  @types ~w(race arrival power_on clock_check ring_replaced)
  @filters ~w(type timer_id race_id)
  @page 50

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("events")
    {:ok, assign(socket, page_title: "Журнал подій", refresh_queued: false, types: @types)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    filters = Map.new(@filters, &{&1, blank_to_nil(params[&1])})
    page = journal(filters, limit: @page)

    {:noreply,
     socket
     |> assign(filters: filters, form: to_form(Map.new(filters, fn {k, v} -> {k, v || ""} end)))
     |> assign(newest_at: newest(page.results, nil), loaded: ids(page.results))
     |> assign_page(page)
     |> stream(:events, page.results, reset: true)}
  end

  @impl true
  def handle_event("filter", params, socket) do
    query = params |> Map.take(@filters) |> Enum.reject(fn {_, v} -> v in [nil, ""] end)
    {:noreply, push_patch(socket, to: ~p"/ui/events?#{query}")}
  end

  def handle_event("more", _params, socket) do
    page = journal(socket.assigns.filters, after: socket.assigns.cursor, limit: @page)

    {:noreply,
     socket
     |> assign(loaded: MapSet.union(socket.assigns.loaded, ids(page.results)))
     |> assign_page(page)
     |> stream(:events, page.results)}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}

  def handle_info(:refresh, socket) do
    args = Map.put(socket.assigns.filters, "newer_than", socket.assigns.newest_at)
    new = journal(args, limit: 200).results

    socket =
      new
      |> Enum.reverse()
      |> Enum.reduce(socket, &stream_insert(&2, :events, &1, at: 0))

    {:noreply,
     socket
     |> LiveRefresh.done()
     |> assign(
       newest_at: newest(new, socket.assigns.newest_at),
       loaded: MapSet.union(socket.assigns.loaded, ids(new))
     )}
  end

  # A retry changes only the counter of a row that is already on the page.
  def handle_info({:event_duplicate, %{key: key}}, socket) do
    case Pigeon.Club.get_raw_event(key) do
      {:ok, %{id: id} = event} ->
        if MapSet.member?(socket.assigns.loaded, id),
          do: {:noreply, stream_insert(socket, :events, event)},
          else: {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  defp journal(filters, page) do
    args =
      for {k, v} <- filters, not is_nil(v), into: %{}, do: {String.to_existing_atom(k), v}

    Pigeon.Club.raw_event_journal!(args, page: page)
  end

  defp assign_page(socket, page) do
    cursor =
      case List.last(page.results) do
        nil -> socket.assigns[:cursor]
        last -> Ash.Resource.get_metadata(last, :keyset)
      end

    assign(socket, cursor: cursor, more?: page.more?)
  end

  defp newest([], fallback), do: fallback
  defp newest([first | _], _), do: first.received_at

  defp ids(events), do: MapSet.new(events, & &1.id)

  defp blank_to_nil(v) when v in [nil, ""], do: nil
  defp blank_to_nil(v), do: v

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} active={:events}>
      <h1 class="text-2xl font-semibold">Журнал подій</h1>
      <p class="text-sm opacity-80">
        Сирі події протоколу так, як вони надійшли, новіші зверху. Повтор тієї самої події нічого не змінює,
        лише збільшує лічильник повторів.
      </p>

      <.form for={@form} id="filters" phx-change="filter" class="flex flex-wrap items-end gap-4">
        <.input
          field={@form[:type]}
          type="select"
          label="Тип"
          prompt="усі"
          options={@types}
        />
        <.input field={@form[:timer_id]} label="Таймер" phx-debounce="300" />
        <.input field={@form[:race_id]} label="Перегони" phx-debounce="300" />
      </.form>

      <table class="w-full text-left text-sm">
        <caption class="sr-only">Журнал подій</caption>
        <thead class="border-b border-base-300">
          <tr>
            <th scope="col" class="py-2 pr-4">Отримано</th>
            <th scope="col" class="py-2 pr-4">Тип</th>
            <th scope="col" class="py-2 pr-4">Таймер · seq</th>
            <th scope="col" class="py-2 pr-4">Перегони</th>
            <th scope="col" class="py-2 pr-4 text-right">Повторів</th>
            <th scope="col" class="py-2 pr-4">Подія</th>
          </tr>
        </thead>
        <tbody id="events" phx-update="stream">
          <tr id="events-empty" class="hidden only:table-row">
            <td colspan="6" class="py-6 text-center opacity-70">Подій немає.</td>
          </tr>
          <tr
            :for={{dom_id, e} <- @streams.events}
            id={dom_id}
            class={["border-b border-base-200 align-top", e.conflict_count > 0 && "bg-warning/10"]}
          >
            <td class="py-2 pr-4 whitespace-nowrap"><.time at={e.received_at} /></td>
            <td class="py-2 pr-4 font-mono">{e.type}</td>
            <td class="py-2 pr-4 font-mono">
              <.link
                :if={e.timer_id}
                navigate={~p"/ui/timers/#{e.timer_id}"}
                class="text-primary hover:underline"
              >
                {e.timer_id}
              </.link>
              <span :if={e.payload["seq"]}>· #{e.payload["seq"]}</span>
            </td>
            <td class="py-2 pr-4 font-mono">
              <.link
                :if={e.race_id}
                navigate={~p"/ui/races/#{e.race_id}"}
                class="text-primary hover:underline"
              >
                {e.race_id}
              </.link>
            </td>
            <td class="py-2 pr-4 text-right tabular-nums" title={duplicate_title(e)}>
              {e.duplicate_count}
              <div :if={e.conflict_count > 0} class="mt-1 rounded bg-warning/30 px-1 text-xs">
                ⚠ {e.conflict_count} з іншим вмістом
              </div>
            </td>
            <td class="py-2 pr-4">
              <details>
                <summary class="cursor-pointer opacity-80">{e.idempotency_key}</summary>
                <pre class="mt-1 overflow-x-auto rounded bg-base-200 p-2 font-mono text-xs">{Jason.encode!(e.payload, pretty: true)}</pre>
                <div :if={e.last_conflict_payload} class="mt-2">
                  <p class="text-xs">
                    Останній повтор з тим самим ключем, але іншим вмістом. Не прийнято: перемагає перша версія.
                  </p>
                  <pre class="mt-1 overflow-x-auto rounded bg-warning/20 p-2 font-mono text-xs">{Jason.encode!(e.last_conflict_payload, pretty: true)}</pre>
                </div>
              </details>
            </td>
          </tr>
        </tbody>
      </table>

      <button
        :if={@more?}
        id="more"
        type="button"
        phx-click="more"
        class="rounded border border-base-300 px-4 py-2 hover:bg-base-200"
      >
        Показати ще
      </button>
    </Layouts.app>
    """
  end

  defp duplicate_title(%{last_duplicate_at: nil}), do: nil
  defp duplicate_title(%{last_duplicate_at: at}), do: "Останній повтор: " <> Format.local(at)
end
