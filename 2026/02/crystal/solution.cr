require "collections"

COLORS = "roygbv"

def color_index(instruction : Char) : Int32
  COLORS.index(instruction) || raise "unknown color: #{instruction.inspect}"
end

# Distance from a waypoint of color *from* to the next one of color *to*, the same color means a full lap of 6.
def distance(from : Char, to : Char) : Int64
  forward = (color_index(to) - color_index(from)) % COLORS.size
  (forward.zero? ? COLORS.size : forward).to_i64
end

def instructions(input : String) : Array(Char)
  input.chars.reject(&.whitespace?)
end

# Total distance travelled when following the program, starting on red.
def part_one(input : String) : Int64
  position = 'r'
  instructions(input).sum(0_i64) do |target|
    distance(position, target).tap { position = target }
  end
end

# Total distance when the program is rearranged greedily: at every step the robot takes whichever remaining instruction moves it the furthest.
def part_two(input : String) : Int64
  remaining = Collections::Counter(Char).new(instructions(input))
  position = 'r'
  total = 0_i64
  until remaining.empty?
    # Each color is a different distance away, so the best choice is unique.
    target = remaining.keys.max_by { |color| distance(position, color) }
    total += distance(position, target)
    remaining.delete(target) if remaining.increment(target, -1).zero?
    position = target
  end
  total
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
input = File.read(paths.first? || "input")
which = parts.first? || "both"

puts part_one(input) unless which == "2"
puts part_two(input) unless which == "1"
