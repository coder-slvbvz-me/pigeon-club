defmodule PigeonWeb.HealthController do
  @moduledoc "`GET /health`: 200 when the database answers, 503 otherwise (docker healthcheck)."
  use PigeonWeb, :controller

  alias Ecto.Adapters.SQL

  def show(conn, _params) do
    case SQL.query(Pigeon.Repo, "SELECT 1", []) do
      {:ok, _} -> json(conn, %{status: "ok"})
      {:error, _} -> conn |> put_status(503) |> json(%{status: "db_unavailable"})
    end
  end
end
