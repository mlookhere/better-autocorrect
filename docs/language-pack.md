# M4c — Research language pack compiler

Issue #15. This stage creates a deterministic research asset format, not a production dictionary. No external corpus is bundled, no runtime behavior changes, and no redistribution approval is implied.

After acquisition, take an independently recorded SHA-256 of the selected normalized AOSP JSONL (the acquisition report currently pins original source bytes, not normalized output). Run:
```
python tools/compile_language_pack.py --input language-data-output/aosp-en-us.jsonl --source aosp-en-us --expected-sha256 <recorded-normalized-sha256> --output research-pack
```
The SHA verifies equality to the recorded normalized bytes, not source authenticity by itself; use only output generated from pinned originals. The compiler rechecks known flags, positive integer scores, source attributes, exact lowercase ASCII surface and key. It quarantines conflicting eligible/ineligible duplicate keys; chooses maximum ordinal only within a single source. It does not merge incomparable counts, infer spelling validity from frequencies, or lowercase names. The output is sorted ASCII TSV with a research-only version header and a separate audit JSON containing counts and hashes. The Swift parser rejects malformed, duplicate, unsorted, unsupported or oversized input. It never discovers or loads a pack automatically.

Bounds: 250k entries, 8 MiB asset, 32-letter ASCII words, score 1...255. Contractions, proper names, Unicode and dialect fusion intentionally remain separate. Test fixtures are authored, not third-party data. The compiler's output and input hashes do not establish legal clearance. Before production: add normalized-file hashes to acquisition, pin notices, confirm source terms, inspect exclusions, measure full-corpus memory/load/lookup with #13, add an explicit approved packaging path and independently validate candidate precision/recall. No live correction integration before gates.
