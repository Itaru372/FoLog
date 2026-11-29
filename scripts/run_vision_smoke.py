import argparse
import json
import os
import pathlib
import statistics
import subprocess


def outputs(runs):
    return [[(s["fixture"], s["tokens"], s["raw"], s["parsed"]) for s in r["samples"]] for r in runs]


def summarize(values):
    return {"median": statistics.median(values), "min": min(values), "max": max(values)}


def main():
    parser = argparse.ArgumentParser(description="Benchmark the production FoLog GGUF engine on macOS")
    parser.add_argument("source", type=pathlib.Path, help="pinned llama.cpp checkout")
    parser.add_argument("build", type=pathlib.Path, help="macOS Release build of mtmd and its static dependencies")
    parser.add_argument("modeldir", type=pathlib.Path, help="directory of verified 2B GGUF weights")
    parser.add_argument("--runs", type=int, default=5, help="fresh processes, each classifying the same five fixtures")
    parser.add_argument("--compare", type=pathlib.Path, help="baseline JSON; fail if any token or output differs")
    options = parser.parse_args()
    if options.runs < 2:
        parser.error("--runs must be at least 2")

    root = pathlib.Path(__file__).resolve().parents[1]
    expected = (root / "Native/llama-revision.txt").read_text().strip()
    actual = subprocess.check_output(["git", "-C", options.source, "rev-parse", "HEAD"], text=True).strip()
    if expected != actual:
        parser.error(f"expected llama.cpp {expected}, got {actual}")
    binary = options.build / "vision_smoke"
    libs = sorted(options.build.rglob("*.a"))
    if not libs:
        parser.error("no static libraries found in build directory")
    includes = [options.source / p for p in ("include", "ggml/include", "tools/mtmd")] + [root / "Native/LFMBridge"]
    args = ["xcrun", "clang++", "-std=c++17", "-fobjc-arc", "-O2", "-DFOLOG_VISION_BENCHMARK"]
    args += [f"-I{path}" for path in includes]
    args += [root / "scripts/vision_smoke.mm", root / "Native/LFMBridge/LFMNativeEngine.mm"]
    for lib in libs:
        args += ["-Xlinker", "-force_load", "-Xlinker", lib]
    for framework in ("Foundation", "Metal", "MetalKit", "Accelerate"):
        args += ["-framework", framework]
    subprocess.run(args + ["-o", binary], check=True)
    weights = [options.modeldir / f for f in ("LFM3-VL-2B-QAD-Q4_0.gguf", "mmproj-LFM3-VL-2B-F16.gguf")]
    env = {k: v for k, v in os.environ.items() if k != "FOLOG_DIAGNOSTICS"}
    runs = [json.loads(subprocess.check_output([binary, *weights], env=env)) for _ in range(options.runs)]
    report = {
        "runs": runs,
        "load_seconds": summarize([r["load_seconds"] for r in runs]),
        "first_seconds": summarize([r["samples"][0]["seconds"] for r in runs]),
        "steady_seconds": summarize([s["seconds"] for r in runs for s in r["samples"][1:]]),
    }
    if options.compare:
        baseline = outputs(json.loads(options.compare.read_text())["runs"])
        report["outputs_identical"] = outputs(runs) == baseline
    print(json.dumps(report, indent=2))
    return 1 if report.get("outputs_identical") is False else 0


if __name__ == "__main__":
    raise SystemExit(main())
