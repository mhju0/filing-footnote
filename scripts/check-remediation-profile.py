"""Compare matching workloads and warm medians with the immutable audit."""
from pathlib import Path
import sys


def measurements(path):
    values = {}
    for line in Path(path).read_text().splitlines():
        fields = line.split()
        if len(fields) == 3 and fields[0].endswith(".sqlite"):
            size = int(fields[2])
        elif len(fields) == 4 and fields[0] in ("open", "pool", "company", "apple", "10-k",
                                              "9999999999999", "삼성", "0000000000001"):
            values[size, fields[0]] = int(fields[1]), float(fields[2])
    return values


baseline = measurements(".memory/audit/profile.log")
fresh = measurements(sys.argv[1])
for size in (19, 190, 214, 1900):
    for metric in ("open", "pool", "company", "apple", "10-k", "9999999999999", "삼성", "0000000000001"):
        count, before = baseline[size, metric]
        result, after = fresh[size, metric]
        if result != count:
            sys.exit(f"Result count changed for {size} {metric}")
        print(size, metric, before, after, f"{(before - after) / before:.1%}")
        if size >= 214 and metric not in ("open", "company") and after >= before:
            sys.exit(f"No measured improvement for {size} {metric}")
if fresh[211, "open"][0] != 211:
    sys.exit("December edition missing")
