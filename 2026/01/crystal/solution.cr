def ranked(lines : Array(String), most_frequent_first : Bool) : Array(Int64)
  counts = lines.map(&.strip).reject(&.empty?).map(&.to_i64).tally
  counts.to_a
    .sort_by! { |(id, count)| {most_frequent_first ? -count : count, id} }
    .map { |(id, _)| id }
end

def product_of_first_three(ids : Array(Int64)) : Int64
  raise "need at least three distinct ids" if ids.size < 3
  ids.first(3).product
end

def part_one(lines : Array(String)) : Int64
  product_of_first_three(ranked(lines, most_frequent_first: true))
end

def part_two(lines : Array(String)) : Int64
  product_of_first_three(ranked(lines, most_frequent_first: false))
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
lines = File.read_lines(paths.first? || "input")
which = parts.first? || "both"

puts part_one(lines) unless which == "2"
puts part_two(lines) unless which == "1"
