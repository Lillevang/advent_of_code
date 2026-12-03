# Renders part1.gif and/or part2.gif.
# Run with: shards install && crystal run visualize.cr [-- [1|2] [input_file]]
# Only the first map of a multi-map example file is drawn.
require "collections"
require "vivant"

BACKGROUND = "#111318"
PANEL      = "#1c2027"
GROUND     = "#161a20"
TEXT       = "#e6e8eb"
MUTED      = "#7b818a"
DONE       = "#3dd68c"
TREE       = "#3f8f5f"
ALIGNED    = "#ffc53d"
ROTATED    = "#5eb0ef"

WIDTH  = 800
HEIGHT = 450

# The whole map on the left, a close-up of the square being found on the right.
MAP_X    =  25
MAP_Y    =  25
MAP_SIZE = 400
PANEL_X  = 456
RIGHT    = 775
LENS_Y   =  92
LENS     = 216
# The close-up never zooms in further than this many cells across.
CLOSEST = 14.0
# How many of the latest squares stay bright before fading into the rest.
TRAIL = 10
# Steps shorter than this many seconds are drawn finished rather than mid-sweep.
TOO_FAST = 0.25

alias Forest = Collections::DenseGrid(Bool)
alias Point = {Float64, Float64}

# A square as the solution finds it: the edge from the first corner to the
# second, turned a quarter turn, lands on the other two.
record Square, corners : Array({Int32, Int32}), down : Int32, right : Int32 do
  def aligned? : Bool
    down == 0
  end

  def color : String
    aligned? ? ALIGNED : ROTATED
  end

  def side : Float64
    Math.hypot(down, right)
  end

  # Corner positions in map units, at the centre of each cell.
  def points : Array(Point)
    corners.map { |(row, col)| {col + 0.5, row + 0.5} }
  end
end

# A square region of the map, in cells.
record Window, x : Float64, y : Float64, size : Float64 do
  # Centred on *square* with some room around it, but kept on a map of
  # *cols* by *rows* cells where it fits.
  def self.around(square : Square, cols : Int32, rows : Int32) : Window
    xs, ys = square.points.map(&.[0]), square.points.map(&.[1])
    size = Math.max({xs.max - xs.min, ys.max - ys.min}.max * 1.35, CLOSEST)
    x, y = (xs.min + xs.max - size) / 2, (ys.min + ys.max - size) / 2
    x = x.clamp(0.0, cols - size) if size <= cols
    y = y.clamp(0.0, rows - size) if size <= rows
    new(x, y, size)
  end

  def toward(other : Window, t : Float64) : Window
    Window.new(Vivant.lerp(x, other.x, t), Vivant.lerp(y, other.y, t), Vivant.lerp(size, other.size, t))
  end

  def includes?(point : Point, margin : Float64 = 1.0) : Bool
    point[0].in?(x - margin..x + size + margin) && point[1].in?(y - margin..y + size + margin)
  end

  def view : {Float64, Float64, Float64, Float64}
    {x, y, size, size}
  end
end

def forest(input : String) : Forest
  rows = input.lines.map(&.strip).skip_while(&.empty?).take_while { |line| !line.empty? }
  raise "the map is empty" if rows.empty?
  forest = Forest.new(rows.size, rows.max_of(&.size), false)
  rows.each_with_index do |line, row|
    line.each_char_with_index { |char, col| forest[row, col] = true if char == '#' }
  end
  forest
end

def tree?(forest : Forest, row : Int32, col : Int32) : Bool
  row.in?(0...forest.rows) && col.in?(0...forest.cols) && forest[row, col]
end

def trees(forest : Forest) : Array({Int32, Int32})
  found = [] of {Int32, Int32}
  forest.each_with_coords { |tree, row, col| found << {row, col} if tree }
  found
end

# Every square once, in the order the solution comes across them. The solution
# meets a rotated square from each of its four edges; here it is kept only for
# the edge that starts at its first corner in reading order.
def squares(forest : Forest, any_rotation : Bool) : Array(Square)
  all = trees(forest)
  found = [] of Square
  all.each do |(row, col)|
    all.each do |(other_row, other_col)|
      down, right = other_row - row, other_col - col
      next if down == 0 && right == 0
      next unless any_rotation || down == 0
      corners = [{row, col}, {other_row, other_col}, {other_row + right, other_col - down}, {row + right, col - down}]
      next unless corners.all? { |(r, c)| tree?(forest, r, c) } && corners.min == corners.first
      found << Square.new(corners, down, right)
    end
  end
  found
end

class Scene
  @trees : Array(Point)
  @windows : Array(Window)
  @aligned_so_far : Array(Int32)
  @settled_opacity : Float64
  getter timeline : Vivant::Timeline

  def initialize(@forest : Forest, @squares : Array(Square), @any_rotation : Bool, @title : String)
    raise "no squares to draw" if @squares.empty?
    @trees = trees(@forest).map { |(row, col)| {col + 0.5, row + 0.5} }
    @windows = @squares.map { |square| Window.around(square, @forest.cols, @forest.rows) }
    aligned = 0
    @aligned_so_far = [0] + @squares.map { |square| aligned += square.aligned? ? 1 : 0 }
    # The more squares there are, the fainter each one has to be.
    @settled_opacity = (60.0 / @squares.size).clamp(0.08, 0.5)
    @timeline = Vivant::Timeline.paced(@squares.size, head: 6, tail: 3, slow: 1.2, blur: 9.0, ramp: 0.75, lead_in: 1.0, hold: 3.0)
  end

  def draw(frame : Vivant::Frame) : Vivant::Canvas
    started = frame.position > 0
    # Too fast to follow: skip the sweep and show each square as found.
    progress = @timeline.durations[frame.step] < TOO_FAST ? 1.0 : frame.progress
    found = started ? frame.step + (progress >= 0.65 ? 1 : 0) : 0
    finished = found == @squares.size && frame.progress >= 1.0
    current = started && !finished ? @squares[frame.step] : nil

    previous = @windows[Math.max(frame.step - 1, 0)]
    window = previous.toward(@windows[frame.step], Vivant.ease(Vivant.phase(progress, 0.0, 0.2)))

    canvas = Vivant::Canvas.new(WIDTH, HEIGHT, background: BACKGROUND)
    whole = Window.new(0.0, 0.0, Math.max(@forest.rows, @forest.cols).to_f)
    canvas.viewport(MAP_X, MAP_Y, MAP_SIZE, MAP_SIZE, view: {0, 0, @forest.cols, @forest.rows}) do
      draw_forest(canvas, whole, MAP_SIZE, frame.step, current, progress)
      pixel = whole.size / MAP_SIZE
      canvas.rect(window.x, window.y, window.size, window.size, stroke: MUTED, stroke_width: pixel, opacity: 0.7)
    end

    canvas.text(PANEL_X, 52, @title, size: 22, fill: TEXT, weight: "bold")
    canvas.text(PANEL_X, 76, "square #{started ? frame.step + 1 : 0} / #{@squares.size}", size: 14, fill: MUTED)
    canvas.viewport(PANEL_X, LENS_Y, LENS, LENS, view: window.view) do
      draw_forest(canvas, window, LENS, frame.step, current, progress)
    end
    canvas.rect(PANEL_X, LENS_Y, LENS, LENS, stroke: MUTED, stroke_width: 1)
    draw_edge(canvas, current) if current

    canvas.text(PANEL_X, 344, "squares found", size: 14, fill: MUTED)
    canvas.text(PANEL_X, 400, found, size: 48, fill: finished ? DONE : TEXT, weight: "bold")
    draw_breakdown(canvas, found) if @any_rotation
    canvas
  end

  # The map as seen through *window*, drawn *size* pixels across. Everything is
  # in cells; *pixel* is one screen pixel in those units.
  private def draw_forest(canvas, window : Window, size : Int32, step : Int32, current : Square?, progress : Float64)
    pixel = window.size / size
    canvas.rect(0, 0, @forest.cols, @forest.rows, fill: GROUND)

    settled = current ? step : @squares.size
    @squares.first(settled).each_with_index do |square, index|
      age = settled - index
      opacity = current.nil? || age > TRAIL ? @settled_opacity : Vivant.lerp(0.9, @settled_opacity, age / TRAIL)
      canvas.polygon(square.points, stroke: square.color, stroke_width: pixel, opacity: opacity)
    end

    radius = Math.max(0.38, 1.3 * pixel)
    @trees.each do |tree|
      canvas.circle(tree[0], tree[1], radius, fill: TREE) if window.includes?(tree)
    end

    draw_current(canvas, current, progress, pixel) if current
  end

  # One square being found: the edge between two trees is drawn, swept a
  # quarter turn sideways, and lands on the two trees that complete the square.
  private def draw_current(canvas, square : Square, progress : Float64, pixel : Float64)
    first, second, third, fourth = square.points
    grown = Vivant.ease(Vivant.phase(progress, 0.0, 0.25))
    swept = Vivant.ease(Vivant.phase(progress, 0.25, 0.65))
    landed = Vivant.phase(progress, 0.65, 0.9)
    between = ->(a : Point, b : Point, t : Float64) { {Vivant.lerp(a[0], b[0], t), Vivant.lerp(a[1], b[1], t)} }

    if progress >= 0.65
      canvas.polygon(square.points, fill: square.color, opacity: 0.22)
      canvas.polygon(square.points, stroke: TEXT, stroke_width: 2 * pixel)
    else
      tip = between.call(first, second, grown)
      far_first, far_tip = between.call(first, fourth, swept), between.call(tip, third, swept)
      canvas.polygon([first, tip, far_tip, far_first], fill: square.color, opacity: 0.22) if swept > 0
      canvas.line(first[0], first[1], tip[0], tip[1], stroke: TEXT, stroke_width: 2 * pixel)
      canvas.line(far_first[0], far_first[1], far_tip[0], far_tip[1], stroke: square.color, stroke_width: 2 * pixel) if swept > 0
    end

    dot = Math.max(0.5, 3 * pixel)
    [first, second].each { |corner| canvas.circle(corner[0], corner[1], dot, fill: TEXT) }
    return if progress < 0.65
    [third, fourth].each do |corner|
      canvas.circle(corner[0], corner[1], dot, fill: TEXT)
      # A ring closing in on each tree the sweep landed on.
      ring = dot + 8 * pixel * (1 - Vivant.ease(landed))
      canvas.circle(corner[0], corner[1], ring, stroke: square.color, stroke_width: 1.5 * pixel) if landed < 1
    end
  end

  # The edge the square is found from, as steps across and down the map.
  private def draw_edge(canvas, square : Square)
    x = PANEL_X + LENS + 16
    canvas.text(x, LENS_Y + 14, "edge", size: 13, fill: MUTED)
    canvas.text(x, LENS_Y + 40, "→ #{square.right}", size: 17, fill: TEXT, weight: "bold")
    canvas.text(x, LENS_Y + 64, "↓ #{square.down}", size: 17, fill: TEXT, weight: "bold")
    canvas.text(x, LENS_Y + 100, "side", size: 13, fill: MUTED)
    side = square.aligned? ? square.right.to_s : square.side.round(1).to_s
    canvas.text(x, LENS_Y + 126, side, size: 17, fill: square.color, weight: "bold")
  end

  private def draw_breakdown(canvas, found : Int32)
    aligned = @aligned_so_far[found]
    [{"aligned", aligned, ALIGNED}, {"rotated", found - aligned, ROTATED}].each_with_index do |(label, count, color), index|
      x = RIGHT - (2 - index) * 84 + 6
      canvas.rect(x, 356, 78, 50, fill: PANEL, radius: 8)
      canvas.rect(x, 356, 6, 50, fill: color, radius: 3)
      canvas.text(x + 42, 380, count, size: 19, fill: TEXT, anchor: "middle", weight: "bold")
      canvas.text(x + 42, 397, label, size: 11, fill: MUTED, anchor: "middle")
    end
  end
end

def render(path : String, forest : Forest, any_rotation : Bool, title : String)
  found = squares(forest, any_rotation)
  scene = Scene.new(forest, found, any_rotation, title)
  Vivant.render(path, scene.timeline) { |frame| scene.draw(frame) }
  puts "wrote #{path} (#{found.size} squares)"
end

parts, paths = ARGV.partition { |arg| arg == "1" || arg == "2" }
forest = forest(File.read(paths.first? || "input"))
which = parts.first? || "both"

render("part1.gif", forest, false, "Day 3 · part one") unless which == "2"
render("part2.gif", forest, true, "Day 3 · part two") unless which == "1"
