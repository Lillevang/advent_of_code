# Renders part1.gif and/or part2.gif.
# Run with: shards install && crystal run visualize.cr [-- [1|2] [input_file]]
require "vivant"

BACKGROUND = "#111318"
PANEL      = "#1c2027"
TEXT       = "#e6e8eb"
MUTED      = "#7b818a"
DONE       = "#3dd68c"
# Tile colour by how often the number has been seen, rarest to most frequent.
SCALE = ["#2b3a67", "#2f5d9b", "#2a86a8", "#2fa58a", "#7cc35a", "#d8d13c", "#fff08a"]

WIDTH  = 800
HEIGHT = 450
MARGIN =  40

# The board: one tile per distinct number.
COLUMNS      =  30
TILE_PITCH   =  24
TILE_WIDTH   =  22
BOARD_Y      =  78
BOARD_HEIGHT = 246

# Seconds for the three closing scenes: sort the tiles, pick three, multiply.
FINALE = [2.5, 1.5, 1.5]

class Tally
  getter size : Int32
  # Distinct numbers, ascending. A number's index here is its tile on the board.
  getter values : Array(Int64)
  getter numbers : Array(Int64)

  def initialize(@numbers : Array(Int64))
    @size = numbers.size
    @occurrences = Hash(Int64, Array(Int32)).new { |hash, key| hash[key] = [] of Int32 }
    numbers.each_with_index { |number, index| @occurrences[number] << index }
    @values = @occurrences.keys.sort!
  end

  # How often *value* occurs among the first *upto* numbers. Answerable for any
  # point in the input, because the fast part of the animation skips steps.
  def count(value : Int64, upto : Int32 = size) : Int32
    seen = @occurrences[value]
    seen.bsearch_index { |index| index >= upto } || seen.size
  end

  def highest_count : Int32
    @occurrences.each_value.max_of(&.size)
  end

  # Same order as the solution: by count, ties broken by the smaller number.
  def ranked(most_frequent_first : Bool) : Array(Int64)
    @values.sort_by { |value| {most_frequent_first ? -count(value) : count(value), value} }
  end
end

class Scene
  @row_pitch : Float64
  @highest : Int32
  @ranked : Array(Int64)

  def initialize(@tally : Tally, @most_frequent_first : Bool, @title : String)
    @ranked = @tally.ranked(@most_frequent_first)
    raise "need at least three distinct numbers" if @ranked.size < 3
    @rank = {} of Int64 => Int32
    @ranked.each_with_index { |value, index| @rank[value] = index }
    rows = (@ranked.size / COLUMNS).ceil.to_i
    @row_pitch = Math.min(BOARD_HEIGHT / rows, 15.5)
    @highest = @tally.highest_count
  end

  def timeline : Vivant::Timeline
    counting = Vivant::Timeline.paced(@tally.size, head: 10, tail: 4, slow: 0.5, blur: 8.0, ramp: 0.85)
    Vivant::Timeline.new(counting.durations + FINALE, lead_in: 1.0, hold: 3.0)
  end

  def draw(frame : Vivant::Frame) : Vivant::Canvas
    # Steps 0...size read one number each; the three after that are the finale.
    scene = Math.max(frame.step - @tally.size, -1)
    started = frame.position > 0
    upto = scene >= 0 ? @tally.size : (started ? frame.step + 1 : 0)

    canvas = Vivant::Canvas.new(WIDTH, HEIGHT, background: BACKGROUND)
    canvas.text(MARGIN, 52, @title, size: 22, fill: TEXT, weight: "bold")
    canvas.text(WIDTH - MARGIN, 52, "number #{upto} / #{@tally.size}", size: 16, fill: MUTED, anchor: "end")

    sorting = scene < 0 ? 0.0 : (scene == 0 ? frame.progress : 1.0)
    draw_board(canvas, upto, sorting)

    case scene
    when -1
      draw_reading(canvas, frame) if started
      draw_legend(canvas)
    when 0
      order = @most_frequent_first ? "most frequent first" : "least frequent first"
      canvas.text(MARGIN, 400, "sorting by times seen, #{order}", size: 20, fill: MUTED)
    else
      draw_result(canvas, picking: scene == 1 ? frame.progress : 1.0, multiplying: scene == 2 ? frame.progress : 0.0)
    end
    canvas
  end

  private def slot(index : Int32) : {Float64, Float64}
    {MARGIN + (index % COLUMNS) * TILE_PITCH.to_f, BOARD_Y + (index // COLUMNS) * @row_pitch}
  end

  private def fill(count : Int32) : String
    SCALE[((count - 1) * (SCALE.size - 1) / Math.max(@highest - 1, 1)).round.to_i]
  end

  private def draw_board(canvas, upto : Int32, sorting : Float64)
    height = @row_pitch - 2
    @tally.values.each_with_index do |value, index|
      # While sorting, tiles set off one after another in their new order.
      delay = 0.3 * @rank[value] / @ranked.size
      moved = Vivant.ease(Vivant.phase(sorting, delay, delay + 0.7))
      from, to = slot(index), slot(@rank[value])
      x = Vivant.lerp(from[0], to[0], moved)
      y = Vivant.lerp(from[1], to[1], moved)

      count = @tally.count(value, upto)
      if count.zero?
        canvas.rect(x, y, TILE_WIDTH, height, fill: PANEL, radius: 2)
      else
        shade = fill(count)
        canvas.rect(x, y, TILE_WIDTH, height, fill: shade, radius: 2)
        dark_tile = SCALE.index!(shade) < 2
        canvas.text(x + TILE_WIDTH / 2, y + height / 2 + 3.2, value, size: 9, anchor: "middle",
          fill: dark_tile ? TEXT : BACKGROUND)
      end
    end
  end

  # The number being read: named below the board, and ringed on it. The ring
  # starts wide and closes in on the tile so the eye can find it.
  private def draw_reading(canvas, frame : Vivant::Frame)
    value = @tally.numbers[frame.step]
    count = @tally.count(value, frame.step + 1)
    x, y = slot(@tally.values.bsearch_index { |candidate| candidate >= value }.not_nil!)
    gap = 2 + 12 * (1 - Vivant.ease(Vivant.phase(frame.progress, 0.0, 0.5)))
    canvas.rect(x - gap, y - gap, TILE_WIDTH + 2 * gap, @row_pitch - 2 + 2 * gap,
      stroke: TEXT, stroke_width: 2, radius: 3 + gap / 2)

    canvas.text(MARGIN, 352, "reading", size: 14, fill: MUTED)
    canvas.text(MARGIN, 404, value, size: 48, fill: TEXT, weight: "bold")
    seen = count == 1 ? "seen once" : "seen #{count} times"
    canvas.text(MARGIN + 30 * value.to_s.size + 22, 404, seen, size: 20, weight: "bold",
      fill: SCALE.index!(fill(count)) < 2 ? MUTED : fill(count))
  end

  private def draw_legend(canvas)
    canvas.text(WIDTH - MARGIN, 352, "times seen", size: 14, fill: MUTED, anchor: "end")
    (1..@highest).each do |count|
      x = WIDTH - MARGIN - (@highest - count + 1) * 34 + 4
      canvas.rect(x, 372, 30, 34, fill: fill(count), radius: 4)
      canvas.text(x + 15, 395, count, size: 16, fill: SCALE.index!(fill(count)) < 2 ? TEXT : BACKGROUND,
        anchor: "middle", weight: "bold")
    end
  end

  # The first three tiles after sorting, lifted out as cards and multiplied.
  private def draw_result(canvas, picking : Float64, multiplying : Float64)
    chosen = @ranked.first(3)
    done = multiplying >= 1.0
    chosen.each_with_index do |value, index|
      shown = Vivant.phase(picking, index * 0.25, index * 0.25 + 0.3)
      next if shown.zero?
      x, y = slot(index)
      canvas.rect(x - 1, y - 1, TILE_WIDTH + 2, @row_pitch, stroke: TEXT, stroke_width: 2, radius: 3, opacity: shown)

      card = MARGIN + index * 124
      count = @tally.count(value)
      canvas.rect(card, 346, 96, 66, fill: PANEL, radius: 8, opacity: shown)
      canvas.rect(card, 346, 96, 5, fill: fill(count), radius: 2, opacity: shown)
      canvas.text(card + 48, 384, value, size: 26, fill: TEXT, anchor: "middle", weight: "bold", opacity: shown)
      canvas.text(card + 48, 403, count == 1 ? "seen once" : "seen #{count} times", size: 11, fill: MUTED, anchor: "middle", opacity: shown)
    end

    2.times do |index|
      canvas.text(MARGIN + index * 124 + 110, 388, "×", size: 24, fill: MUTED, anchor: "middle",
        opacity: Vivant.phase(multiplying, index * 0.15, index * 0.15 + 0.2))
    end
    product = Vivant.phase(multiplying, 0.4, 0.7)
    canvas.text(MARGIN + 376, 390, "= #{chosen.product}", size: 34, fill: done ? DONE : TEXT, weight: "bold", opacity: product)
  end
end

def render(path : String, tally : Tally, most_frequent_first : Bool, title : String)
  scene = Scene.new(tally, most_frequent_first, title)
  Vivant.render(path, scene.timeline) { |frame| scene.draw(frame) }
  puts "wrote #{path} (#{tally.size} numbers, product #{tally.ranked(most_frequent_first).first(3).product})"
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
numbers = File.read_lines(paths.first? || "input").map(&.strip).reject(&.empty?).map(&.to_i64)
raise "the input is empty" if numbers.empty?
tally = Tally.new(numbers)
which = parts.first? || "both"

render("part1.gif", tally, true, "Day 1 · part one") unless which == "2"
render("part2.gif", tally, false, "Day 1 · part two") unless which == "1"
