"""Measure the local /api/chat stream. No downloads, remote hosts or prompt logging."""
import argparse
import http.client
import json
import statistics
import time

PROMPT = "In three sentences, explain why leaves change color in autumn."


def request(path, body=None):
    conn = http.client.HTTPConnection("127.0.0.1", 11434, timeout=180)
    try:
        conn.request("POST" if body else "GET", "/api/" + path,
                     json.dumps(body) if body else None, {"Content-Type": "application/json"})
        response = conn.getresponse()
        if response.status != 200:
            raise RuntimeError(f"Ollama HTTP {response.status}")
        for line in response:
            if line.strip():
                yield json.loads(line)
    finally:
        conn.close()


def measure(stream, clock=time.perf_counter):
    start = clock()
    first = None
    for chunk in stream:
        if "error" in chunk:
            raise RuntimeError("Ollama returned an error")
        if first is None and chunk.get("message", {}).get("content", "").strip():
            first = clock() - start
        if chunk.get("done"):
            if first is None:
                raise RuntimeError("Empty response")
            duration, tokens = chunk.get("eval_duration"), chunk.get("eval_count")
            load = chunk.get("load_duration")
            return dict(ttft_ms=round(first * 1000, 2), total_ms=round((clock() - start) * 1000, 2),
                        load_ms=round(load / 1e6, 2) if load is not None else None,
                        tokens_per_second=round(tokens * 1e9 / duration, 2) if duration and tokens else None)
    raise RuntimeError("Missing final chunk")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("model")
    args = parser.parse_args()
    if "cloud" in args.model.lower():
        parser.error("Use a local tag")
    installed = next(request("tags"))["models"]
    if not any(model.get("name") == args.model and not model.get("remote_host") for model in installed):
        parser.error("Choose an already installed local tag")
    body = dict(model=args.model, stream=True, think=False, keep_alive="24h",
                options=dict(num_ctx=1024, num_predict=192, num_batch=1024, temperature=0.4),
                messages=[dict(role="user", content=PROMPT)])
    runs = []
    for i in range(6):
        runs.append(measure(request("chat", body)))
        print(i + 1, json.dumps(runs[-1]))
    print("subsequent median", {k: statistics.median(r[k] for r in runs[1:])
                                for k in runs[0] if all(r[k] is not None for r in runs[1:])})


if __name__ == "__main__":
    main()
