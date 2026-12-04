# Renders part1.gif and/or part2.gif.
# Run with: shards install && crystal run visualize.cr [-- [1|2] [input_file]]
require "vivant"

FILL = {
  'r' => "#e5484d", 'o' => "#f76b15", 'y' => "#ffc53d",
  'g' => "#30a46c", 'b' => "#3e63dd", 'v' => "#8e4ec6",
}
NAME = {'r' => "red", 'o' => "orange", 'y' => "yellow", 'g' => "green", 'b' => "blue", 'v' => "violet"}

BACKGROUND = "#111318"
PANEL      = "#1c2027"
GROUND     = "#161a20"
UNKNOWN    = "#2a2f38"
TEXT       = "#e6e8eb"
MUTED      = "#7b818a"
DONE       = "#3dd68c"
BAR_COLOR  = "#5eb0ef"
CLASH      = "#ff9592"

WIDTH  = 800
HEIGHT = 450
LEFT   =  25
RIGHT  = 775
# Steps shorter than this many seconds are drawn finished rather than mid-way.
TOO_FAST = 0.5

alias Barcode = Array(Char)

# One candidate number of instructions, tried against a barcode. Position i is
# printed by instruction slot i % period. Every instruction starts out able to
# be any colour, and each legible position it has to print narrows it down to
# that one; the barcode is read until an instruction has no colour left.
# *clash* holds the position that narrowed it first and the one that disagrees.
# *slots* is what each instruction had been narrowed to by then, '?' where it
# could still be anything, and *claimed_at* the position that narrowed it.
record Attempt, period : Int32, clash : {Int32, Int32}?, slots : Array(Char), claimed_at : Array(Int32) do
  def works? : Bool
    clash.nil?
  end

  # How many positions of a barcode *size* long were read before stopping.
  def read(size : Int32) : Int32
    (found = clash) ? found[1] + 1 : size
  end
end

def attempt(barcode : Barcode, period : Int32) : Attempt
  slots = Array.new(period, '?')
  claimed_at = Array.new(period, 0)
  barcode.each_with_index do |colour, position|
    next if colour == '?'
    slot = position % period
    if slots[slot] == '?'
      slots[slot] = colour
      claimed_at[slot] = position
    elsif slots[slot] != colour
      return Attempt.new(period, {claimed_at[slot], position}, slots, claimed_at)
    end
  end
  Attempt.new(period, nil, slots, claimed_at)
end

# Every period the solution tries, shortest first, ending with the one that works.
def attempts(barcode : Barcode) : Array(Attempt)
  tried = [] of Attempt
  (1..barcode.size).each do |period|
    tried << attempt(barcode, period)
    break if tried.last.works?
  end
  tried
end

def barcodes(input : String) : Array(Barcode)
  codes = input.lines.map(&.strip).reject(&.empty?).map(&.chars)
  raise "no barcodes to draw" if codes.empty?
  codes.each do |code|
    code.each { |char| raise "unknown color: #{char.inspect}" unless char == '?' || FILL.has_key?(char) }
  end
  codes
end

# One square of a barcode, with its letter. With *open*, a square without a
# colour is an instruction that may still be any of the six, drawn as all of them.
def draw_cell(canvas, x : Float64, y : Float64, size : Float64, colour : Char, *, open : Bool = false, opacity : Float64? = nil)
  legible = colour != '?'
  canvas.rect(x, y, size, size, fill: legible ? FILL[colour] : UNKNOWN, radius: size / 6, opacity: opacity)
  if open && !legible
    FILL.each_value.with_index do |fill, index|
      canvas.circle(x + size * (0.25 + 0.25 * (index % 3)), y + size * (0.36 + 0.28 * (index // 3)), size * 0.085, fill: fill, opacity: opacity)
    end
    return
  end
  canvas.text(x + size / 2, y + size * 0.68, colour, size: size * 0.55, fill: legible ? BACKGROUND : MUTED,
    anchor: "middle", weight: "bold", opacity: opacity)
end

def instructions(count : Int32) : String
  count == 1 ? "1 instruction" : "#{count} instructions"
end

# Part one: one short barcode after another, with what the printer would print
# underneath it. The printer row is the instructions followed by copies of
# themselves. An instruction starts out as any of the six colours. The barcode
# is read left to right: a legible colour narrows the instruction below it down
# to that colour, agrees with it, or leaves it with no colour at all.
class Singles
  CELL      =  52
  PITCH     =  58
  TAPE_X    = 170
  BARCODE_Y =  96
  PRINTER_Y = 190
  # A step is divided into units: one per position read, and a pause on each verdict.
  PAUSE =    2
  UNIT  = 0.16

  @tries : Array(Array(Attempt))
  @totals : Array(Int32)
  getter timeline : Vivant::Timeline

  def initialize(@barcodes : Array(Barcode), @title : String)
    raise "the barcodes are too long to draw one by one" if @barcodes.max_of(&.size) > 10
    @tries = @barcodes.map { |barcode| attempts(barcode) }
    total = 0
    @totals = [0] + @tries.map { |tries| total += tries.last.period }
    paced = Vivant::Timeline.paced(@barcodes.size, head: 5, tail: 3, slow: 1.0, blur: 4.0, ramp: 0.75, lead_in: 1.0, hold: 3.0)
    # A barcode with more to read gets more time.
    @timeline = paced.weighted { |step| UNIT * units(step) }
  end

  private def units(step : Int32) : Int32
    @tries[step].sum { |attempt| attempt.read(@barcodes[step].size) + PAUSE }
  end

  def draw(frame : Vivant::Frame) : Vivant::Canvas
    barcode, tries = @barcodes[frame.step], @tries[frame.step]
    started = frame.position > 0
    progress = @timeline.durations[frame.step] < TOO_FAST ? 1.0 : frame.progress

    # Which try the step has got to, and how many units into it.
    at = progress * units(frame.step)
    index = 0
    while index < tries.size - 1 && at >= tries[index].read(barcode.size) + PAUSE
      at -= tries[index].read(barcode.size) + PAUSE
      index += 1
    end
    attempt = tries[index]
    read = attempt.read(barcode.size)
    cursor = started ? Math.min(at.to_i, read - 1) : -1
    clash = attempt.clash.try { |found| found if cursor == found[1] }
    fits = started && attempt.works? && at >= read

    found = started ? frame.step + (fits ? 1 : 0) : 0
    finished = found == @barcodes.size && frame.progress >= 1.0

    canvas = Vivant::Canvas.new(WIDTH, HEIGHT, background: BACKGROUND)
    canvas.text(LEFT, 46, @title, size: 22, fill: TEXT, weight: "bold")
    canvas.text(RIGHT, 46, "barcode #{started ? frame.step + 1 : 0} / #{@barcodes.size}", size: 14, fill: MUTED, anchor: "end")
    draw_tape(canvas, barcode, attempt, cursor, clash, fits)

    canvas.text(TAPE_X, 300, fits ? instructions(attempt.period) : "trying #{instructions(attempt.period)}",
      size: 20, fill: fits ? DONE : TEXT, weight: "bold")
    if clash
      canvas.text(TAPE_X, 326, "#{NAME[barcode[clash[1]]]} here, but that instruction can only be #{NAME[barcode[clash[0]]]}", size: 14, fill: CLASH)
    elsif fits
      canvas.text(TAPE_X, 326, "every legible colour is printed", size: 14, fill: DONE)
    end
    canvas.text(TAPE_X, 376, "instructions needed so far", size: 14, fill: MUTED)
    canvas.text(TAPE_X, 424, @totals[found], size: 44, fill: finished ? DONE : TEXT, weight: "bold")
    canvas
  end

  private def draw_tape(canvas, barcode : Barcode, attempt : Attempt, cursor : Int32, clash : {Int32, Int32}?, fits : Bool)
    period = attempt.period
    # What each instruction has been narrowed to by the positions read so far.
    slots = Array.new(period, '?')
    barcode.first(cursor + 1).each_with_index do |colour, position|
      slots[position % period] = colour if colour != '?' && slots[position % period] == '?'
    end

    canvas.text(TAPE_X - 20, BARCODE_Y + 32, "barcode", size: 14, fill: MUTED, anchor: "end")
    canvas.text(TAPE_X - 20, PRINTER_Y + 32, "printer", size: 14, fill: MUTED, anchor: "end")
    if cursor >= 0 && !fits
      canvas.rect(TAPE_X + cursor * PITCH - 6, BARCODE_Y - 6, CELL + 12, PRINTER_Y - BARCODE_Y + CELL + 12, fill: TEXT, radius: 10, opacity: 0.1)
    end
    barcode.each_with_index do |colour, position|
      x = (TAPE_X + position * PITCH).to_f
      draw_cell(canvas, x, BARCODE_Y.to_f, CELL.to_f, colour)
      # The instructions themselves are bright, their copies dimmer.
      draw_cell(canvas, x, PRINTER_Y.to_f, CELL.to_f, slots[position % period], open: true, opacity: position < period ? nil : 0.5)
    end
    # A frame around the instructions and around each copy of them.
    (0...barcode.size).step(period) do |first|
      width = (Math.min(first + period, barcode.size) - first - 1) * PITCH + CELL
      original = first.zero?
      canvas.rect(TAPE_X + first * PITCH - 3, PRINTER_Y - 3, width + 6, CELL + 6, stroke: original && fits ? DONE : MUTED,
        stroke_width: original ? 2 : 1, radius: 11, opacity: original ? nil : 0.6)
    end
    return unless clash

    x = TAPE_X + clash[1] * PITCH
    [BARCODE_Y, PRINTER_Y].each do |y|
      canvas.rect(x - 2, y - 2, CELL + 4, CELL + 4, stroke: CLASH, stroke_width: 3, radius: 10)
    end
    canvas.text(x + CELL / 2, (BARCODE_Y + CELL + PRINTER_Y) / 2 + 8, "≠", size: 24, fill: CLASH, anchor: "middle", weight: "bold")
  end
end

# Part two: one giant barcode, and a step per number of instructions tried.
# The picture is the same as in part one, but the barcode is far too long to
# fit, so it scrolls past a fixed reading head until the printer row clashes
# with it. The bar underneath shows how far into the barcode that was.
class Giant
  CELL      =  36
  PITCH     =  40
  HEAD_X    = 400
  BARCODE_Y =  96
  PRINTER_Y = 164
  # Squares drawn on each side of the reading head.
  REACH =  11
  BAR_Y = 364
  BAR   =  22
  # Fractions of a step spent scrolling to where the reading stops.
  SCAN      =  0.6
  LAST_SCAN = 0.85

  @tries : Array(Attempt)
  getter timeline : Vivant::Timeline

  def initialize(@barcode : Barcode, @title : String)
    @tries = attempts(@barcode)
    paced = Vivant::Timeline.paced(@tries.size, head: 6, tail: 4, slow: 1.6, blur: 9.0, ramp: 0.75, lead_in: 1.0, hold: 4.0)
    # The one that works has the whole barcode to get through.
    @timeline = paced.weighted { |step| step == @tries.size - 1 ? 4.0 : 1.0 }
  end

  def answer : Int32
    @tries.last.period
  end

  def draw(frame : Vivant::Frame) : Vivant::Canvas
    attempt = @tries[frame.step]
    started = frame.position > 0
    progress = @timeline.durations[frame.step] < TOO_FAST ? 1.0 : frame.progress
    progress = 0.0 unless started

    scan = attempt.works? ? LAST_SCAN : SCAN
    last = attempt.read(@barcode.size) - 1
    # The position under the reading head.
    head = last * Vivant.ease(Vivant.phase(progress, 0.0, scan))
    arrived = started && progress >= scan
    clash = arrived ? attempt.clash : nil
    solved = arrived && attempt.works?

    canvas = Vivant::Canvas.new(WIDTH, HEIGHT, background: BACKGROUND)
    canvas.text(LEFT, 46, @title, size: 22, fill: TEXT, weight: "bold")
    canvas.text(RIGHT, 46, "one barcode of #{@barcode.size} colours", size: 14, fill: MUTED, anchor: "end")
    draw_tape(canvas, attempt, head, clash, solved)

    canvas.text(LEFT, 272, solved ? instructions(attempt.period) : "trying #{instructions(attempt.period)}",
      size: 20, fill: solved ? DONE : TEXT, weight: "bold")
    if clash
      canvas.text(LEFT, 298, "#{NAME[@barcode[clash[1]]]} here, but that instruction can only be #{NAME[@barcode[clash[0]]]}", size: 14, fill: CLASH)
    elsif solved
      canvas.text(LEFT, 298, "every legible colour is printed", size: 14, fill: DONE)
    end
    draw_bar(canvas, attempt, started ? head : -1.0, solved)
    canvas
  end

  private def draw_tape(canvas, attempt : Attempt, head : Float64, clash : {Int32, Int32}?, solved : Bool)
    period = attempt.period
    canvas.text(LEFT, BARCODE_Y - 12, "barcode", size: 14, fill: MUTED)
    canvas.text(LEFT, PRINTER_Y + CELL + 22, "printer", size: 14, fill: MUTED)
    unless solved
      canvas.rect(HEAD_X - CELL / 2 - 5, BARCODE_Y - 5, CELL + 10, PRINTER_Y - BARCODE_Y + CELL + 10, fill: TEXT, radius: 8, opacity: 0.1)
      canvas.text(HEAD_X, PRINTER_Y + CELL + 22, "position #{head.round.to_i}", size: 13, fill: MUTED, anchor: "middle")
    end

    ((head.floor.to_i - REACH)..(head.ceil.to_i + REACH)).each do |position|
      next unless position.in?(0...@barcode.size)
      x = HEAD_X - CELL / 2 + (position - head) * PITCH
      draw_cell(canvas, x, BARCODE_Y.to_f, CELL.to_f, @barcode[position])
      # The instructions themselves are bright, their copies dimmer.
      under_head = (position - head).abs < 0.5
      # An instruction can be anything until the reading head has passed a legible colour it has to print.
      slot = position % period
      printed = attempt.claimed_at[slot] <= head.round ? attempt.slots[slot] : '?'
      draw_cell(canvas, x, PRINTER_Y.to_f, CELL.to_f, printed, open: true,
        opacity: position < period || under_head ? nil : 0.5)
      # A mark where the instructions start over.
      if position > 0 && position % period == 0
        canvas.line(x - 2, PRINTER_Y - 5, x - 2, PRINTER_Y + CELL + 5, stroke: TEXT, stroke_width: 2, opacity: 0.7)
      end
    end
    return unless clash

    [BARCODE_Y, PRINTER_Y].each do |y|
      canvas.rect(HEAD_X - CELL / 2 - 2, y - 2, CELL + 4, CELL + 4, stroke: CLASH, stroke_width: 3, radius: 8)
    end
    canvas.text(HEAD_X, (BARCODE_Y + CELL + PRINTER_Y) / 2 + 7, "≠", size: 20, fill: CLASH, anchor: "middle", weight: "bold")
  end

  # How far into the barcode the reading has got, with a mark wherever the
  # instructions start over (when those are far enough apart to tell apart).
  private def draw_bar(canvas, attempt : Attempt, head : Float64, solved : Bool)
    width = RIGHT - LEFT
    scale = width / @barcode.size
    spaced = attempt.period * scale >= 4
    label = spaced ? "how far the printer got, marked where the instructions start over" : "how far the printer got"
    canvas.text(LEFT, BAR_Y - 12, label, size: 13, fill: MUTED)
    canvas.rect(LEFT, BAR_Y, width, BAR, fill: PANEL, radius: 4)
    canvas.rect(LEFT, BAR_Y, Math.max((head + 1) * scale, 3.0), BAR, fill: solved ? DONE : BAR_COLOR, radius: 4) if head >= 0
    if spaced
      attempt.period.step(to: @barcode.size - 1, by: attempt.period) do |position|
        x = LEFT + position * scale
        canvas.line(x, BAR_Y - 3, x, BAR_Y + BAR + 3, stroke: TEXT, stroke_width: 1.5, opacity: 0.6)
      end
    end
    canvas.text(LEFT, BAR_Y + BAR + 20, head >= 0 ? "read #{head.round.to_i + 1} of #{@barcode.size} colours" : "", size: 13, fill: MUTED)
  end
end

def render_singles(path : String, codes : Array(Barcode))
  scene = Singles.new(codes, "Day 4 · part one")
  Vivant.render(path, scene.timeline) { |frame| scene.draw(frame) }
  puts "wrote #{path} (#{codes.size} barcodes)"
end

def render_giant(path : String, codes : Array(Barcode))
  scene = Giant.new(codes.flatten, "Day 4 · part two")
  Vivant.render(path, scene.timeline) { |frame| scene.draw(frame) }
  puts "wrote #{path} (#{scene.answer} instructions)"
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
codes = barcodes(File.read(paths.first? || "input"))
which = parts.first? || "both"

render_singles("part1.gif", codes) unless which == "2"
render_giant("part2.gif", codes) unless which == "1"
