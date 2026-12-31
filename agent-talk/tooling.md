# Project tooling

## Discovery

- `mise tasks --all` — List tasks visible from the project root.
- `mise -C docs tasks --all` — List tasks visible from the documentation directory. Check its local `mise.toml` for overrides.

## Verification

- `mise run verify` — Run the Rust and Elixir tests. Use this for application changes. It does not check the documentation.

## Documentation

- `mise -C docs run verify` — Check documentation diff whitespace and SVG syntax. Check links and examples separately.

## Measurement

- `mise run complexity` — Compare committed HEAD with the merge base of `origin/main`. Reports line counts, Elixir complexity and passing ExUnit tests. Excludes uncommitted changes. Use only with trusted revisions because the comparison runs their tests.
