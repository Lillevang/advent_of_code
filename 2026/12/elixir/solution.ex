defmodule Solution do
  import Bitwise

  # The room the whole workshop is one recursive deployment of.
  @entrance ?T

  # How many times the map of room names is expanded before the rooms become walls and floor.
  @expansions 8

  # Sides of a square, paired so that `bxor(side, 1)` is the side facing it.
  @up 0
  @down 1
  @left 2
  @right 3

  # One step off each side, as {row, column}.
  @ahead {{-1, 0}, {1, 0}, {0, -1}, {0, 1}}

  # A port is an opening in the outer wall of a block, `{side, offset}`: the side it is on and how many cells along
  # that side it sits.
  #
  # A block is a deployed room seen from outside: how wide it is in cells (`size`), the openings in its outer wall
  # that lead anywhere (`ports`, each with its number), and the fewest steps from each opening to each other one
  # (`steps`, by `{from, to}` number, with no entry where there is no way through).
  #
  # This is all a larger room needs to know about the rooms it is filled with, so a room of any depth is worked out
  # once per name and never drawn.

  def part1(input), do: input |> rooms() |> fewest_steps(@expansions)

  @doc """
  The fewest steps from the leftmost column to the rightmost one, once the entrance room's map has been expanded
  `expansions` times and every room in it deployed in mundane mode.
  """
  def fewest_steps(rooms, expansions) do
    # Every room as a block at every depth: first all of them in mundane mode, then each filled with the ones
    # before. The entrance room's own map is one filling; each expansion is one more.
    mundane = Map.new(rooms, fn {name, _layout, floor} -> {name, mundane(floor)} end)

    1..(expansions + 1)
    |> Enum.reduce(mundane, fn _depth, blocks ->
      Map.new(rooms, fn {name, layout, _floor} -> {name, filled_with(layout, blocks)} end)
    end)
    |> Map.fetch!(@entrance)
    |> across()
  end

  @doc "The rooms of the schematic, as `{name, layout, floor}`."
  def rooms(input) do
    # Blank lines split the input into groups: a header, a layout and a floor for every room.
    input
    |> String.split("\n")
    |> Enum.chunk_by(&(&1 == ""))
    |> Enum.reject(&(hd(&1) == ""))
    |> Enum.chunk_every(3)
    |> Enum.map(fn [[header], layout, floor] ->
      # The header is `Room "T":`, the name right after the first quote.
      [_room, <<name, _rest::binary>> | _] = String.split(header, "\"")
      {name, layout, floor}
    end)
  end

  # The room in mundane mode: a flood fill from each opening over the floor.
  defp mundane(floor) do
    width = length(floor)
    floor = List.to_tuple(floor)
    last = width - 1

    ports =
      for along <- 0..last,
          {side, row, column} <- [{@up, 0, along}, {@down, last, along}, {@left, along, 0}, {@right, along, last}],
          floor?(floor, row, column),
          do: {{side, along}, {row, column}}

    steps =
      for {{_port, start}, from} <- Enum.with_index(ports),
          seen = flood(:queue.from_list([start]), %{start => 0}, floor, width),
          {{_other, cell}, to} <- Enum.with_index(ports),
          is_map_key(seen, cell),
          into: %{},
          do: {{from, to}, seen[cell]}

    through(width, Enum.map(ports, &elem(&1, 0)), steps)
  end

  defp floor?(floor, row, column), do: :binary.at(elem(floor, row), column) == ?.

  # The steps from one floor cell to every other one in reach.
  defp flood(queue, seen, floor, width) do
    case :queue.out(queue) do
      {:empty, _queue} ->
        seen

      {{:value, {row, column} = at}, queue} ->
        found =
          for {down, right} <- Tuple.to_list(@ahead),
              {beside_row, beside_column} = cell = {row + down, column + right},
              beside_row in 0..(width - 1)//1 and beside_column in 0..(width - 1)//1,
              floor?(floor, beside_row, beside_column) and not is_map_key(seen, cell),
              do: cell

        seen = Enum.reduce(found, seen, &Map.put(&2, &1, seen[at] + 1))
        flood(Enum.reduce(found, queue, &:queue.in/2), seen, floor, width)
    end
  end

  # Drops the openings that reach no other opening. A way in that is also the only way out is a dead end to
  # everything outside the block.
  defp through(size, ports, steps) do
    leading = for {{from, to}, _found} <- steps, from != to, into: MapSet.new(), do: from

    kept = for {port, old} <- Enum.with_index(ports), old in leading, do: {port, old}

    renumbered = kept |> Enum.with_index() |> Map.new(fn {{_port, old}, new} -> {old, new} end)

    # An opening that is kept only has ways to other openings that are kept.
    kept_steps =
      for {{from, to}, found} <- steps, is_map_key(renumbered, from), into: %{} do
        {{renumbered[from], renumbered[to]}, found}
      end

    %{size: size, ports: Map.new(kept, fn {port, old} -> {port, renumbered[old]} end), steps: kept_steps}
  end

  # The fewest steps from any opening on the left to any opening on the right.
  defp across(block) do
    sides = Map.new(block.ports, fn {{side, _offset}, nth} -> {nth, side} end)

    block.steps
    |> Enum.filter(fn {{from, to}, _found} -> sides[from] == @left and sides[to] == @right end)
    |> Enum.map(fn {_pair, found} -> found end)
    |> Enum.min()
  end

  # The room in recursive mode, filled with rooms that are already known as blocks.
  #
  # It is a graph. Every opening of every block inside is a node; a block joins its own openings at the steps it
  # takes to cross it, and two blocks side by side join where both have an opening, one step apart.
  defp filled_with(layout, blocks) do
    width = length(layout)

    inside =
      for {names, row} <- Enum.with_index(layout),
          {name, column} <- Enum.with_index(String.to_charlist(names)),
          into: %{},
          do: {{row, column}, Map.fetch!(blocks, name)}

    # The node of each block's first opening; the rest of its openings follow in order.
    {first, _nodes} =
      Enum.reduce(inside |> Map.keys() |> Enum.sort(), {%{}, 0}, fn place, {first, nodes} ->
        {Map.put(first, place, nodes), nodes + map_size(inside[place].ports)}
      end)

    openings =
      for {{row, column} = place, block} <- inside, {{side, offset}, nth} <- block.ports do
        node = first[place] + nth
        own = for {{^nth, other}, cost} <- block.steps, other != nth, do: {node - nth + other, cost}

        {down, right} = elem(@ahead, side)
        beside = {row + down, column + right}
        facing = {bxor(side, 1), offset}

        case inside do
          %{^beside => neighbour} ->
            case neighbour.ports do
              %{^facing => other} -> {node, [{first[beside] + other, 1} | own], nil}
              _closed -> {node, own, nil}
            end

          _outside ->
            # An opening in the outer wall, dead ends included.
            along = if side < @left, do: column, else: row
            {node, own, {side, block.size * along + offset}}
        end
      end

    edges = Map.new(openings, fn {node, joined, _outer} -> {node, joined} end)
    outer = for {node, _joined, port} <- openings, port != nil, do: {port, node}

    # The filled room seen from outside.
    steps =
      for {{_port, start}, from} <- Enum.with_index(outer),
          best = search(:gb_sets.singleton({0, start}), %{start => 0}, edges),
          {{_other, node}, to} <- Enum.with_index(outer),
          is_map_key(best, node),
          into: %{},
          do: {{from, to}, best[node]}

    through(inside[{0, 0}].size * width, Enum.map(outer, &elem(&1, 0)), steps)
  end

  # Dijkstra: the fewest steps from the start to every node in reach.
  defp search(queue, best, edges) do
    if :gb_sets.is_empty(queue) do
      best
    else
      {{so_far, node}, queue} = :gb_sets.take_smallest(queue)

      if so_far > best[node] do
        search(queue, best, edges)
      else
        {queue, best} =
          Enum.reduce(edges[node], {queue, best}, fn {to, cost}, {queue, best} ->
            case best do
              %{^to => known} when known <= so_far + cost -> {queue, best}
              _further -> {:gb_sets.add({so_far + cost, to}, queue), Map.put(best, to, so_far + cost)}
            end
          end)

        search(queue, best, edges)
      end
    end
  end
end

# Args: a number is another number of expansions (0 gives the example's 40), anything else is the input file path.
{counts, paths} = Enum.split_with(System.argv(), &match?({_count, ""}, Integer.parse(&1)))
input = File.read!(List.first(paths, "input"))

case counts do
  [] -> input |> Solution.part1() |> IO.puts()
  [count | _] -> input |> Solution.rooms() |> Solution.fewest_steps(String.to_integer(count)) |> IO.puts()
end
