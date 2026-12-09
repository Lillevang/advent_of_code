defmodule Solution do
  @shift 100_000_000_000_000

  def part1(input), do: input |> recipe() |> password()
  def part2(input) do
    {seed, start, length} = recipe(input)
    password({seed, start + @shift, length})
  end

  defp password({seed, start, length}) do
    for index <- (start - 1)..(start + length - 2)//1, into: "", do: letter(seed, index)
  end

  defp letter(seed, index) when index < byte_size(seed), do: binary_part(seed, index, 1)
  defp letter(seed, index), do: letter(seed, source(seed, index))

  defp source(seed, index) do
    past = index - byte_size(seed)
    step = step_writing(past)
    2 * step - 2 - (past - div(step * (step - 1), 2))
  end

  defp step_writing(past), do: (past * 2) |> :math.sqrt() |> trunc() |> settle(past)

  defp settle(step, past) do
    cond do
      div(step * (step + 1), 2) <= past -> settle(step + 1, past)
      step > 1 and div(step * (step - 1), 2) > past -> settle(step - 1, past)
      true -> step
    end
  end

  defp recipe(input) do
    [seed, start, length] =
      for line <- String.split(input, "\n", trim: true), do: line |> String.split(":") |> List.last() |> String.trim()

    {seed, String.to_integer(start), String.to_integer(length)}
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
