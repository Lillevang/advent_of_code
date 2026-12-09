defmodule Fraction do
  @moduledoc "An exact fraction `{top, bottom}`, kept in lowest terms with the sign on top."

  def new(top, bottom \\ 1) do
    shared = if bottom < 0, do: -Integer.gcd(top, bottom), else: Integer.gcd(top, bottom)
    {div(top, shared), div(bottom, shared)}
  end

  def minus({a, b}, {c, d}), do: new(a * d - c * b, b * d)
  def times({a, b}, {c, d}), do: new(a * c, b * d)
  def over({a, b}, {c, d}), do: new(a * d, b * c)

  def to_string({top, 1}), do: "#{top}"
  def to_string({top, bottom}), do: "#{top}/#{bottom}"
end

defmodule Solution do
  @zero Fraction.new(0)
  @one Fraction.new(1)
  @half Fraction.new(1, 2)
  # An equation is `{times, x, y}`: so many times each location, added up, comes to the spot x,y. This one has no
  # locations, coming to 0,0.
  @nothing {%{}, @zero, @zero}

  def part1(input), do: input |> note() |> locate("SHOVEL")

  @doc "No line says where X is; it only turns up in where other locations are."
  def part2(input), do: input |> note() |> locate("X")

  defp note(input), do: input |> String.split("\n", trim: true) |> Enum.reduce(%{}, &read/2)

  defp read(line, solved) do
    case reduced(equation(String.split(line)), solved) do
      {times, _x, _y} when map_size(times) == 0 ->
        solved

      {times, _x, _y} = rest ->
        {name, count} = Enum.at(times, 0)
        Map.put(solved, name, minus(@nothing, rest, Fraction.over(Fraction.new(-1), count)))
    end
  end

  # Takes every solved location out of the equation.
  defp reduced({times, _x, _y} = equation, solved) do
    case Enum.find(times, fn {name, _count} -> is_map_key(solved, name) end) do
      nil -> equation
      {name, count} -> reduced(minus(equation, solved[name], count), solved)
    end
  end

  # Starting from "name = 0,0" and taking out everything the note says leaves "nothing = minus where it is".
  defp locate(solved, name) do
    case reduced(of(name), solved) do
      {times, x, y} when map_size(times) == 0 ->
        "#{Fraction.to_string(Fraction.minus(@zero, x))},#{Fraction.to_string(Fraction.minus(@zero, y))}"

      _open ->
        raise "the note does not say where #{name} is"
    end
  end

  defp equation([name, "is", "at", spot]), do: of(name, spot)
  defp equation([name, "is", "between", a, "and", b]), do: name |> of() |> minus(of(a), @half) |> minus(of(b), @half)
  defp equation([name, "is", offset, "from", other]), do: name |> of(offset) |> minus(of(other))

  # A location on its own, coming to `spot` (`123,456` or `-2,+8`).
  defp of(name, spot \\ "0,0") do
    [x, y] = spot |> String.split(",") |> Enum.map(&(&1 |> String.to_integer() |> Fraction.new()))
    {%{name => @one}, x, y}
  end

  # The equation with `factor` times `other` taken away from both sides. A location that cancels out is dropped.
  defp minus({times, x, y}, {other_times, other_x, other_y}, factor \\ @one) do
    left =
      Enum.reduce(other_times, times, fn {name, count}, left ->
        case Fraction.minus(Map.get(left, name, @zero), Fraction.times(count, factor)) do
          {0, _} -> Map.delete(left, name)
          rest -> Map.put(left, name, rest)
        end
      end)

    {left, Fraction.minus(x, Fraction.times(other_x, factor)), Fraction.minus(y, Fraction.times(other_y, factor))}
  end
end

{parts, paths} = Enum.split_with(System.argv(), &(&1 in ["1", "2"]))
input = File.read!(List.first(paths, "input"))
which = List.first(parts, "both")

if which != "2", do: input |> Solution.part1() |> IO.puts()
if which != "1", do: input |> Solution.part2() |> IO.puts()
