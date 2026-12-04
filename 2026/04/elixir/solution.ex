defmodule Solution do
  @doc "The fewest instructions for each barcode, added up."
  def part1(input), do: input |> barcodes() |> Enum.map(&fewest_instructions/1) |> Enum.sum()

  @doc "The fewest instructions when the newlines were never there: the document is one long barcode."
  def part2(input), do: input |> barcodes() |> Enum.join() |> fewest_instructions()

  # The whole barcode is always printable, so the search ends there at the latest.
  defp fewest_instructions(barcode) do
    legible =
      for {colour, position} <- barcode |> String.to_charlist() |> Enum.with_index(),
          colour != ??,
          do: {position, colour}

    Enum.find(1..String.length(barcode), &printable?(legible, &1))
  end

  # Position i is printed by instruction rem(i, period), so every legible position pins its instruction to its
  # colour. The period works as long as no instruction is pinned to two different colours.
  defp printable?(legible, period) do
    legible
    |> Enum.reduce_while(%{}, fn {position, colour}, pinned ->
      slot = rem(position, period)

      case pinned do
        %{^slot => ^colour} -> {:cont, pinned}
        %{^slot => _other} -> {:halt, nil}
        _free -> {:cont, Map.put(pinned, slot, colour)}
      end
    end)
    |> is_map()
  end

  defp barcodes(input) do
    input |> String.split("\n") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
