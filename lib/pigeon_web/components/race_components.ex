defmodule PigeonWeb.RaceComponents do
  @moduledoc "Status labels and small pieces shared by race pages (DESIGN §4)."
  use Phoenix.Component

  # label, tone (grid badge / `.status` colour); colour only repeats the text
  @statuses %{
    exact: {"долетів", "ok"},
    corrected: {"≈ виправлено", "warn"},
    no_arrival: {"немає", "mute"},
    unverified_clock: {"не підтверджено", "bad"},
    no_distance: {"немає відстані", "bad"},
    not_entered: {"поза заявкою", "mute"},
    in_flight: {"ще в польоті", "info"}
  }

  @reasons %{
    no_arrival: "Немає заходу після випуску (поки що).",
    unverified_clock:
      "Перший захід після випуску був після вимкнення світла, а годинник таймера ще не звірили (clock_check).",
    no_distance: "У перегонах немає відстані для цієї голубʼятні."
  }

  def reason_text(reason), do: Map.fetch!(@reasons, reason)

  def status_label(status), do: @statuses |> Map.fetch!(status) |> elem(0)
  def status_tone(status), do: @statuses |> Map.fetch!(status) |> elem(1)

  @doc "A status as a grid cell: a badge with the label."
  def status_cell(status, opts \\ []),
    do: PigeonWeb.Grid.cell(status_label(status), [badge: status_tone(status)] ++ opts)

  @doc "A status is always shown as text; colour only repeats it."
  attr :status, :atom, required: true
  attr :title, :string, default: nil

  def status(assigns) do
    {label, tone} = Map.fetch!(@statuses, assigns.status)
    assigns = assign(assigns, label: label, tone: tone)

    ~H"""
    <span class="pill" data-tone={@tone} title={@title}>{@label}</span>
    """
  end

  @doc "Time in club zone with the UTC value in a tooltip."
  attr :at, DateTime, default: nil
  attr :approx, :boolean, default: false

  def time(assigns) do
    ~H"""
    <time :if={@at} datetime={PigeonWeb.Format.utc(@at)} title={"UTC: " <> PigeonWeb.Format.utc(@at)}>
      {if @approx, do: "≈ "}{PigeonWeb.Format.local(@at)}
    </time>
    <span :if={!@at}>—</span>
    """
  end
end
