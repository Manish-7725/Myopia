import json
from graphify.detect import detect
from pathlib import Path
result = detect(Path('.'))
with open('graphify-out/.graphify_detect.json', 'w', encoding='utf-8') as f:
    f.write(json.dumps(result, ensure_ascii=False))

print(f"Corpus: {result.get('total_files', 0)} files · ~{result.get('total_words', 0)} words")
for k, v in result.get('files', {}).items():
    if len(v) > 0:
        print(f"  {k}: {len(v)} files")
