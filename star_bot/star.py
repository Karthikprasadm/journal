import json, os, random, sys, time
import requests

TOKEN = os.environ["GH_TOKEN"]
HERE = os.path.dirname(os.path.abspath(__file__))
QUEUE = os.path.join(HERE, "..", "queue.json")
DONE = os.path.join(HERE, "starred.json")

S = requests.Session()
S.headers.update({
    "Authorization": f"Bearer {TOKEN}",
    "Accept": "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
})


def read(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except FileNotFoundError:
        return default


def write(path, data):
    with open(path, "w") as f:
        json.dump(data, f, indent=2)


def churn():
    done = read(DONE, [])
    old = [d for d in done if time.time() - d["at"] > 14 * 86400]
    if not old or random.random() > 0.16:
        return
    victim = random.choice(old)
    r = S.delete(f"https://api.github.com/user/starred/{victim['repo']}")
    if r.status_code in (204, 304):
        done.remove(victim)
        write(DONE, done)
        print("unstarred", victim["repo"])


def main():
    arg = sys.argv[1].strip() if len(sys.argv) > 1 else ""
    take = int(arg) if arg.isdigit() else random.randint(2, 4)

    queue = [r for r in read(QUEUE, []) if r and not r.startswith("#")]
    if not queue:
        print("queue empty")
        return

    churn()

    random.shuffle(queue)
    done = read(DONE, [])
    used_owners, deferred = set(), []
    starred, attempts = 0, 0

    while queue and starred < take and attempts < take * 6:
        repo = queue.pop(0)
        attempts += 1
        owner = repo.split("/")[0].lower()
        if owner in used_owners:
            deferred.append(repo)
            continue
        try:
            r = S.put(f"https://api.github.com/user/starred/{repo}")
        except requests.RequestException as e:
            print("net error", repo, e)
            deferred.append(repo)
            continue

        if r.status_code == 204:
            used_owners.add(owner)
            done.append({"repo": repo, "at": time.time()})
            starred += 1
            print("starred", repo)
            time.sleep(random.randint(60, 300))
        elif r.status_code == 304:
            print("already", repo)
        elif r.status_code == 404:
            print("missing", repo)
        elif r.status_code in (429, 403):
            print("rate limited, requeue", repo)
            deferred.append(repo)
            time.sleep(300)
        else:
            print(r.status_code, repo)
            deferred.append(repo)

    write(QUEUE, deferred + queue)
    write(DONE, done)


if __name__ == "__main__":
    main()
