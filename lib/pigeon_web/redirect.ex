defmodule PigeonWeb.Redirect do
  @moduledoc "Plug that redirects to the path given in `:to`."
  @behaviour Plug

  @impl true
  def init(opts), do: Keyword.fetch!(opts, :to)

  @impl true
  def call(conn, to) do
    conn
    |> Phoenix.Controller.redirect(to: to)
    |> Plug.Conn.halt()
  end
end
