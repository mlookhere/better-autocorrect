# Live English frequency asset candidate (#115)

The explicit Tatoeba **Sentences (CC0)** export is a candidate source of actual unigram and bigram counts, not a spelling dictionary. Publisher documentation: https://tatoeba.org/en/downloads (CC0 export columns: sentence id, language, text, date last modified). Use only that export, never the general CC BY sentence dump; record the exact export URL, acquisition date and SHA256 before compilation. No actual snapshot has been acquired or approved in this slice. A caller-provided hash verifies input identity, not its license or provenance.

Compile an extracted, pinned English TSV locally:
```
python tools/compile_live_english.py /path/to/cc0.tsv --sha256 <verified-sha256> --output /new/output
python -m unittest discover -s tools -p test_compile_live_english.py
```

Counts exclude duplicate identical English sentences, non-English rows, unsupported tokens and pairs crossing punctuation or unsupported tokens. They are deterministic observed counts, not synthetic frequencies or converted wordfreq ranks. The output is bounded to 100,000 unigrams and 300,000 repeated bigrams; missing observations are not evidence of invalidity. Retain the manifest, source identity and license notice with any eventual asset. No sentence text or row identifiers are written to output. Counts may contain proper names, mistakes, or offensive words and do not establish validity or automatic suitability.

Next: acquire the exact CC0 snapshot, audit size/counts/coverage, pair with a separately redistribution-cleared lexical validity source, integrate the existing FrequencyPrior, BigramContext and UnifiedCandidateFacade via typed validated inputs (do not mislabel data as SymSpell/AOSP), and run the independent typo/clean/host gates. No expanded automatic decision is enabled by this compiler. This slice uses authored synthetic fixtures only; the actual source and iOS integration remain untested.
