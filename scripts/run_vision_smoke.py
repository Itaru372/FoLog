import pathlib, subprocess, sys
root = pathlib.Path(__file__).resolve().parents[1]
source, build = map(pathlib.Path, sys.argv[1:3])
binary = build / 'vision_smoke'
libs = sorted(build.rglob('*.a'))
args = ['xcrun','clang++','-std=c++17','-fobjc-arc','-O2',
        '-I'+str(source/'include'),'-I'+str(source/'ggml/include'),'-I'+str(source/'tools/mtmd'),
        '-I'+str(root/'Native/LFMBridge'), str(root/'scripts/vision_smoke.mm'), str(root/'Native/LFMBridge/LFMNativeEngine.mm')]
for lib in libs: args.extend(['-Xlinker','-force_load','-Xlinker',str(lib)])
for framework in ['AppKit','Foundation','Metal','MetalKit','Accelerate']: args.extend(['-framework',framework])
args.extend(['-o',str(binary)])
subprocess.run(args,check=True)
modeldir = pathlib.Path(sys.argv[3])
subprocess.run([str(binary),str(modeldir/'LFM3-VL-2B-QAD-Q4_0.gguf'),str(modeldir/'mmproj-LFM3-VL-2B-F16.gguf')],check=True)
