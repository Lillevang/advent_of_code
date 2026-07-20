require "collections"

lights = Collections::DenseGrid(UInt8).new(1000, 1000, 0u8)
bright = Collections::DenseGrid(Int32).new(1000, 1000, 0)

LINE = /(turn on|turn off|toggle) (\d+),(\d+) through (\d+),(\d+)/

File.each_line("input") do |line|
	next unless m = LINE.match(line)
	x1, y1, x2, y2 = m[2].to_i, m[3].to_i, m[4].to_i, m[5].to_i
	case m[1]
	when "turn on"
		lights.fill_rect(x1, y1, x2, y2, 1u8)
		bright.update_rect(x1, y1, x2, y2) { |v| v + 1 }
	when "turn off"
		lights.fill_rect(x1, y1, x2, y2, 0u8)
		bright.update_rect(x1, y1, x2, y2) { |v| v > 0 ? v - 1 : 0 }
	else
		lights.update_rect(x1, y1, x2, y2) { |v| v ^ 1u8 }
		bright.update_rect(x1, y1, x2, y2) { |v| v + 2 }
	end
end

puts lights.count { |v| v == 1u8 }
puts bright.sum
