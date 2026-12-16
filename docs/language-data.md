# Language data research and acquisition (M4a)

Research, not a shipping license approval. Actual corpus bytes are fetched by the explicit build command, not checked into the repository. CI publishes only audit counts and upstream notices, not corpus files. Pinned source Git blob identities reject unexpected updates; Gitiles main URLs may move, so a later pin mismatch requires deliberate review. Notices are captured and hashed, but Gitiles NOTICE is mutable until pinned to a commit. No app changes.

## Initial acquisition
Run `python tools/language_data.py --output language-data-output` in a fresh output directory on a connected machine. Nine artifacts: AOSP en_US and en combined wordlists, SymSpell unigram and bigram counts, CMU pronunciation variants, and four pinned SCOWL US/GB/CA/AU wordlists. SCOWL generated snapshot commit and blob IDs are in data/sources.json. Compare reports by source, inspect flags, track union without double-counting, keep distinct case and raw scores. AOSP combined format reference: https://android.googlesource.com/platform/packages/inputmethods/LatinIME/+/47cac57/tools/dicttool/src/com/android/inputmethod/latin/dicttool/CombinedInputOutput.java . AOSP notice includes third-party dictionary attributions (including Lexiteria); verify exact revision and terms before redistribution. SymSpell README documents Google Books and SCOWL sources; do not assume MIT covers all data. CMU retains its own notice.

## Source registry: additional candidates, not yet imported
| Source | Scale / contribution | License posture / intended use |
|---|---|---|
| ESDB/SCOWL https://wordlist.aspell.net/ | US/UK/CA/AU variants, inflection and spelling validity | BSD-compatible composite notices; four dialect snapshots pinned for acquisition; retain Copyright; verify release provenance |
| SymSpell https://github.com/wolfgarbe/SymSpell | 82,765 named unigram and 243,342 named bigram entries | upstream count and spelling notices; acquisition above |
| wordfreq https://github.com/rspeer/wordfreq | multi-domain frequencies, multilingual | CC BY-SA 4.0 data; separate pack and review share-alike before shipping |
| Open English WordNet https://en-word.net/downloads | semantic relations, POS, named-entity edition | CC BY 4.0 + Princeton attribution; pin 2025 edition |
| Kaikki/Wiktionary https://kaikki.org/dictionary/ | slang, modern terms, contractions, inflections, multilingual | CC BY-SA/GFDL; separate source pack; labels distinguish misspellings from valid words |
| SUBTLEX-US https://github.com/chrplr/openlexicon/tree/master/datasets-info/SUBTLEX-US | 51M subtitle-token basis; contextual diversity | verify original dataset terms; no raw subtitles |
| Google Books https://books.google.com/ngrams/info | broad unigram to 5-gram, historical/register bias | confirm version-specific CC BY terms; derived counts only |
| Norvig https://www.norvig.com/ngrams/ | ~333k unigrams, ~250k bigrams, spelling errors | code MIT does not clear corpus rights; review data provenance |
| Tatoeba https://tatoeba.org/en/downloads | conversational sentences, multilingual | CC BY 2.0 FR / some public-domain subsets; preserve contributors |
| Open ANC https://anc.org/data/ | ~15M American English words, spoken/written | check selected distribution terms; source-separated corpus |
| Mozilla Common Voice https://common-voice.github.io/common-voice-docs/en/contribute/guidelines/sentences/ | CC0 sentence prompts, colloquial text | verify snapshot; no audio required |
| BNC frequency https://ucrel.lancs.ac.uk/bncfreq/ | spoken/written UK usage | CC BY-SA 2.0 UK; isolated research |
| GitHub Typo Corpus https://github.com/mhagiwara/github-typo-corpus | real edits, multilingual | each originating repository's terms; research only until verified, no raw commit text in app |
| TOEFL-Spell https://github.com/EducationalTestingService/toefl-spell | learner spelling annotations | annotations and essay access separate; evaluate terms |
| Birkbeck / Wikipedia spelling errors https://www.norvig.com/ngrams/ | attested spelling errors | origin-specific terms unresolved; research only |
| Aalto ITE https://research.aalto.fi/en/datasets/ite-typing-dataset/ | 46,755 English and 8,661 Finnish participants, keystroke labels | verify dataset license/consent; derive aggregate error priors only; split by participant |
| Google TSI https://github.com/google-research-datasets/tap-typing-with-touch-sensing-images | 43,735 labeled touches, 16 participants | CC BY 4.0; use centroid/key alignment, not raw capacitive images in iOS runtime; split participants |
| Project-authored examples | slang, gaming, names, contractions, split/merge, protected words | original synthetic examples; keep teacher labels separate from ground truth |

## Fusion design
Keep four orthogonal stores: validated surface forms with locale, case and flags; independent per-source frequency scores; context edges and pronunciation variants; typo/negative examples. AOSP log score is not a count. Normalize per source, then calibrate ranking on independent examples. Never grant validity just because a token appears in a frequency or typo corpus. Preserve intentional profanity and slang; suppression for unsolicited suggestions is separate from preserving literal input. Keep proper names/acronyms distinct. Retain Unicode NFC surface forms and apostrophe aliases; do not destructively fold diacritics. Deduplicate by normalized key within language; retain original and provenance; do not blindly sum overlapping corpora.

## Next milestones
1. Run acquisition and inspect counts, flags, source notices and malformed records. Pin source commits and notices; document exact licensing decisions. Add ESDB and approved conversational data.
2. Build compact indexed lookup (compare deletion index, trie bounded edit search, FST only if warranted). Keep full research assets separate from mobile pack. Top-K bounded; include original and never auto-replace low confidence. Measure real memory, latency, recall.
3. Build contextual counts with source weighting, contractions and spacing, held-out domain/participant splits, leak checks and representative clean inputs. Qwen may synthesize candidate labels; validation is mandatory.
4. Ship only approved assets, attribution, checksums and rollback. No auto changes to live correction behavior before measured regression gates.

## Acquisition review (2026-12-16)
CI source audit job 153261024847 fetched all nine inputs and reported 178,177 unique normalized word keys, 242,342 bigrams and 135,166 pronunciation rows. AOSP US/general word records: 160,715/165,544. Both candidate eligible counts were zero despite a green source-audit. Parser now recognizes empty compact flags and numeric originalFreq metadata, quarantines nonempty/unknown flags, reports field/flag distributions and requires at least 10,000 eligible keys per AOSP dictionary as a smoke floor (not production validation). Re-run required; no shipping approval. Source notices remain research-only. SCOWL generated history can be rewritten upstream; retain verified input snapshots under approved terms for durable reproducibility.
