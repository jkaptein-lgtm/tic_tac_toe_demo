defmodule TicTacToe.GameServer do
  use GenServer

  alias TicTacToe.Game

  # Client
  def join() do
    GenServer.call(__MODULE__, :join)
  end

  def choose(location) do
    GenServer.call(__MODULE__, {:choose, location})
  end

  def restart() do
    GenServer.cast(__MODULE__, :restart)
  end

  def start_link(opts \\ Keyword.new()) do
    GenServer.start_link(__MODULE__, :ok, opts)
  end

  @impl true
  def init(_) do
    {:ok, %{players: [], board: [nil, nil, nil, nil, nil, nil, nil, nil, nil]}}
  end

  defp pid_to_symbol(players, pid) do
    case players do
      [^pid | _] -> {:ok, :x}
      [_, ^pid] -> {:ok, :o}
      _ -> {:error, :not_playing}
    end
  end

  defp activate_players(%{players: [x_pid, o_pid], board: board} = state) do
    {active, waiting} =
      case Game.active_player(board) do
        :x -> {x_pid, o_pid}
        :o -> {o_pid, x_pid}
      end

    send(active, {:progress, %{status: :your_turn, board: board}})
    send(waiting, {:progress, %{status: :other_turn, board: board}})

    state
  end

  defp activate_players(state), do: state

  defp announce_result(%{players: [x_pid, o_pid]} = state, result) do
    case result do
      :draw ->
        state.players
        |> Enum.each(&send(&1, {:progress, %{status: :draw, board: state.board}}))

      {:win, winner} ->
        {winner, loser} =
          case winner do
            :x -> {x_pid, o_pid}
            :o -> {o_pid, x_pid}
          end

        send(loser, {:progress, %{status: :you_lost, board: state.board}})
        send(winner, {:progress, %{status: :you_won, board: state.board}})
    end

    state
  end

  @impl true
  def handle_call({:choose, position}, {pid, _}, state) do
    active_player = Game.active_player(state.board)

    with {:ok, symbol} <- pid_to_symbol(state.players, pid),
         true <- active_player == symbol || {:error, :not_your_turn} do
      case Game.choose(state.board, position) do
        {:ok, board} ->
          state = state |> Map.put(:board, board) |> Map.put(:status, :other_turn)

          state =
            case Game.result(board) do
              nil -> activate_players(state)
              result -> announce_result(state, result)
            end

          {:reply, {:ok, state}, state}

        :error ->
          {:reply, {:error, :already_taken}, state}
      end
    else
      error -> {:reply, error, state}
    end
  end

  def handle_call(:join, {pid, _}, state) do
    case state.players do
      [_, _] ->
        {:reply, {:error, :game_full}, state}

      players ->
        state = %{state | players: players ++ [pid]} |> activate_players()

        Process.monitor(pid)

        {:ok, symbol} = pid_to_symbol(state.players, pid)
        {:reply, {:ok, %{status: :waiting, my_symbol: symbol}}, state}
    end
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, pid, _reason}, state) do
    state =
      state
      |> Map.merge(%{
        players: state.players |> Enum.reject(fn player_pid -> player_pid == pid end),
        board: Game.empty_board()
      })

    state.players
    |> Enum.each(fn player ->
      {:ok, symbol} = pid_to_symbol(state.players, player)
      send(player, {:new_game, %{status: :waiting, board: state.board, my_symbol: symbol}})
    end)

    {:noreply, state}
  end

  @impl true
  def handle_cast(:restart, state) do
    state =
      %{state | players: Enum.reverse(state.players)}
      |> Map.put(:board, Game.empty_board())
      |> activate_players()

    {:noreply, state}
  end
end
