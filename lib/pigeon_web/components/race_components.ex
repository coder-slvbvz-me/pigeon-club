defmodule PigeonWeb.RaceComponents do
  @moduledoc "Status labels and small pieces shared by race pages (DESIGN §4)."
  use Phoenix.Component

  @statuses %{
    exact: {"долетів", "bg-base-200"},
    corrected: {"≈ виправлено", "bg-warning/20"},
    no_arrival: {"немає", "bg-base-200 opacity-70"},
    unverified_clock: {"не підтверджено", "bg-error/20"},
    no_distance: {"немає відстані", "bg-error/20"},
    not_entered: {"поза заявкою", "bg-base-200 italic opacity-70"},
    in_flight: {"ще в польоті", "bg-info/20"}
  }

  @reasons %{
    no_arrival: "Немає заходу після випуску (поки що).",
    unverified_clock:
      "Перший захід після випуску був після вимкнення світла, а годинник таймера ще не звірили (clock_check).",
    no_distance: "У перегонах немає відстані для цієї голубʼятні."
  }

  def reason_text(reason), do: Map.fetch!(@reasons, reason)

  @doc "A status is always shown as text; colour only repeats it."
  attr :status, :atom, required: true
  attr :title, :string, default: nil

  def status(assigns) do
    {label, class} = Map.fetch!(@statuses, assigns.status)
    assigns = assign(assigns, label: label, class: class)

    ~H"""
    <span
      class={["inline-block rounded px-2 py-0.5 text-sm whitespace-nowrap", @class]}
      title={@title}
    >
      {@label}
    </span>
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
