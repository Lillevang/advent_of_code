defmodule Solution do
  # The largest value the screen of part two can show: four digits.
  @screen_limit 9_999

  @doc "The sum of every number reachable from 0 in at most three presses."
  def part1(input), do: input |> buttons() |> reachable(3, nil) |> Enum.sum()

  @doc "The sum of every number reachable in any number of presses, on a screen of four digits."
  def part2(input), do: input |> buttons() |> reachable(nil, @screen_limit) |> Enum.sum()

  # Every value the screen can show starting from 0, in at most `presses` presses (nil: as many as it takes). A
  # press that would show more than `limit` does nothing (nil: the screen has no limit).
  #
  # Each round presses every button on the values that were new in the round before; a value seen earlier would only
  # lead where it already led. With a limit there are finitely many values, so the rounds run dry.
  defp reachable(buttons, presses, limit), do: search(buttons, presses, limit, [0], MapSet.new([0]))

  defp search(_buttons, _presses, _limit, [], seen), do: seen
  defp search(_buttons, 0, _limit, _frontier, seen), do: seen

  defp search(buttons, presses, limit, frontier, seen) do
    shown =
      for value <- frontier,
          button <- buttons,
          shown = press(button, value),
          limit == nil or shown <= limit,
          shown not in seen,
          uniq: true,
          do: shown

    search(buttons, presses && presses - 1, limit, shown, MapSet.union(seen, MapSet.new(shown)))
  end

  # `[A]` writes A after the digits on the screen; a lone 0 is replaced.
  defp press({:append, digits}, 0), do: String.to_integer(digits)
  defp press({:append, digits}, value), do: String.to_integer("#{value}#{digits}")
  defp press({:multiply, factor}, value), do: value * factor
  defp press({:divide, divisor}, value), do: div(value, divisor)
  # `[A->B]`: every A on the screen becomes B.
  defp press({:replace, from, to}, value) do
    value |> Integer.to_string() |> String.replace(from, to) |> String.to_integer()
  end

  # `[oct]`: the screen shows the value's octal digits, read as decimal.
  defp press(:octal, value), do: value |> Integer.to_string(8) |> String.to_integer()
  # `[bksp]` drops the last digit; a single digit leaves 0.
  defp press(:backspace, value), do: div(value, 10)

  defp buttons(input) do
    input |> String.split() |> Enum.map(&(&1 |> String.trim_leading("[") |> String.trim_trailing("]") |> button()))
  end

  defp button("oct"), do: :octal
  defp button("bksp"), do: :backspace
  defp button("*" <> factor), do: {:multiply, String.to_integer(factor)}
  defp button("/" <> divisor), do: {:divide, String.to_integer(divisor)}

  defp button(label) do
    case String.split(label, "->") do
      [from, to] -> {:replace, from, to}
      [digits] -> {:append, digits}
    end
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
