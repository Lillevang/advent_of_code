input = File.read("./input").split("\n")

# Part one
DOUBLE = /([a-z])\1/
ILLEGAL = /ab|cd|pq|xy/

puts input.count { |w|
	w.count("aeiou") >= 3 && w.matches?(DOUBLE) && !w.matches?(ILLEGAL)
}

# Part two
PAIR_TWICE = /(..).*\1/
SANDWICH = /(.).\1/
puts input.count { |w| w.matches?(PAIR_TWICE) && w.matches?(SANDWICH) }
