defmodule Solution do
  @doc "Squares with a tree on every corner whose sides follow the grid, one count per map."
  def part1(input), do: input |> forests() |> Enum.map(&count_squares(&1, false))

  @doc "Squares with a tree on every corner at any rotation, one count per map."
  def part2(input), do: input |> forests() |> Enum.map(&count_squares(&1, true))

  defp count_squares(trees, any_rotation) do
    found =
      for {row, col} <- trees,
          {other_row, other_col} <- trees,
          down = other_row - row,
          right = other_col - col,
          {down, right} != {0, 0},
          any_rotation or (down == 0 and right > 0),
          MapSet.member?(trees, {row + right, col - down}),
          MapSet.member?(trees, {other_row + right, other_col - down}),
          reduce: 0 do
        count -> count + 1
      end

    if any_rotation, do: div(found, 4), else: found
  end

  defp forests(input) do
    input
    |> String.split(~r/\n\s*\n/, trim: true)
    |> Enum.map(&trees/1)
    |> Enum.reject(&Enum.empty?/1)
  end

  defp trees(map) do
    for {line, row} <- map |> String.split("\n", trim: true) |> Enum.with_index(),
        {?#, col} <- line |> String.trim() |> String.to_charlist() |> Enum.with_index(),
        into: MapSet.new() do
      {row, col}
    end
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

# One count per map, so the multi-map example files print several numbers on a line.
if which != "2", do: input |> Solution.part1() |> Enum.join(" ") |> IO.puts()
if which != "1", do: input |> Solution.part2() |> Enum.join(" ") |> IO.puts()
