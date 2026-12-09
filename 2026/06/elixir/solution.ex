defmodule Solution do
  import Bitwise

  @anchors %{1 => {47, 30}, 2 => {29, 59}, 3 => {56, 35}}
  @small_anchors %{1 => {11, 20}, 2 => {10, 22}, 3 => {12, 20}}

  def part1(input) do
    graph = wiring(input)
    from_corners = graph |> corners() |> Enum.map(&distances(graph, &1))

    graph
    |> Map.keys()
    |> Enum.find(fn light -> from_corners |> Enum.uniq_by(& &1[light]) |> length() == 1 end)
  end

  def part2(input) do
    graph = wiring(input)
    {anchors, light} = if map_size(graph) < 10, do: {@small_anchors, 7}, else: {@anchors, 2026}
    {x, y} = graph |> unfolded() |> oriented(anchors) |> Map.fetch!(light)
    "#{x},#{y}"
  end

  defp wiring(input) do
    for line <- String.split(input, "\n", trim: true),
        [light, others] = String.split(line, "-"),
        other <- String.split(others, ","),
        {a, b} <- [{light, other}, {other, light}],
        reduce: %{} do
      graph ->
        Map.update(graph, String.to_integer(a), MapSet.new([String.to_integer(b)]), &MapSet.put(&1, String.to_integer(b)))
    end
  end

  defp corners(graph), do: for({light, others} <- graph, MapSet.size(others) == 2, do: light)

  defp distances(graph, start), do: spread(graph, [start], %{start => 0}, 1)

  defp spread(_graph, [], found, _wires), do: found

  defp spread(graph, frontier, found, wires) do
    reached = for light <- frontier, other <- graph[light], not is_map_key(found, other), uniq: true, do: other
    spread(graph, reached, Map.merge(found, Map.new(reached, &{&1, wires})), wires + 1)
  end

  defp unfolded(graph) do
    [origin | others] = corners(graph)
    from_origin = distances(graph, origin)
    side = from_origin |> Map.values() |> Enum.max() |> div(2)
    from_along = distances(graph, Enum.find(others, &(from_origin[&1] == side)))

    Map.new(from_origin, fn {light, a} ->
      b = from_along[light]
      {light, {div(a - b + side, 2), div(a + b - side, 2)}}
    end)
  end

  defp oriented(spots, anchors) do
    [{first, {x, y}} | _] = Map.to_list(anchors)

    Enum.find_value(0..7, fn way ->
      {turned_x, turned_y} = turned(spots[first], way)
      shift = {x - turned_x, y - turned_y}
      placed = Map.new(spots, fn {light, spot} -> {light, moved(turned(spot, way), shift)} end)
      if Enum.all?(anchors, fn {light, spot} -> placed[light] == spot end), do: placed
    end)
  end

  defp turned({x, y}, way) do
    {x, y} = if (way &&& 1) == 1, do: {y, x}, else: {x, y}
    {if((way &&& 2) == 2, do: -x, else: x), if((way &&& 4) == 4, do: -y, else: y)}
  end

  defp moved({x, y}, {shift_x, shift_y}), do: {x + shift_x, y + shift_y}
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
