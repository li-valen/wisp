"""Prints the median and 95th percentile of each stage that bench.sh measured, in milliseconds after the keys were let go."""
import json, math, statistics, sys

mode, samples, script = sys.argv[1:4]
STAGES = ["transcript ready", "pictures encoded", "handed over", "request received", "first text", "first words to voice", "first sound"]

def percentile(values, share):
    """The smallest value that at least this share of the values does not exceed."""
    return sorted(values)[max(0, math.ceil(share * len(values)) - 1)]

with open(script) as f: delay = json.load(f)["delay_ms"]
with open(samples) as f: rows = [json.loads(line) for line in f]
if mode == "later": rows = [row for row in rows if row["sample"] > 0]

print(f"{len(rows)} questions, fixed model delay {delay} ms\n{'':34}{'median':>8}{'p95':>8}")
def show(name, values): print(f"{name:34}{statistics.median(values):8.0f}{percentile(values, 0.95):8.0f}")
for stage in STAGES: show(stage, [row[stage] for row in rows])
seen = [row for row in rows if "first ink" in row]
if seen: show(f"first ink, of {len(seen)} answers", [row["first ink"] for row in seen])
show("own: first text", [row["first text"] - delay for row in rows])
show("own: first words to voice", [row["first words to voice"] - delay for row in rows])
show("own: first sound", [row["first sound"] - delay for row in rows])
if seen: show("own: first ink", [row["first ink"] - delay for row in seen])
print(f"{'asked early, of ' + str(len(rows)):34}{sum(row['early'] for row in rows):8.0f}")
show("bytes sent, KB", [row["bytes"] / 1024 for row in rows])
print(f"{'work on the key press':34}{statistics.median(r['press handler'] for r in rows):8.1f}{percentile([r['press handler'] for r in rows], 0.95):8.1f}")
