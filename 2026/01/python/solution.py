import sys, math

part = sys.argv[1]

with open("input", "r") as f:
    counts = {}
    for _ in f:
        counts.setdefault(int(_), 0)
        counts[int(_)] += 1
    sorted_d = dict(
        sorted(counts.items(), key=lambda item: item[1], reverse=part == "1")
    )
    vals = list(sorted_d.keys())[:3]
    print(math.prod(vals))
