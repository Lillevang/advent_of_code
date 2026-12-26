defmodule Solution do
  # The four instructions, up, right, down and left, as steps `{row, col}`.
  @steps [{-1, 0}, {0, 1}, {1, 0}, {0, -1}]
  # Further than any walk on a map: the distance to a tile that cannot be reached.
  @far 1_000_000_000
  # The most joint positions a table of broadcast distances may cover.
  @table_limit 100_000

  def part1(input), do: input |> regions() |> Enum.map(&fewest_instructions/1) |> Enum.product()
  def part2(input), do: input |> regions() |> Enum.map(&fewest_broadcasts/1) |> Enum.product()

  # The regions of a puzzle input, which blank lines keep apart.
  defp regions(input) do
    input
    |> String.split("\n")
    |> Enum.map(&String.trim_trailing/1)
    |> Enum.chunk_by(&(&1 == ""))
    |> Enum.reject(&(hd(&1) == ""))
    |> Enum.map(&region/1)
  end

  # One group of robots and the map of the area they work in: `{map, robots, shelters}`. The map has what is on every
  # tile `{row, col}` a robot can stand on, so a tile it does not have is a crystal.
  defp region(rows) do
    tiles =
      for {line, row} <- Enum.with_index(rows),
          {char, col} <- Enum.with_index(String.to_charlist(line)),
          char != ?#,
          do: {{row, col}, char}

    {Map.new(tiles), for({spot, ?@} <- tiles, do: spot), for({spot, ?S} <- tiles, do: spot)}
  end

  # The fewest instructions that put every robot on a shelter of its own.
  #
  # Robots never cost each other a step. When one would have to pass another that is in its way, the two can swap
  # shelters instead, and the steps add up to the same. So the answer is the cheapest way to hand out the shelters,
  # each robot walking as if it were alone.
  #
  # `best[taken]` is the cheapest way to send the first robots, as many as there are shelters in `taken`, to exactly
  # those shelters. A set of shelters only grows, so going through them in order has each one settled when it is read.
  defp fewest_instructions({map, robots, shelters}) do
    walks =
      for robot <- robots do
        steps = steps_from(map, [robot], %{robot => 0})
        shelters |> Enum.map(&Map.get(steps, &1, @far)) |> Enum.with_index()
      end
      |> List.to_tuple()

    all = Bitwise.bsl(1, length(shelters))

    {_best, fewest} =
      Enum.reduce(0..(all - 1), {%{0 => 0}, @far}, fn taken, {best, fewest} ->
        robot = ones(taken)

        case best do
          %{^taken => cost} when robot == tuple_size(walks) -> {best, min(fewest, cost)}
          %{^taken => cost} -> {hand_out(best, taken, cost, elem(walks, robot)), fewest}
          _unreached -> {best, fewest}
        end
      end)

    if fewest == @far, do: raise("not every robot can reach a shelter")
    fewest
  end

  # Gives the next robot each shelter that is free and that it can walk to.
  defp hand_out(best, taken, cost, walks) do
    for {walk, shelter} <- walks, Bitwise.band(taken, Bitwise.bsl(1, shelter)) == 0, walk != @far, reduce: best do
      best -> Map.update(best, Bitwise.bor(taken, Bitwise.bsl(1, shelter)), cost + walk, &min(&1, cost + walk))
    end
  end

  # How many shelters are in a set of them.
  defp ones(0), do: 0
  defp ones(taken), do: Bitwise.band(taken, 1) + ones(Bitwise.bsr(taken, 1))

  # The length of the shortest walk to every tile that can be reached, counted outwards from the tiles on the edge.
  defp steps_from(_map, [], steps), do: steps

  defp steps_from(map, edge, steps) do
    {beyond, steps} =
      for {row, col} = spot <- edge, {down, right} <- @steps, reduce: {[], steps} do
        {beyond, steps} ->
          near = {row + down, col + right}

          if is_map_key(map, near) and not is_map_key(steps, near) do
            {[near | beyond], Map.put(steps, near, steps[spot] + 1)}
          else
            {beyond, steps}
          end
      end

    steps_from(map, Enum.reverse(beyond), steps)
  end

  # Part two: the fewest instructions, each one followed by every robot that can, that end with all the robots on a
  # shelter at once.
  #
  # Every robot is walled in with one shelter, so robots never meet and a position is just the tile of each robot. There
  # are far too many of those to visit them all (17 tiles each for 12 robots), so the search is steered by tables: the
  # robots are split into small groups, and for a group alone the exact answer from every position fits in memory. The
  # whole region needs at least as many instructions as its slowest group, and following the positions where that bound
  # plus the instructions already sent is lowest reaches the answer without visiting most of the others.
  defp fewest_broadcasts({map, robots, _shelters}) do
    walkers = Enum.map(robots, &walker_from(map, &1))
    tables = walkers |> grouped() |> Enum.map(&table(walkers, &1))
    sizes = Enum.map(walkers, & &1.tiles)
    home = code_of(Enum.map(walkers, & &1.shelter), sizes)
    # A position is one number, the tile of each robot as a digit. The queue has them as `{bound, position}`, so the
    # smallest in it is the one to follow.
    search(:gb_sets.singleton({0, 0}), %{0 => 0}, {walkers, sizes, tables, home})
  end

  # `sent` is the fewest instructions each position has been reached with so far.
  defp search(queue, sent, {walkers, sizes, tables, home} = region) do
    if :gb_sets.is_empty(queue), do: raise("no broadcast brings every robot to a shelter")
    {{bound, code}, queue} = :gb_sets.take_smallest(queue)
    so_far = Map.fetch!(sent, code)
    at = tiles_of(code, sizes)

    cond do
      code == home ->
        so_far

      # Reached again with fewer instructions since it was queued.
      bound > so_far + still_needed(tables, at) ->
        search(queue, sent, region)

      true ->
        {queue, sent} =
          Enum.reduce(0..3, {queue, sent}, fn step, {queue, sent} ->
            moved = Enum.zip_with(at, walkers, fn tile, walker -> elem(elem(walker.after, step), tile) end)
            code = code_of(moved, sizes)
            needed = still_needed(tables, moved)

            if Map.get(sent, code, @far) <= so_far + 1 or needed == @far do
              {queue, sent}
            else
              {:gb_sets.add({so_far + 1 + needed, code}, queue), Map.put(sent, code, so_far + 1)}
            end
          end)

        search(queue, sent, region)
    end
  end

  defp code_of(at, sizes), do: Enum.zip_reduce(at, sizes, 0, fn tile, size, code -> code * size + tile end)

  defp tiles_of(code, sizes) do
    {0, at} = List.foldr(sizes, {code, []}, fn size, {rest, at} -> {div(rest, size), [rem(rest, size) | at]} end)
    at
  end

  # A bound on the instructions still to send: what the slowest group needs on its own.
  defp still_needed(tables, at) do
    at = List.to_tuple(at)
    tables |> Enum.map(&from(&1, at)) |> Enum.max()
  end

  # The distance for the robots of a table, given the tile of every robot in the region.
  defp from({indexes, sizes, distance}, at), do: Map.get(distance, code_of(Enum.map(indexes, &elem(at, &1)), sizes), @far)

  # Splits the robots, in order, into groups as large as a table can cover. A group is the indexes of its robots.
  defp grouped(walkers) do
    {groups, _covered} =
      walkers
      |> Enum.with_index()
      |> Enum.reduce({[], 1}, fn
        {walker, index}, {[group | groups], covered} when covered * walker.tiles <= @table_limit ->
          {[[index | group] | groups], covered * walker.tiles}

        {walker, index}, {groups, _covered} ->
          {[[index] | groups], walker.tiles}
      end)

    groups |> Enum.map(&Enum.reverse/1) |> Enum.reverse()
  end

  # The fewest broadcast instructions that bring a few of the robots home together, for every combination of tiles they
  # can be on: `{indexes, sizes, distance}`, with no distance for a combination that never gets them home.
  defp table(walkers, indexes) do
    mine = Enum.map(indexes, &Enum.at(walkers, &1))
    sizes = Enum.map(mine, & &1.tiles)
    home = code_of(Enum.map(mine, & &1.shelter), sizes)
    {indexes, sizes, backwards([home], %{home => 0}, mine, sizes)}
  end

  # Works backwards from all of them being home: the positions one instruction earlier, then the ones before those.
  defp backwards([], distance, _mine, _sizes), do: distance

  defp backwards(edge, distance, mine, sizes) do
    {beyond, distance} =
      for code <- edge, step <- 0..3, from <- earlier(tiles_of(code, sizes), step, mine), reduce: {[], distance} do
        {beyond, distance} when is_map_key(distance, from) -> {beyond, distance}
        {beyond, distance} -> {[from | beyond], Map.put(distance, from, distance[code] + 1)}
      end

    backwards(beyond, distance, mine, sizes)
  end

  # The positions that instruction `step` brings the robots to the tiles `at` from.
  defp earlier(at, step, mine) do
    Enum.zip_reduce(at, mine, [0], fn tile, walker, parts ->
      for part <- parts, source <- elem(elem(walker.before, step), tile), do: part * walker.tiles + source
    end)
  end

  # The robot starting at `start` as a walker: the tiles it can get to, numbered from 0 where it starts, and where the
  # four instructions take it from each.
  #
  # `after[step][tile]` is the tile the robot is on after that instruction; the same tile when a crystal is in the way.
  # `before[step][tile]` lists the tiles that instruction brings the robot to `tile` from.
  defp walker_from(map, start) do
    number = numbered(map, [start], %{start => 0})
    reached = number |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&elem(&1, 0))

    homes = Enum.filter(reached, &(map[&1] == ?S))
    alone = Enum.count(reached, &(map[&1] == ?@)) == 1
    unless alone and length(homes) == 1, do: raise("broadcast needs every robot walled in alone with one shelter")

    after_steps =
      for {down, right} <- @steps do
        for {row, col} = spot <- reached, do: Map.get(number, {row + down, col + right}, number[spot])
      end

    before =
      for targets <- after_steps do
        sources = targets |> Enum.with_index() |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
        for tile <- 0..(length(reached) - 1), do: Map.get(sources, tile, [])
      end

    %{shelter: number[hd(homes)], tiles: length(reached), after: tuples(after_steps), before: tuples(before)}
  end

  # Numbers the tiles in the order they are reached, nearest first.
  defp numbered(_map, [], number), do: number

  defp numbered(map, [{row, col} | reached], number) do
    {found, number} =
      for {down, right} <- @steps, reduce: {[], number} do
        {found, number} ->
          near = {row + down, col + right}

          if is_map_key(map, near) and not is_map_key(number, near) do
            {[near | found], Map.put(number, near, map_size(number))}
          else
            {found, number}
          end
      end

    numbered(map, reached ++ Enum.reverse(found), number)
  end

  # Lists by step and then by tile are looked up all the time, so they are kept as tuples.
  defp tuples(lists), do: lists |> Enum.map(&List.to_tuple/1) |> List.to_tuple()
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
