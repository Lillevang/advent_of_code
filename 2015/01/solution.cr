input = File.read("input")

# Part 1
puts input.count("(") - input.count(")")

# Part 2
floor = 0

input.each_char.with_index do |c, i|
	case c
	when '('
		floor += 1
	when ')'
		floor -= 1
	end

	if floor < 0
		puts i + 1
		break
	end
end
