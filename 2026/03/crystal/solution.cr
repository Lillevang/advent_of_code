require "collections"

alias Forest = Collections::DenseGrid(Bool)

# Can manage multiple grides separated by a blank line - used for testing
def forests(input : String) : Array(Forest)
  input.split(/\n\s*\n/).map(&.lines.map(&.strip).reject(&.empty?)).reject(&.empty?).map do |rows|
    forest = Forest.new(rows.size, rows.max_of(&.size), false)
    rows.each_with_index do |line, row|
      line.each_char_with_index { |char, col| forest[row, col] = true if char == '#' }
    end
    forest
  end
end

def tree?(forest : Forest, row : Int32, col : Int32) : Bool
  row.in?(0...forest.rows) && col.in?(0...forest.cols) && forest[row, col]
end

# Number of squares with a tree on each of the four corners.
#
# Every ordered pair of trees is a candidate edge; turning that edge a quarter turn gives the only place the other
# two corners can be. Grid-aligned squares are found once, from their top edge read left to right. With rotation
# allowed every square is found from each of its four edges, hence the division.
def count_squares(forest : Forest, any_rotation : Bool) : Int64
  trees = [] of {Int32, Int32}
  forest.each_with_coords { |tree, row, col| trees << {row, col} if tree }

  found = 0_i64
  trees.each do |(row, col)|
    trees.each do |(other_row, other_col)|
      down, right = other_row - row, other_col - col
      next if down == 0 && right == 0
      next unless any_rotation || (down == 0 && right > 0)
      found += 1 if tree?(forest, row + right, col - down) && tree?(forest, other_row + right, other_col - down)
    end
  end
  any_rotation ? found // 4 : found
end

def part_one(input : String) : Array(Int64)
  forests(input).map { |forest| count_squares(forest, any_rotation: false) }
end

def part_two(input : String) : Array(Int64)
  forests(input).map { |forest| count_squares(forest, any_rotation: true) }
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
input = File.read(paths.first? || "input")
which = parts.first? || "both"

# One count per map, so the multi-map example files print several numbers on a line.
puts part_one(input).join(" ") unless which == "2"
puts part_two(input).join(" ") unless which == "1"
