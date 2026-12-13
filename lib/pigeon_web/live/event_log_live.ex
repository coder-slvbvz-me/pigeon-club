defmodule PigeonWeb.EventLogLive do
  @moduledoc """
  `/ui/events` — raw protocol events as they arrived, newest first (spec 014).

  The grid gets the newest events once (a page, 1000 by default); new events and retries come
  as `push_event("grid:events", %{upsert: rows})`, older pages as
  `%{append: rows}` (spec 016) — the page never resends the whole journal.
  Search and filters work in the grid; each row expands into its JSON.
  """
  use PigeonWeb, :live_view

  alias Pigeon.Ingest.Notify
  alias PigeonWeb.{Format, Grid, LiveRefresh}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Notify.subscribe("events")
    page = journal(%{}, limit: page_size())

    {:ok,
     socket
     |> assign(page_title: "Журнал подій", refresh_queued: false)
     |> assign(rows: Enum.map(page.results, &row/1), count: length(page.results))
     |> assign(newest_at: newest(page.results, nil), loaded: ids(page.results))
     |> assign_page(page)}
  end

  @impl true
  def handle_event("more", _params, socket) do
    page = journal(%{}, after: socket.assigns.cursor, limit: page_size())

    {:noreply,
     socket
     |> assign(
       loaded: MapSet.union(socket.assigns.loaded, ids(page.results)),
       count: socket.assigns.count + length(page.results)
     )
     |> assign_page(page)
     |> push_event("grid:events", %{append: Enum.map(page.results, &row/1)})}
  end

  @impl true
  def handle_info({:event_ingested, _}, socket), do: {:noreply, LiveRefresh.queue(socket)}

  def handle_info(:refresh, socket) do
    new = journal(%{"newer_than" => socket.assigns.newest_at}, limit: 500).results

    {:noreply,
     socket
     |> LiveRefresh.done()
     |> assign(
       newest_at: newest(new, socket.assigns.newest_at),
       loaded: MapSet.union(socket.assigns.loaded, ids(new)),
       count: socket.assigns.count + length(new)
     )
     |> push_rows(new)}
  end

  # A retry changes only the counters of a row that is already on the page.
  def handle_info({:event_duplicate, %{key: key}}, socket) do
    case Pigeon.Club.get_raw_event(key) do
      {:ok, %{id: id} = event} ->
        if MapSet.member?(socket.assigns.loaded, id),
          do: {:noreply, push_rows(socket, [event])},
          else: {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  defp page_size, do: Application.get_env(:pigeon, :journal_page, 1000)

  defp push_rows(socket, []), do: socket

  defp push_rows(socket, events),
    do: push_event(socket, "grid:events", %{upsert: Enum.map(events, &row/1)})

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

  @doc false
  def row(e) do
    seq = e.payload["seq"]

    %{
      id: to_string(e.id),
      tone: if(e.conflict_count > 0, do: "warn"),
      x: payload_blocks(e),
      c: %{
        "received" => Grid.time(e.received_at),
        "type" => Grid.cell(e.type, badge: type_tone(e.type)),
        "timer" =>
          if(e.timer_id,
            do:
              Grid.cell(e.timer_id, href: ~p"/ui/timers/#{e.timer_id}", sub: seq && "seq #{seq}"),
            else: Grid.blank()
          ),
        "race" =>
          if(e.race_id,
            do: Grid.cell(e.race_id, href: ~p"/ui/races/#{e.race_id}"),
            else: Grid.blank()
          ),
        "dups" =>
          Grid.num(e.duplicate_count, Format.integer(e.duplicate_count), tip: duplicate_title(e)),
        "conflicts" =>
          if(e.conflict_count > 0,
            do:
              Grid.cell("⚠ #{e.conflict_count} з іншим вмістом",
                badge: :warn,
                sort: e.conflict_count
              ),
            else: Grid.cell("—", sort: 0)
          ),
        "key" => Grid.cell(e.idempotency_key)
      }
    }
  end

  defp payload_blocks(e) do
    [
      %{kind: "code", title: "Подія, як її прийнято", v: Jason.encode!(e.payload, pretty: true)}
      | if(e.last_conflict_payload,
          do: [
            %{
              kind: "code",
              b: "warn",
              title:
                "Останній повтор з тим самим ключем, але іншим вмістом. Не прийнято: перемагає перша версія.",
              v: Jason.encode!(e.last_conflict_payload, pretty: true)
            }
          ],
          else: []
        )
    ]
  end

  defp type_tone("arrival"), do: :ok
  defp type_tone("power_on"), do: :warn
  defp type_tone("clock_check"), do: :info
  defp type_tone("race"), do: :info
  defp type_tone(_), do: :mute

  defp duplicate_title(%{last_duplicate_at: nil}), do: nil
  defp duplicate_title(%{last_duplicate_at: at}), do: "Останній повтор: " <> Format.local(at)

  defp columns do
    [
      Grid.col(:received, "Отримано", type: :time, width: 210),
      Grid.col(:type, "Тип", type: :badge, width: 160),
      Grid.col(:timer, "Таймер", type: :mono, width: 160),
      Grid.col(:race, "Перегони", type: :mono, width: 140),
      Grid.col(:dups, "Повторів", type: :num, width: 120),
      Grid.col(:conflicts, "Конфлікти", type: :badge, width: 220),
      Grid.col(:key, "Ключ ідемпотентності", type: :mono, width: 280, hidden: true)
    ]
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :columns, columns())

    ~H"""
    <Layouts.app flash={@flash} active={:events}>
      <Layouts.page_header title="Журнал подій">
        <:subtitle>
          Сирі події протоколу так, як вони надійшли, новіші зверху. Повтор тієї самої події нічого не змінює,
          лише збільшує лічильник повторів. Розгорніть рядок, щоб побачити JSON.
        </:subtitle>
      </Layouts.page_header>

      <Grid.grid
        id="events"
        label="Журнал подій"
        file="zhurnal"
        columns={@columns}
        rows={@rows}
        sort={[["received", "desc"]]}
        empty="Подій немає. Їх надсилають таймери і клуб через POST /events."
      />

      <div class="flex items-center gap-3">
        <button :if={@more?} id="more" type="button" phx-click="more" class="dg-btn">
          Завантажити старіші
        </button>
        <span class="hint">
          Завантажено {Format.integer(@count)} {Format.plural(@count, "подію", "події", "подій")}
        </span>
      </div>
    </Layouts.app>
    """
  end
end
