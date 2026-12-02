import sys
import math

part = sys.argv[1]

with open("input", "r") as f:
    counts = {}
    for _ in f:
        counts.setdefault(int(_), 0)
        counts[int(_)] += 1
    sorted_d = dict(
        sorted(counts.items(), key=lambda item: item[1], reverse=part == "1")
    )
    nums = list(sorted_d.keys())[:3]
    print(math.prod(nums))
