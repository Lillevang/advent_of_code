defmodule Solution do

  def part1(input), do: input |> ranked(:desc) |> product_of_first_three()

  def part2(input), do: input |> ranked(:asc) |> product_of_first_three()

  defp ranked(input, order) do
    input
    |> String.split()
    |> Enum.map(&String.to_integer/1)
    |> Enum.frequencies()
    |> Enum.sort_by(fn {id, count} ->
      {if(order == :desc, do: -count, else: count), id}
    end)
    |> Enum.map(&elem(&1, 0))
  end

  defp product_of_first_three([a, b, c | _]), do: a * b * c
  defp product_of_first_three(_), do: raise("need at least three distinct ids")
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: IO.puts(Solution.part1(input))
if which != "1", do: IO.puts(Solution.part2(input))
