COLOURS = "roygbv"
# Every colour at once: what an illegible position, or an instruction nothing has pinned down yet, may be.
ANY = 0b111111_u8

# The colours a position of the barcode may be printed as, one bit per colour.
def allowed(colour : Char) : UInt8
  colour == '?' ? ANY : 1_u8 << COLOURS.index!(colour)
end

# Whether the instructions, repeated, can reproduce every legible colour of *barcode*. *instructions* is scratch
# space with one element per instruction; whatever it holds is overwritten.
#
# Position i is printed by instruction i % period, so each instruction may only be a colour that all of its
# positions allow. The period works as long as every instruction is left with at least one.
def printable?(barcode : Array(UInt8), instructions : Slice(UInt8)) : Bool
  instructions.fill(ANY)
  barcode.each_with_index do |colours, position|
    # An illegible position rules nothing out, and skipping it saves the division.
    next if colours == ANY
    return false if (instructions[position % instructions.size] &= colours) == 0
  end
  true
end

# The fewest instructions that print *barcode*. The whole barcode is always printable, so the search ends there.
def fewest_instructions(barcode : String) : Int32
  colours = barcode.chars.map { |colour| allowed(colour) }
  # One buffer for every count tried, rather than a new array each time.
  scratch = Slice(UInt8).new(colours.size, ANY)
  (1..colours.size).find(colours.size) { |period| printable?(colours, scratch[0, period]) }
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
