import json, os
import requests

TOKEN = os.environ["GH_TOKEN"]
HERE = os.path.dirname(os.path.abspath(__file__))
DONE = os.path.join(HERE, "starred.json")

S = requests.Session()
S.headers.update({
    "Authorization": f"Bearer {TOKEN}",
    "Accept": "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
})

try:
    with open(DONE) as f:
        done = json.load(f)
except FileNotFoundError:
    raise SystemExit("nothing to sync")

kept = []
for entry in done:
    r = S.get(f"https://api.github.com/user/starred/{entry['repo']}")
    if r.status_code == 404:
        print("dropped", entry["repo"])
    else:
        kept.append(entry)

with open(DONE, "w") as f:
    json.dump(kept, f, indent=2)

print(f"kept {len(kept)} of {len(done)}")
