# Renders part1.gif and/or part2.gif.
# Run with: shards install && crystal run visualize.cr [-- [1|2] [input_file]]
require "collections"
require "vivant"

COLORS = "roygbv"
FILL   = {
  'r' => "#e5484d", 'o' => "#f76b15", 'y' => "#ffc53d",
  'g' => "#30a46c", 'b' => "#3e63dd", 'v' => "#8e4ec6",
}

BACKGROUND = "#111318"
PANEL      = "#1c2027"
TEXT       = "#e6e8eb"
MUTED      = "#7b818a"
DONE       = "#3dd68c"

WIDTH  = 800
HEIGHT = 450
MARGIN =  40

# Track: the robot stays at ROBOT_X and the waypoints scroll underneath it.
CELL    =  40
PITCH   =  46
ROBOT_X = 220
TRACK_Y = 120
# Program tape: the current instruction stays in the middle.
TAPE_PITCH =  26
TAPE_Y     = 262
# Part two opens on the whole program as a grid, which is then rearranged.
# Seconds for: the instructions moving, a pause on the result, and the fade
# into the run.
INTRO        = [3.0, 1.0, 1.0]
GRID_COLUMNS =  60
GRID_Y       =  96
GRID_HEIGHT  = 216

# One instruction as carried out: the robot leaves waypoint number *from*
# (counted from the start of the track, so it is also the distance travelled so
# far) and moves *distance* waypoints to the next one of *color*.
record Move, color : Char, from : Int64, distance : Int32, remaining : Hash(Char, Int64)?

def distance(from : Char, to : Char) : Int32
  forward = (COLORS.index!(to) - COLORS.index!(from)) % COLORS.size
  forward.zero? ? COLORS.size : forward
end

def color_at(waypoint : Int64) : Char
  COLORS[waypoint % COLORS.size]
end

def instructions(input : String) : Array(Char)
  program = input.chars.reject(&.whitespace?)
  program.each do |char|
    raise "unknown color: #{char.inspect}" unless COLORS.includes?(char)
  end
  program
end

# Part one: the program as written.
def moves_in_order(program : Array(Char)) : Array(Move)
  position = 0_i64
  program.map do |color|
    step = distance(color_at(position), color)
    Move.new(color, position, step, nil).tap { position += step }
  end
end

# Part two: always the remaining instruction that moves the robot furthest.
def moves_greedy(program : Array(Char)) : Array(Move)
  remaining = Collections::Counter(Char).new(program)
  position = 0_i64
  Array.new(program.size) do
    here = color_at(position)
    color = remaining.keys.max_by { |candidate| distance(here, candidate) }
    step = distance(here, color)
    remaining.delete(color) if remaining.increment(color, -1).zero?
    Move.new(color, position, step, remaining.to_h).tap { position += step }
  end
end

def draw_track(canvas, move : Move, travelled : Float64, moving : Bool)
  target = move.from + move.distance
  first = Math.max((travelled - ROBOT_X / PITCH - 1).floor.to_i64, 0_i64)
  last = (travelled + (WIDTH - ROBOT_X) / PITCH + 1).ceil.to_i64
  (first..last).each do |waypoint|
    x = ROBOT_X + (waypoint - travelled) * PITCH - CELL / 2
    color = color_at(waypoint)
    canvas.rect(x, TRACK_Y, CELL, CELL, fill: FILL[color], radius: 8)
    canvas.text(x + CELL / 2, TRACK_Y + 27, color, size: 20, fill: BACKGROUND, anchor: "middle", weight: "bold")
    if moving && waypoint == target
      canvas.rect(x - 4, TRACK_Y - 4, CELL + 8, CELL + 8, stroke: TEXT, stroke_width: 2, radius: 11)
    end
  end
  # The robot: an arrow pointing down at its waypoint.
  canvas.polygon([{ROBOT_X - 10, TRACK_Y - 28}, {ROBOT_X + 10, TRACK_Y - 28}, {ROBOT_X, TRACK_Y - 10}], fill: TEXT)
end

def draw_tape(canvas, moves : Array(Move), cursor : Float64, label : String)
  centre = WIDTH / 2
  canvas.text(MARGIN, TAPE_Y - 40, label, size: 14, fill: MUTED)
  canvas.rect(centre - 15, TAPE_Y - 26, 30, 36, fill: PANEL, stroke: MUTED, radius: 6)
  reach = (centre / TAPE_PITCH).ceil.to_i
  current = cursor.round.to_i
  first = Math.max(current - reach, 0)
  last = Math.min(current + reach, moves.size - 1)
  (first..last).each do |index|
    move = moves[index]
    x = centre + (index - cursor) * TAPE_PITCH
    canvas.text(x, TAPE_Y, move.color, size: 22, fill: FILL[move.color], anchor: "middle",
      weight: "bold", opacity: index < current ? 0.35 : 1.0)
  end
end

def draw_remaining(canvas, remaining : Hash(Char, Int64))
  canvas.text(WIDTH - MARGIN, 344, "instructions left", size: 14, fill: MUTED, anchor: "end")
  COLORS.each_char_with_index do |color, index|
    x = WIDTH - MARGIN - (COLORS.size - index) * 62 + 6
    count = remaining.fetch(color, 0_i64)
    canvas.rect(x, 362, 56, 44, fill: PANEL, radius: 8)
    canvas.rect(x, 362, 6, 44, fill: FILL[color], radius: 3, opacity: count.zero? ? 0.3 : 1.0)
    canvas.text(x + 31, 391, count, size: 20, fill: count.zero? ? MUTED : TEXT, anchor: "middle")
  end
end

def draw_frame(frame : Vivant::Frame, moves : Array(Move), title : String, tape_label : String, start_counts : Hash(Char, Int64)?) : Vivant::Canvas
  move = moves[frame.step]
  # The robot travels during the first 60% of a step, then rests on the waypoint
  # while the tape advances to the next instruction.
  travel = Vivant.ease(Vivant.phase(frame.progress, 0.0, 0.6))
  travelled = move.from + move.distance * travel
  finished = frame.step == moves.size - 1 && frame.progress >= 1.0
  started = frame.position > 0

  canvas = Vivant::Canvas.new(WIDTH, HEIGHT, background: BACKGROUND)
  canvas.text(MARGIN, 52, title, size: 22, fill: TEXT, weight: "bold")
  shown_step = started ? frame.step + 1 : 0
  canvas.text(WIDTH - MARGIN, 52, "instruction #{shown_step} / #{moves.size}", size: 16, fill: MUTED, anchor: "end")

  draw_track(canvas, move, travelled, started && travel < 1.0)

  slide = Vivant.ease(Vivant.phase(frame.progress, 0.7, 1.0))
  cursor = Math.min(frame.step + slide, moves.size - 1.0)
  draw_tape(canvas, moves, cursor, tape_label)

  canvas.text(MARGIN, 344, "distance", size: 14, fill: MUTED)
  canvas.text(MARGIN, 400, travelled.round.to_i64, size: 48, fill: finished ? DONE : TEXT, weight: "bold")
  if started && !finished
    canvas.text(MARGIN + 150, 400, "+#{move.distance}", size: 22, fill: FILL[move.color], weight: "bold")
  end

  if start_counts
    # An instruction is used up as soon as the robot sets off.
    draw_remaining(canvas, started ? move.remaining || start_counts : start_counts)
  end
  canvas
end

# Where each instruction of the original program ends up in the rearranged
# one: the first r goes to the first r, the second to the second, and so on.
def rearranged_positions(program : Array(Char), moves : Array(Move)) : Array(Int32)
  slots = Hash(Char, Deque(Int32)).new { |hash, color| hash[color] = Deque(Int32).new }
  moves.each_with_index { |move, index| slots[move.color] << index }
  program.map { |color| slots[color].shift }
end

def draw_rearranging(shuffle : Float64, program : Array(Char), targets : Array(Int32), title : String, start_counts : Hash(Char, Int64)) : Vivant::Canvas
  canvas = Vivant::Canvas.new(WIDTH, HEIGHT, background: BACKGROUND)
  canvas.text(MARGIN, 52, title, size: 22, fill: TEXT, weight: "bold")
  canvas.text(WIDTH - MARGIN, 52, "#{program.size} instructions", size: 16, fill: MUTED, anchor: "end")

  rows = (program.size / GRID_COLUMNS).ceil.to_i
  pitch = Math.min(GRID_HEIGHT / rows, (WIDTH - 2 * MARGIN) / GRID_COLUMNS)
  cell = ->(index : Int32) { {MARGIN + (index % GRID_COLUMNS) * pitch, GRID_Y + (index // GRID_COLUMNS) * pitch} }
  program.each_with_index do |color, index|
    # Instructions set off one after another, in their new order.
    delay = 0.3 * targets[index] / program.size
    moved = Vivant.ease(Vivant.phase(shuffle, delay, delay + 0.7))
    from, to = cell.call(index), cell.call(targets[index])
    canvas.rect(Vivant.lerp(from[0], to[0], moved), Vivant.lerp(from[1], to[1], moved),
      pitch - 2, pitch - 2, fill: FILL[color], radius: 2)
  end

  canvas.text(MARGIN, 344, "program", size: 14, fill: MUTED)
  caption = shuffle <= 0 ? "as written" : (shuffle < 1 ? "rearranging" : "longest move first")
  canvas.text(MARGIN, 392, caption, size: 22, fill: TEXT, weight: "bold")
  draw_remaining(canvas, start_counts)
  canvas
end

def fade(canvas : Vivant::Canvas, amount : Float64) : Vivant::Canvas
  canvas.rect(0, 0, WIDTH, HEIGHT, fill: BACKGROUND, opacity: amount)
end

# Pass *program* (the instructions as written) to open with them being
# rearranged into the order of *moves*.
def render(path : String, moves : Array(Move), title : String, tape_label : String,
           start_counts : Hash(Char, Int64)? = nil, program : Array(Char)? = nil)
  run = Vivant::Timeline.paced(moves.size, head: 12, tail: 4, slow: 0.5, blur: 8.0, ramp: 0.85, lead_in: 1.0, hold: 3.0)
  if program && start_counts
    targets = rearranged_positions(program, moves)
    timeline = Vivant::Timeline.new(INTRO + run.durations, lead_in: 1.0, hold: 3.0)
    start = Vivant::Frame.new(0, 0, 0.0)
    Vivant.render(path, timeline) do |frame|
      case frame.step
      when 0, 1
        draw_rearranging(frame.step.zero? ? frame.progress : 1.0, program, targets, title, start_counts)
      when 2
        if frame.progress < 0.5
          fade(draw_rearranging(1.0, program, targets, title, start_counts), frame.progress * 2)
        else
          fade(draw_frame(start, moves, title, tape_label, start_counts), 2 - frame.progress * 2)
        end
      else
        draw_frame(Vivant::Frame.new(frame.index, frame.step - INTRO.size, frame.progress), moves, title, tape_label, start_counts)
      end
    end
  else
    Vivant.render(path, run) do |frame|
      draw_frame(frame, moves, title, tape_label, start_counts)
    end
  end
  total = moves.last.from + moves.last.distance
  puts "wrote #{path} (#{moves.size} instructions, distance #{total})"
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
program = instructions(File.read(paths.first? || "input"))
raise "the program is empty" if program.empty?
which = parts.first? || "both"

unless which == "2"
  render("part1.gif", moves_in_order(program), "Day 2 · part one", "program")
end
unless which == "1"
  render("part2.gif", moves_greedy(program), "Day 2 · part two", "rearranged program",
    Collections::Counter(Char).new(program).to_h, program)
end
