import base64
import subprocess
import sys
import zlib

paths = sys.argv[1:]
diff = subprocess.run(["git", "diff", "--"] + paths, capture_output=True, check=True).stdout
if diff:
    data = base64.b64encode(zlib.compress(diff, 9)).decode()
    size = 3800
    chunks = [data[i:i + size] for i in range(0, len(data), size)]
    for n, chunk in enumerate(chunks):
        print(f"::notice title=gen {n + 1}/{len(chunks)}::{chunk}")
