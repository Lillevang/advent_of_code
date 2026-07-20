DELTAS = {
  '<' => {-1,  0},
  '>' => { 1,  0},
  'v' => { 0, -1},
  '^' => { 0,  1},
}

def houses(moves : String, santas : Int32) : Int32
  pos  = Array.new(santas, {0, 0})
  seen = Set{ {0, 0} }
  moves.chars.each_with_index do |move, i|
    dx, dy = DELTAS[move]
    x, y = pos[i % santas]
    pos[i % santas] = {x + dx, y + dy}
    seen << pos[i % santas]
  end
  seen.size
end

input = File.read("input").chomp
puts houses(input, 1)
puts houses(input, 2)
