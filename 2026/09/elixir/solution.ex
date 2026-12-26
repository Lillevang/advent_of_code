defmodule Solution do
  import Bitwise

  # The four sides of a tile, clockwise from the top, as steps `{row, col}`. The side facing back is two further on.
  @sides [{-1, 0}, {0, 1}, {1, 0}, {0, -1}]

  @up 1
  @right 2
  @down 4
  @left 8

  # A trace: its character, the sides it connects to (one bit per side) and its base print time.
  @shapes [
    {?|, @up ||| @down, 2},
    {?-, @left ||| @right, 3},
    {?F, @down ||| @right, 5},
    {?7, @down ||| @left, 7},
    {?L, @up ||| @right, 11},
    {?J, @up ||| @left, 13}
  ]

  # A set of shapes is an integer with one bit per entry of @shapes.
  @any (1 <<< length(@shapes)) - 1
  @none 0

  # For each side, the shapes that connect to it.
  @linking (for side <- [@up, @right, @down, @left] do
              for {{_char, links, _time}, index} <- Enum.with_index(@shapes), (links &&& side) != 0, reduce: @none do
                set -> set ||| 1 <<< index
              end
            end)

  # Each side with its step, the shapes that connect to it and the shapes that reach back from the tile over there.
  @facing (for {step, side} <- Enum.with_index(@sides) do
             {step, Enum.at(@linking, side), Enum.at(@linking, rem(side + 2, 4))}
           end)

  # Right and down: each connection once.
  @onward Enum.slice(@facing, 1, 2)

  @doc "Deduces as much as the neighbours tell."
  def part1(input) do
    options = board(input)
    repaired = settle(options, Map.keys(options)) || raise "no shape fits somewhere"
    print_time(repaired)
  end

  @doc """
  The one way to fill in every trace so that they all form a single closed loop.

  Ruling out the connections that would close a loop too early settles most of the board. Where it leaves a choice, a
  tile is tried as each of its shapes until one works out.
  """
  def part2(input) do
    options = board(input)
    completed = solve(options, Map.keys(options)) || raise "no single loop fits this board"
    print_time(completed)
  end

  # The mainboard as a map from `{row, col}` to the shapes the tile can still be: one shape for a known trace, all six
  # for a damaged one, none for an obstruction.
  defp board(input) do
    for {line, row} <- input |> String.split("\n", trim: true) |> Enum.with_index(),
        {char, col} <- line |> String.to_charlist() |> Enum.with_index(),
        into: %{},
        do: {{row, col}, read(char)}
  end

  defp read(?.), do: @any

  defp read(char) do
    index = Enum.find_index(@shapes, fn {shape, _links, _time} -> shape == char end)
    if index, do: 1 <<< index, else: @none
  end

  # The board is never changed in place, so a trial needs no copy of it. Nil when no single loop fits.
  defp solve(options, pending) do
    with %{} = options <- settle_as_loop(options, pending) do
      case undecided(options) do
        nil ->
          options

        tile ->
          Enum.find_value(0..(length(@shapes) - 1), fn index ->
            if (options[tile] &&& 1 <<< index) != 0 do
              solve(Map.put(options, tile, 1 <<< index), [tile | around(options, tile)])
            end
          end)
      end
    end
  end

  # Looks at the pending tiles, and at the neighbours of every tile whose shapes shrink, since those may now learn
  # something too, until nothing changes. Nil when a tile is left with no shape.
  defp settle(options, []), do: options

  defp settle(options, [tile | pending]) do
    before = Map.fetch!(options, tile)

    case narrow(options, tile, before) do
      ^before -> settle(options, pending)
      @none -> nil
      set -> settle(Map.put(options, tile, set), around(options, tile) ++ pending)
    end
  end

  # The shapes of the tile that its neighbours allow. Towards a neighbour whose every shape reaches back the tile must
  # connect; towards one with no shape reaching back (an obstruction and the edge of the board among them) it cannot.
  defp narrow(options, {row, col}, set) do
    Enum.reduce(@facing, set, fn {{down, across}, linking, back}, set ->
      theirs = Map.get(options, {row + down, col + across}, @none)

      case theirs &&& back do
        @none -> set &&& bxor(@any, linking)
        ^theirs -> set &&& linking
        _some -> set
      end
    end)
  end

  # `settle`, taking turns with `cut_early_loops` until neither finds more.
  defp settle_as_loop(options, []), do: options

  defp settle_as_loop(options, pending) do
    with %{} = options <- settle(options, pending),
         {options, changed} <- cut_early_loops(options) do
      settle_as_loop(options, changed)
    end
  end

  # Joins the tiles along the connections that are certain into strands. An open connection between the two ends of one
  # strand would close a loop that leaves other tiles out, so it is ruled out, unless the strand already holds every
  # tile. Answers the board with the tiles this changed, or nil when a loop that leaves tiles out is already closed.
  defp cut_early_loops(options) do
    {strands, count, open, closed} =
      for {{row, col} = tile, set} <- options,
          set != @none,
          {{down, across}, linking, _back} <- @onward,
          (set &&& linking) != @none,
          reduce: {%{}, Enum.count(options, fn {_tile, set} -> set != @none end), [], false} do
        {strands, count, open, closed} ->
          near = {row + down, col + across}

          cond do
            (set &&& linking) != set -> {strands, count, [{tile, near, linking} | open], closed}
            joined = join(strands, tile, near) -> {joined, count - 1, open, closed}
            true -> {strands, count, open, true}
          end
      end

    cond do
      closed and count > 1 -> nil
      count == 1 -> {options, []}
      true -> cut(options, strands, open, [])
    end
  end

  defp cut(options, _strands, [], changed), do: {options, changed}

  defp cut(options, strands, [{tile, near, linking} | open], changed) do
    if root(strands, tile) == root(strands, near) do
      case options[tile] &&& bxor(@any, linking) do
        @none -> nil
        set -> cut(Map.put(options, tile, set), strands, open, [tile, near | changed])
      end
    else
      cut(options, strands, open, changed)
    end
  end

  # The strands are a map from a tile to another tile of its strand, each a step closer to the one tile the strand is
  # known by. The smaller strand is hung under the larger, which keeps the way there short. Nil when the two were in
  # one strand already.
  defp join(strands, a, b) do
    {one, other} = {root(strands, a), root(strands, b)}
    {small, large} = if size(strands, one) <= size(strands, other), do: {one, other}, else: {other, one}

    if one != other do
      strands |> Map.put(small, large) |> Map.put({:size, large}, size(strands, one) + size(strands, other))
    end
  end

  defp root(strands, tile) do
    case strands do
      %{^tile => further} -> root(strands, further)
      _ -> tile
    end
  end

  defp size(strands, root), do: Map.get(strands, {:size, root}, 1)

  # The time to print every trace that is down to one shape.
  defp print_time(options) do
    for {{row, col}, set} <- options, {_char, _links, time} <- known(set), reduce: 0 do
      total -> total + time * (1 + row + 1000 * col)
    end
  end

  # The positions next to this one that are on the board.
  defp around(options, {row, col}) do
    for {down, across} <- @sides, near = {row + down, col + across}, is_map_key(options, near), do: near
  end

  # A tile that can still be several shapes, one with the fewest (the first of them, reading the board like a page),
  # or nil when every tile is settled.
  defp undecided(options) do
    candidates = for {tile, set} <- options, count = popcount(set), count > 1, do: {count, tile}
    with {_count, tile} <- Enum.min(candidates, fn -> nil end), do: tile
  end

  defp popcount(set), do: set |> Integer.digits(2) |> Enum.sum()

  # The shape of a set that holds exactly one, as a list of one or none.
  defp known(set) do
    for {shape, index} <- Enum.with_index(@shapes), set == 1 <<< index, do: shape
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
