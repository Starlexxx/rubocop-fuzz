# rubocop-fuzz

Fuzzing harness for [RuboCop](https://github.com/rubocop/rubocop). Runs
`rubocop -A` over real-world Ruby code with generated config variants and
catches cop crashes, infinite correction loops, and broken autocorrects.

## Installation

```sh
git clone https://github.com/Starlexxx/rubocop-fuzz
cd rubocop-fuzz
bundle install
```

## Usage

```sh
# scan installed gems with the default config
rubocop-fuzz scan --rubocop path/to/rubocop

# fuzz cross-cop config interactions
rubocop-fuzz scan --rubocop path/to/rubocop --tier interactions --shards-per-config 3

# all cops on, non-default options spread over a few configs (reshuffled by --seed)
rubocop-fuzz scan --rubocop path/to/rubocop --tier packed

# fuzz a plugin checkout together with core (repeat --plugin for several)
rubocop-fuzz scan --rubocop path/to/rubocop --plugin rubocop-performance=path/to/rubocop-performance

# add the last day's newly published gems to a corpus
script/fetch-fresh-corpus corpus-gems 100

# shallow-clone Rails apps and spec/test heavy projects (corpus/repos.txt) for plugin cops
script/fetch-repos corpus-repos

# turn cop spec examples into a corpus, plus 2 wrapped copies of each
script/extract-spec-snippets --wrappers 2 corpus-snippets/spec-snippets path/to/rubocop/spec/rubocop/cop
rubocop-fuzz scan --rubocop path/to/rubocop --gems-dir corpus-snippets --tier baseline,packed

# shrink findings to a minimal repro
rubocop-fuzz minimize --rubocop path/to/rubocop --findings fuzz-out/findings.jsonl
```

Findings are written to `fuzz-out/findings.jsonl` and `fuzz-out/report.md`.

```sh
# collapse known findings and keep only groups that involve a plugin cop
rubocop-fuzz triage --findings fuzz-out/findings.jsonl --known known_issues.yml --cops '^Performance/'

# or the opposite: groups with no plugin cop
rubocop-fuzz triage --findings fuzz-out/findings.jsonl --known known_issues.yml --exclude-cops '^Performance/'
```

One fuzz workflow is scheduled per day (UTC):

| Workflow | Days | Time | Scope |
| --- | --- | --- | --- |
| `nightly` | Monday, Thursday | 00:17 | Core cops |
| `nightly-plugins` | Saturday | 00:37 | Core and plugin cops on plugin corpora |
| `snippets` | Tuesday, Wednesday, Friday, Sunday | 01:43 | Core cops on spec snippets |

New findings artifacts are retained for 30 days. The report jobs publish issues
under the `nightly-findings`, `nightly-plugins`, and `snippet-findings` labels,
respectively. The snippets workflow only opens an issue for new findings.

## Development

```sh
bundle exec rspec
```

## License

MIT
