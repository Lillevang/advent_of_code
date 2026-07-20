
def dims(line : String) : {Int32, Int32, Int32}
	l, w, h = line.split('x').map(&.to_i)
	{l, w, h}
end

def paper(l, w, h)
	sides = {l*w, w*h, h*l}
	2 * sides.sum + sides.min
end

def ribbon(l, w, h)
	perimeter = 2 * ({l, w, h}.sum - {l, w, h}.max)
	perimeter + l*w*h
end

lines = File.read_lines("input")
puts lines.sum { |line| paper(*dims(line)) }
puts lines.sum { |line| ribbon(*dims(line)) }
