require "digest/md5"

input = File.read("./input").strip

def crack(secret : String, zeros : Int32, start = 1) : Int32
    bytes = zeros // 2
    nibble = zeros.odd?
    i = start
    loop do
    	digest = Digest::MD5.digest("#{secret}#{i}")
    	if digest[0, bytes].all?(&.zero?) && (!nibble || digest[bytes] < 0x10)
    		return i
    	end
    	i += 1
    end
end

p1 = crack(input, 5)
p2 = crack(input, 6, p1)
puts p1
puts p2
