defmodule Solution do
  # The item number of the hard copy of pi.
  @item 2026

  # One line of the logistics software is `{add, value, guard, limit}`: `acc = acc + value` when `add`, otherwise
  # `acc = value - acc`. `guard` is "<", ">" or nil for an unconditional line.

  @doc "The location the software reports for the item."
  def part1(input), do: input |> program() |> Enum.reduce(@item, &apply_line/2)

  @doc "How many locations hold the item: starts with every location once and counts how many end up on it."
  def part2(input) do
    program = program(input)

    program
    |> Enum.reduce(everywhere(program), &advance/2)
    |> Enum.filter(fn {low, high, _count} -> low <= @item and @item <= high end)
    |> Enum.sum_by(fn {_low, _high, count} -> count end)
  end

  defp program(input), do: input |> String.split("\n", trim: true) |> Enum.map(&instruction(String.split(&1)))

  defp instruction(["acc", "=", "acc", "+", value | guard]), do: guarded(true, value, guard)
  defp instruction(["acc", "=", value, "-", "acc" | guard]), do: guarded(false, value, guard)

  defp guarded(add, value, []), do: {add, String.to_integer(value), nil, 0}
  defp guarded(add, value, ["if", "acc", guard, limit]), do: {add, String.to_integer(value), guard, String.to_integer(limit)}

  defp runs?({_add, _value, "<", limit}, acc), do: acc < limit
  defp runs?({_add, _value, ">", limit}, acc), do: acc > limit
  defp runs?(_instruction, _acc), do: true

  # What the line turns a value it runs on into.
  defp image({true, value, _guard, _limit}, acc), do: acc + value
  defp image({false, value, _guard, _limit}, acc), do: value - acc

  defp apply_line(instruction, acc), do: if(runs?(instruction, acc), do: image(instruction, acc), else: acc)

  # Cuts the values low to high at the guard: `{low, high}` of the part the line leaves alone, then of the part it
  # runs on. A part with nothing in it has its low above its high.
  defp cut({_add, _value, "<", limit}, low, high), do: {{max(low, limit), high}, {low, min(high, limit - 1)}}
  defp cut({_add, _value, ">", limit}, low, high), do: {{low, min(high, limit)}, {max(low, limit + 1), high}}
  defp cut(_instruction, low, high), do: {{low, low - 1}, {low, high}}

  # No start further from zero than this can end on the item: every line moves the accumulator by at most its own
  # number, so a start that far out stays far out.
  defp reach(program) do
    Enum.reduce(program, abs(@item) + 1, fn {_add, value, _guard, limit}, bound -> bound + abs(value) + abs(limit) end)
  end

  # Every location once, before the software has run. A segment `{low, high, count}` is a run of accumulator values
  # that each have `count` starting values leading to them.
  defp everywhere(program) do
    bound = reach(program)
    [{-bound, bound, 1}]
  end

  # Runs one instruction on every value at once. Each segment is cut at the guard; the part the line runs on is
  # shifted or mirrored, the rest stays, and where the two land on the same values their counts add up.
  defp advance({add, _value, _guard, _limit} = instruction, segments) do
    change =
      Enum.reduce(segments, %{}, fn {segment_low, segment_high, count}, change ->
        {{stay_low, stay_high}, {low, high}} = cut(instruction, segment_low, segment_high)
        # A mirrored run comes out the other way round. An empty run stays empty either way.
        {from, to} = if add, do: {low, high}, else: {high, low}

        change
        |> mark(stay_low, stay_high, count)
        |> mark(image(instruction, from), image(instruction, to), count)
      end)

    edges = change |> Map.keys() |> Enum.sort()

    # The last edge only ever steps back down to nothing, so leaving it without a next edge loses no segment.
    edges
    |> Enum.zip(Enum.drop(edges, 1))
    |> Enum.flat_map_reduce(0, fn {edge, next}, count ->
      count = count + change[edge]
      {if(count > 0, do: [{edge, next - 1, count}], else: []), count}
    end)
    |> elem(0)
  end

  # Adds `count` to every value from low to high, as a step up at low and a step back down after high.
  defp mark(change, low, high, _count) when low > high, do: change

  defp mark(change, low, high, count) do
    change |> Map.update(low, count, &(&1 + count)) |> Map.update(high + 1, -count, &(&1 - count))
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
