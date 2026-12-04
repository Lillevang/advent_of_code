# The first version: a union-find from my collections shard. It is correct, and about fifty times slower than
# solution.cr end to end, because it builds a new hash-backed set for every count tried. Kept for comparison.
require "collections"

COLOURS = "roygbv".chars

# A node is either a slot in the instruction list or one of the colours.
alias Node = Int32 | Char

# Whether *period* instructions, repeated, can reproduce every legible colour of *barcode*.
#
# Position i is printed by instruction i % period, so every legible position ties its instruction slot to its
# colour. The period works as long as that never ties two different colours together.
def printable?(barcode : String, period : Int32) : Bool
  same = Collections::DisjointSet(Node).new
  barcode.each_char_with_index do |colour, position|
    next if colour == '?'
    same.union(position % period, colour)
    return false if COLOURS.any? { |other| other != colour && same.connected?(colour, other) }
  end
  true
end

# The fewest instructions that print *barcode*. The whole barcode is always printable, so the search ends there.
def fewest_instructions(barcode : String) : Int32
  (1..barcode.size).find(barcode.size) { |period| printable?(barcode, period) }
end

def barcodes(input : String) : Array(String)
  input.lines.map(&.strip).reject(&.empty?)
end

def part_one(input : String) : Int32
  barcodes(input).sum { |barcode| fewest_instructions(barcode) }
end

# The newlines were never there: the document is one long barcode.
def part_two(input : String) : Int32
  fewest_instructions(barcodes(input).join)
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
input = File.read(paths.first? || "input")
which = parts.first? || "both"

puts part_one(input) unless which == "2"
puts part_two(input) unless which == "1"
