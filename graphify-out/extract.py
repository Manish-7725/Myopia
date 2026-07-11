import sys, json
from pathlib import Path
from graphify.extract import collect_files, extract
from graphify.cache import check_semantic_cache, save_semantic_cache

try:
    from graphify.llm import extract_corpus_parallel
except ImportError:
    print("Warning: extract_corpus_parallel not found. Please install graphifyy[gemini].")
    extract_corpus_parallel = None

detect = json.loads(Path('graphify-out/.graphify_detect.json').read_text(encoding='utf-8-sig'))

# Part A - AST
code_files = []
for f in detect.get('files', {}).get('code', []):
    code_files.extend(collect_files(Path(f)) if Path(f).is_dir() else [Path(f)])

if code_files:
    result = extract(code_files, cache_root=Path('.'))
    Path('graphify-out/.graphify_ast.json').write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding='utf-8')
    print(f'AST: {len(result["nodes"])} nodes, {len(result["edges"])} edges')
else:
    Path('graphify-out/.graphify_ast.json').write_text(json.dumps({'nodes':[],'edges':[],'input_tokens':0,'output_tokens':0}, ensure_ascii=False), encoding='utf-8')
    print('No code files - skipping AST extraction')

# Part B - Semantic
all_files = [f for cat in ('document', 'paper', 'image') for f in detect.get('files', {}).get(cat, [])]

cached_nodes, cached_edges, cached_hyperedges, uncached = check_semantic_cache(all_files, root='.')
if uncached:
    print(f'Semantic: extracting {len(uncached)} files with Gemini...')
    if extract_corpus_parallel:
        new_result = extract_corpus_parallel(uncached, backend="gemini", root='.')
        save_semantic_cache(new_result.get('nodes', []), new_result.get('edges', []), new_result.get('hyperedges', []), root='.')
        all_nodes = cached_nodes + new_result.get('nodes', [])
        all_edges = cached_edges + new_result.get('edges', [])
        all_hyperedges = cached_hyperedges + new_result.get('hyperedges', [])
        seen = set()
        deduped = []
        for n in all_nodes:
            if n['id'] not in seen:
                seen.add(n['id'])
                deduped.append(n)
        merged = {
            'nodes': deduped,
            'edges': all_edges,
            'hyperedges': all_hyperedges,
            'input_tokens': new_result.get('input_tokens', 0),
            'output_tokens': new_result.get('output_tokens', 0),
        }
    else:
        print("Semantic extraction failed: extract_corpus_parallel missing.")
        merged = {'nodes': cached_nodes, 'edges': cached_edges, 'hyperedges': cached_hyperedges, 'input_tokens': 0, 'output_tokens': 0}
else:
    merged = {
        'nodes': cached_nodes,
        'edges': cached_edges,
        'hyperedges': cached_hyperedges,
        'input_tokens': 0,
        'output_tokens': 0,
    }

Path('graphify-out/.graphify_semantic.json').write_text(json.dumps(merged, indent=2, ensure_ascii=False), encoding='utf-8')
print(f'Semantic extraction complete: {len(merged["nodes"])} nodes, {len(merged["edges"])} edges')

# Part C - Merge
ast = json.loads(Path('graphify-out/.graphify_ast.json').read_text(encoding="utf-8"))
sem = json.loads(Path('graphify-out/.graphify_semantic.json').read_text(encoding="utf-8"))

seen = {n['id'] for n in ast.get('nodes', [])}
merged_nodes = list(ast.get('nodes', []))
for n in sem.get('nodes', []):
    if n['id'] not in seen:
        merged_nodes.append(n)
        seen.add(n['id'])

merged_edges = ast.get('edges', []) + sem.get('edges', [])
merged_hyperedges = sem.get('hyperedges', [])
merged = {
    'nodes': merged_nodes,
    'edges': merged_edges,
    'hyperedges': merged_hyperedges,
    'input_tokens': sem.get('input_tokens', 0),
    'output_tokens': sem.get('output_tokens', 0),
}
Path('graphify-out/.graphify_extract.json').write_text(json.dumps(merged, indent=2, ensure_ascii=False), encoding="utf-8")
total = len(merged_nodes)
edges = len(merged_edges)
print(f'Merged: {total} nodes, {edges} edges ({len(ast.get("nodes",[]))} AST + {len(sem.get("nodes",[]))} semantic)')
