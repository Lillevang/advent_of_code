# Run with: elixir solution.ex [1|2] [input_file]
defmodule Solution do
  # Waypoint colors in the order they repeat along the track.
  @colors ~c"roygbv"
  @lap length(@colors)

  @doc "Total distance travelled when following the program, starting on red."
  def part1(input) do
    {total, _position} =
      input
      |> instructions()
      |> Enum.reduce({0, 0}, fn target, {total, position} ->
        {total + distance(position, target), target}
      end)

    total
  end

  @doc """
  Total distance when the program is rearranged greedily: at every step the
  robot takes whichever remaining instruction moves it the furthest.
  """
  def part2(input), do: input |> instructions() |> Enum.frequencies() |> greedy(0, 0)

  defp greedy(remaining, _position, total) when map_size(remaining) == 0, do: total

  defp greedy(remaining, position, total) do
    # Each color is a different distance away, so the best choice is unique.
    target = remaining |> Map.keys() |> Enum.max_by(&distance(position, &1))

    remaining =
      case remaining do
        %{^target => 1} -> Map.delete(remaining, target)
        _ -> Map.update!(remaining, target, &(&1 - 1))
      end

    greedy(remaining, target, total + distance(position, target))
  end

  # The program as indexes into @colors.
  defp instructions(input) do
    for <<char <- input>>, char not in ~c" \t\r\n" do
      Enum.find_index(@colors, &(&1 == char)) || raise "unknown color: #{<<char>>}"
    end
  end

  # Staying put is not an option, so the same color means a full lap of 6.
  defp distance(from, to) do
    case Integer.mod(to - from, @lap) do
      0 -> @lap
      forward -> forward
    end
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: IO.puts(Solution.part1(input))
if which != "1", do: IO.puts(Solution.part2(input))
