defmodule PigeonWeb.EventController do
  @moduledoc "`POST /events` — one protocol event per request (spec 004)."
  use PigeonWeb, :controller

  def create(conn, params) do
    event =
      case params do
        # A JSON body that is not an object (array, string, number)
        %{"_json" => other} -> other
        map -> map
      end

    case Pigeon.Ingest.ingest(event) do
      {:ok, status} ->
        conn |> put_status(202) |> json(%{status: status})

      {:error, errors} ->
        conn |> put_status(422) |> json(%{status: "rejected", errors: errors})
    end
  end
end
